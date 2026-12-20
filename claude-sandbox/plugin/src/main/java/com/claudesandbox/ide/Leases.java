package com.claudesandbox.ide;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import com.google.gson.JsonParseException;
import com.intellij.openapi.diagnostic.Logger;
import com.intellij.openapi.project.Project;

import java.io.IOException;
import java.io.Reader;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.channels.OverlappingFileLockException;
import java.nio.charset.StandardCharsets;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.Callable;
import java.util.concurrent.locks.ReentrantLock;

/**
 * Buchführung, wer welchen Ordner in der Sandbox braucht.
 * <p>
 * Jede Instanz (IDE-Prozess + Projekt) hat eine eigene Datei in
 * {@code %LOCALAPPDATA%\ClaudeSandbox\leases}. Sie listet die Ordner, die diese Instanz eingehängt haben will.
 * Ein Ordner darf erst getrennt werden, wenn keine <em>lebende</em> Instanz ihn mehr braucht. Ob eine Instanz
 * noch lebt, ergibt sich aus Prozess-ID und Startzeit des Prozesses (die Startzeit schützt vor wiederverwendeten PIDs).
 * <p>
 * Die Dateien liegen bewusst außerhalb der Projekte: Verschiedene Projekte können denselben Ordner teilen.
 */
final class Leases {
    private static final Logger LOG = Logger.getInstance(Leases.class);
    private static final Gson GSON = new GsonBuilder().setPrettyPrinting().create();
    private static final ReentrantLock JVM_LOCK = new ReentrantLock();

    private Leases() {
    }

    /** Eine laufende Instanz: dieser IDE-Prozess mit einem geöffneten Projekt. */
    record Instance(String id, long pid, long startMillis, String project) {
        static Instance of(Project project) {
            ProcessHandle me = ProcessHandle.current();
            long start = me.info().startInstant().map(Instant::toEpochMilli).orElse(0L);
            String base = project.getBasePath() == null ? "" : project.getBasePath();
            return new Instance(me.pid() + "-" + project.getLocationHash(), me.pid(), start, base);
        }
    }

    static final class Item {
        String path = "";
        boolean readOnly;

        Item() {
        }

        Item(String path, boolean readOnly) {
            this.path = path;
            this.readOnly = readOnly;
        }
    }

    static final class Lease {
        String id = "";
        long pid;
        long startMillis;
        String project = "";
        String distro = "";
        /** Prozess, der die Distribution wachhält (siehe SandboxService.ensureKeepAlive). 0 = keiner. */
        long keepAlivePid;
        long keepAliveStartMillis;
        List<Item> mounts = new ArrayList<>();

        List<String> paths() {
            List<String> out = new ArrayList<>();
            for (Item i : mounts) {
                out.add(i.path);
            }
            return out;
        }

        boolean has(String key) {
            return mounts.stream().anyMatch(i -> key(i.path).equals(key));
        }

        boolean wantsWritable(String key) {
            return mounts.stream().anyMatch(i -> key(i.path).equals(key) && !i.readOnly);
        }

        void setMounts(List<SandboxSettings.MountEntry> entries) {
            mounts = new ArrayList<>();
            for (SandboxSettings.MountEntry e : entries) {
                mounts.add(new Item(PathMapping.normalize(e.windowsPath), e.readOnly));
            }
        }
    }

    /** Alle Dateien einer Distribution, nach Zustand sortiert. */
    static final class Snapshot {
        Lease mine;
        final List<Lease> others = new ArrayList<>();
        final List<Lease> dead = new ArrayList<>();
    }

    /** Vergleichsschlüssel für Pfade (Windows unterscheidet keine Groß- und Kleinschreibung). */
    static String key(String windowsPath) {
        return PathMapping.normalize(windowsPath).toLowerCase(Locale.ROOT);
    }

    static Path dir() {
        String override = System.getProperty("claudesandbox.leaseDir"); // nur für Tests
        if (override != null) {
            return Path.of(override);
        }
        String base = System.getenv("LOCALAPPDATA");
        Path root = base != null ? Path.of(base) : Path.of(System.getProperty("user.home"), "AppData", "Local");
        return root.resolve("ClaudeSandbox").resolve("leases");
    }

    private static String fileName(String id) {
        return id.replaceAll("[^A-Za-z0-9._-]", "_") + ".json";
    }

    static Lease create(Instance me, String distro) {
        Lease l = new Lease();
        l.id = me.id();
        l.pid = me.pid();
        l.startMillis = me.startMillis();
        l.project = me.project();
        l.distro = distro;
        return l;
    }

    /** Läuft der Prozess dieser Instanz noch (gleiche PID und gleiche Startzeit)? */
    static boolean alive(Lease l) {
        if (l.pid <= 0) {
            return false;
        }
        Optional<ProcessHandle> h = ProcessHandle.of(l.pid);
        if (h.isEmpty() || !h.get().isAlive()) {
            return false;
        }
        if (l.startMillis > 0) {
            Optional<Instant> started = h.get().info().startInstant();
            if (started.isPresent() && Math.abs(started.get().toEpochMilli() - l.startMillis) > 5000) {
                return false; // die PID gehört inzwischen einem anderen Prozess
            }
        }
        return true;
    }

    static Snapshot read(String distro, Instance me) {
        Snapshot snap = new Snapshot();
        for (Lease l : readAll(distro)) {
            if (l.id.equals(me.id()) && l.startMillis == me.startMillis()) {
                snap.mine = l;
            } else if (alive(l)) {
                snap.others.add(l);
            } else {
                snap.dead.add(l);
            }
        }
        return snap;
    }

    /** Anzahl lebender Instanzen je Ordner (Schlüssel: {@link #key}), die ihn gemountet haben wollen. */
    static java.util.Map<String, Integer> ownerCounts(String distro) {
        java.util.Map<String, Integer> counts = new java.util.HashMap<>();
        for (Lease l : readAll(distro)) {
            if (alive(l)) {
                for (Item i : l.mounts) {
                    counts.merge(key(i.path), 1, Integer::sum);
                }
            }
        }
        return counts;
    }

    private static List<Lease> readAll(String distro) {
        List<Lease> out = new ArrayList<>();
        Path d = dir();
        if (!Files.isDirectory(d)) {
            return out;
        }
        try (DirectoryStream<Path> ds = Files.newDirectoryStream(d, "*.json")) {
            for (Path p : ds) {
                try (Reader r = Files.newBufferedReader(p, StandardCharsets.UTF_8)) {
                    Lease l = GSON.fromJson(r, Lease.class);
                    if (l != null && l.id != null && l.mounts != null && distro.equalsIgnoreCase(l.distro)) {
                        out.add(l);
                    }
                } catch (IOException | JsonParseException e) {
                    LOG.warn("Claude Sandbox: Besitzer-Datei " + p + " nicht lesbar", e);
                }
            }
        } catch (IOException e) {
            LOG.warn("Claude Sandbox: Besitzer-Ordner nicht lesbar", e);
        }
        return out;
    }

    static void write(Lease l) throws SandboxService.SandboxException {
        try {
            Files.createDirectories(dir());
            Path target = dir().resolve(fileName(l.id));
            Path tmp = dir().resolve(fileName(l.id) + ".tmp");
            Files.writeString(tmp, GSON.toJson(l), StandardCharsets.UTF_8);
            Files.move(tmp, target, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            throw new SandboxService.SandboxException("Besitzer-Datei nicht schreibbar: " + e.getMessage());
        }
    }

    static void delete(Lease l) {
        try {
            Files.deleteIfExists(dir().resolve(fileName(l.id)));
        } catch (IOException e) {
            LOG.warn("Claude Sandbox: Besitzer-Datei nicht löschbar: " + l.id, e);
        }
    }

    /**
     * Räumt tote Einträge weg. Ordner, die sich nicht trennen ließen (zum Beispiel weil dort noch etwas läuft),
     * bleiben in einem eigenen Eintrag ohne lebenden Prozess stehen. Die nächste Instanz versucht es erneut.
     */
    static void settleDead(String distro, List<Lease> dead, List<String> failedPaths) throws SandboxService.SandboxException {
        for (Lease l : dead) {
            delete(l);
        }
        if (failedPaths.isEmpty()) {
            return;
        }
        Lease orphans = new Lease();
        orphans.id = "orphans-" + distro;
        orphans.pid = -1;
        orphans.distro = distro;
        Set<String> seen = new LinkedHashSet<>();
        for (String p : failedPaths) {
            if (seen.add(key(p))) {
                orphans.mounts.add(new Item(PathMapping.normalize(p), true));
            }
        }
        write(orphans);
    }

    /**
     * Führt den Block unter einer Sperre aus, die für alle IDE-Prozesse gilt. So mounten und trennen
     * nicht zwei Instanzen gleichzeitig.
     */
    static <T> T locked(Callable<T> body) throws SandboxService.SandboxException {
        JVM_LOCK.lock();
        try {
            Path lockFile = dir().getParent().resolve("sync.lock");
            Files.createDirectories(lockFile.getParent());
            try (FileChannel ch = FileChannel.open(lockFile, StandardOpenOption.CREATE, StandardOpenOption.WRITE)) {
                FileLock fl = null;
                long end = System.currentTimeMillis() + 60_000;
                while (fl == null) {
                    try {
                        fl = ch.tryLock();
                    } catch (OverlappingFileLockException ignored) {
                        // derselbe Prozess, schon durch JVM_LOCK ausgeschlossen
                    }
                    if (fl == null) {
                        if (System.currentTimeMillis() > end) {
                            throw new SandboxService.SandboxException("Eine andere IDE-Instanz hält die Sperre für die Sandbox seit über einer Minute.");
                        }
                        Thread.sleep(200);
                    }
                }
                try {
                    return body.call();
                } finally {
                    fl.release();
                }
            }
        } catch (SandboxService.SandboxException e) {
            throw e;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new SandboxService.SandboxException("Abgebrochen");
        } catch (Exception e) {
            throw new SandboxService.SandboxException("Sperre für die Sandbox nicht verfügbar: " + e.getMessage());
        } finally {
            JVM_LOCK.unlock();
        }
    }
}
