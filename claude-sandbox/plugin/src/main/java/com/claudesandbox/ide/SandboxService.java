package com.claudesandbox.ide;

import com.intellij.openapi.Disposable;
import com.intellij.openapi.application.ApplicationManager;
import com.intellij.openapi.application.ModalityState;
import com.intellij.openapi.components.Service;
import com.intellij.openapi.diagnostic.Logger;
import com.intellij.openapi.util.Disposer;

import java.io.IOException;
import java.time.Instant;
import java.util.concurrent.ConcurrentHashMap;
import java.nio.file.Files;
import java.nio.file.InvalidPathException;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Set;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Mountet und trennt Windows-Ordner in der WSL-Distribution.
 * <p>
 * Mounts laufen als root über "wsl -u root". Das braucht kein sudo-Passwort. Die Zielordner
 * legt dagegen der normale Benutzer an, damit sie ihm gehören.
 * Nichts davon darf auf dem EDT laufen.
 */
@Service(Service.Level.APP)
public final class SandboxService {

    public static final class SandboxException extends Exception {
        public SandboxException(String message) {
            super(message);
        }
    }

    public record Env(String home, String uid, String gid) {
    }

    private static final Pattern OCTAL = Pattern.compile("\\\\([0-7]{3})");
    private static final Logger LOG = Logger.getInstance(SandboxService.class);

    private final Object lock = new Object();
    /** Je Distribution ein "sleep infinity" in der Sandbox, damit WSL sie nicht nach ~15 s wieder beendet. */
    private final Map<String, Process> keepAlive = new ConcurrentHashMap<>();
    private volatile boolean shutdownHookInstalled;
    private final List<Runnable> listeners = new CopyOnWriteArrayList<>();
    private volatile Env cachedEnv;
    private volatile String cachedKey;

    public static SandboxService getInstance() {
        return ApplicationManager.getApplication().getService(SandboxService.class);
    }

    /** Wird aufgerufen (auf dem EDT), wenn sich Mounts geändert haben. */
    public void addListener(Runnable listener, Disposable parent) {
        listeners.add(listener);
        Disposer.register(parent, () -> listeners.remove(listener));
    }

    public void fireChanged() {
        for (Runnable r : listeners) {
            ApplicationManager.getApplication().invokeLater(r, ModalityState.any());
        }
    }

    public void invalidateEnv() {
        cachedEnv = null;
        cachedKey = null;
    }

    public boolean distroExists(String distro) throws SandboxException {
        try {
            WslRunner.Result r = WslRunner.exec(List.of("-l", "-q"), null, 20);
            for (String line : r.out().split("\n")) {
                if (line.trim().equalsIgnoreCase(distro.trim())) {
                    return true;
                }
            }
            return false;
        } catch (IOException e) {
            throw new SandboxException("wsl.exe nicht erreichbar: " + e.getMessage());
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new SandboxException("Abgebrochen");
        }
    }

    /** Home-Verzeichnis, UID und GID des Sandbox-Benutzers. */
    public Env env(SandboxSettings.State s) throws SandboxException {
        String key = s.distro + "|" + s.linuxUser;
        Env cached = cachedEnv;
        if (cached != null && key.equals(cachedKey)) {
            return cached;
        }
        WslRunner.Result r = run(s, false, "printf '%s\\n%s\\n%s\\n' \"$HOME\" \"$(id -u)\" \"$(id -g)\"");
        String[] lines = r.out().trim().split("\n");
        if (lines.length < 3 || !lines[0].startsWith("/")) {
            throw new SandboxException("Konnte Home-Verzeichnis nicht ermitteln: " + r.message());
        }
        Env env = new Env(lines[0].trim(), lines[1].trim(), lines[2].trim());
        cachedEnv = env;
        cachedKey = key;
        return env;
    }

    /** Gibt es diesen Ordner in der Distribution (egal ob gemountet oder normal)? */
    public boolean dirExists(SandboxSettings.State s, String linuxPath) throws SandboxException {
        return run(s, false, "test -d " + WslRunner.q(linuxPath)).ok();
    }

    /** Alle aktuell eingehängten Windows-Ordner: Ziel-Pfad in Linux -> schreibgeschützt? */
    public Map<String, Boolean> mountedTargets(SandboxSettings.State s) throws SandboxException {
        String script = "awk '$3==\"9p\"||$3==\"drvfs\"{print ($4 ~ /^ro(,|$)/ ? \"ro\" : \"rw\") \"\\t\" $2}' /proc/mounts";
        WslRunner.Result r = run(s, false, script);
        Map<String, Boolean> result = new HashMap<>();
        for (String line : r.out().split("\n")) {
            int tab = line.indexOf('\t');
            if (tab <= 0) {
                continue;
            }
            result.put(unescape(line.substring(tab + 1)), line.startsWith("ro"));
        }
        return result;
    }

    public void mount(SandboxSettings.State s, Env env, SandboxSettings.MountEntry e) throws SandboxException {
        String win = PathMapping.normalize(e.windowsPath);
        if (!PathMapping.isWindowsAbsolute(win) || (PathMapping.isDriveRoot(win) && win.charAt(0) == 'C')) {
            throw new SandboxException("Ungültiger Ordner: " + win + " (die Wurzel von C: lässt sich nicht einhängen)");
        }
        try {
            if (!Files.isDirectory(Path.of(win))) {
                throw new SandboxException("Ordner existiert nicht: " + win);
            }
        } catch (InvalidPathException ex) {
            throw new SandboxException("Ungültiger Pfad: " + win);
        }
        String target = PathMapping.linuxTarget(env.home(), win);
        String mode = e.readOnly ? "ro" : "rw";
        synchronized (lock) {
            WslRunner.Result mk = run(s, false, "mkdir -p " + WslRunner.q(target));
            if (!mk.ok()) {
                throw new SandboxException("Zielordner " + target + " nicht anlegbar: " + mk.message());
            }
            // Ist der Ordner schon eingehängt, wird nur der Modus (ro/rw) umgestellt. Ein Trennen würde
            // scheitern ("target is busy"), sobald Claude oder ein Terminal im Ordner arbeitet.
            String script = "if mountpoint -q " + WslRunner.q(target) + "; then\n"
                    + "  mount -o remount," + mode + " " + WslRunner.q(target) + "\n"
                    + "else\n"
                    + "  mount -t drvfs " + WslRunner.q(PathMapping.drvfsSource(win)) + " " + WslRunner.q(target)
                    + " -o " + mode + ",uid=" + env.uid() + ",gid=" + env.gid() + ",umask=022\n"
                    + "fi";
            WslRunner.Result r = run(s, true, script);
            if (!r.ok()) {
                throw new SandboxException(win + " -> " + target + ": " + r.message());
            }
        }
    }

    public void unmount(SandboxSettings.State s, Env env, SandboxSettings.MountEntry e) throws SandboxException {
        String target = PathMapping.linuxTarget(env.home(), e.windowsPath);
        synchronized (lock) {
            // Ordner, die der Sandbox-Manager dauerhaft eingehängt hat (Liste in der Distribution), bleiben eingehängt.
            String script = "grep -qxF " + WslRunner.q(target) + " /etc/claude-sandbox/persistent.list 2>/dev/null && exit 0\n"
                    + "if mountpoint -q " + WslRunner.q(target) + "; then umount " + WslRunner.q(target) + "; fi";
            WslRunner.Result r = run(s, true, script);
            if (!r.ok()) {
                throw new SandboxException(target + " lässt sich nicht trennen (wird der Ordner gerade benutzt?): " + r.message());
            }
        }
    }


    /**
     * WSL beendet eine Distribution etwa 15 Sekunden, nachdem die letzte Sitzung geschlossen wurde, und mit ihr
     * alle Mounts. Solange diese IDE Ordner eingehängt haben will, hält deshalb ein unsichtbares "sleep infinity"
     * die Distribution am Leben. Die ID des Prozesses steht in der Besitzer-Datei, damit eine andere Instanz ihn
     * nach einem Absturz dieser IDE aufräumen kann.
     */
    private void ensureKeepAlive(String distro, Leases.Lease lease) {
        String key = distro.toLowerCase();
        Process p = keepAlive.get(key);
        if (p == null || !p.isAlive()) {
            try {
                p = new ProcessBuilder("wsl.exe", "-d", distro, "--cd", "~", "--exec", "sleep", "infinity")
                        .redirectOutput(ProcessBuilder.Redirect.DISCARD)
                        .redirectError(ProcessBuilder.Redirect.DISCARD)
                        .start();
                keepAlive.put(key, p);
                installShutdownHook();
                LOG.info("Claude Sandbox: Haltemechanismus für " + distro + " gestartet (pid " + p.pid() + ")");
            } catch (IOException e) {
                LOG.warn("Claude Sandbox: Haltemechanismus nicht startbar", e);
                return;
            }
        }
        lease.keepAlivePid = p.pid();
        lease.keepAliveStartMillis = p.info().startInstant().map(Instant::toEpochMilli).orElse(0L);
    }

    private void stopKeepAlive(String distro) {
        Process p = keepAlive.remove(distro.toLowerCase());
        if (p != null) {
            p.destroy();
            LOG.info("Claude Sandbox: Haltemechanismus für " + distro + " beendet");
        }
    }

    private synchronized void installShutdownHook() {
        if (!shutdownHookInstalled) {
            shutdownHookInstalled = true;
            Runtime.getRuntime().addShutdownHook(new Thread(() -> keepAlive.values().forEach(Process::destroy)));
        }
    }

    /** Beendet den Haltemechanismus einer abgestürzten IDE, falls er noch läuft (nur echte wsl.exe-Prozesse). */
    private static void killStaleKeepAlive(Leases.Lease dead) {
        if (dead.keepAlivePid <= 0) {
            return;
        }
        ProcessHandle.of(dead.keepAlivePid).ifPresent(h -> {
            boolean isWsl = h.info().command().map(c -> c.toLowerCase().endsWith("wsl.exe")).orElse(false);
            boolean sameProcess = dead.keepAliveStartMillis <= 0 || h.info().startInstant()
                    .map(t -> Math.abs(t.toEpochMilli() - dead.keepAliveStartMillis) < 5000).orElse(false);
            if (h.isAlive() && isWsl && sameProcess) {
                h.destroy();
                LOG.info("Claude Sandbox: Haltemechanismus einer beendeten IDE aufgeräumt (pid " + dead.keepAlivePid + ")");
            }
        });
    }

    /** Läuft die Distribution gerade? (Gestoppt heißt: alle Mounts sind schon weg.) */
    public boolean distroRunning(String distro) throws SandboxException {
        try {
            WslRunner.Result r = WslRunner.exec(List.of("--list", "--running", "-q"), null, 20);
            for (String line : r.out().split("\n")) {
                if (line.trim().equalsIgnoreCase(distro.trim())) {
                    return true;
                }
            }
            return false;
        } catch (IOException e) {
            throw new SandboxException("wsl.exe nicht erreichbar: " + e.getMessage());
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new SandboxException("Abgebrochen");
        }
    }

    /** Wie viele lebende Instanzen haben welchen Ordner eingehängt? Schlüssel: {@link Leases#key}. */
    public Map<String, Integer> ownerCounts(String distro) {
        return Leases.ownerCounts(distro);
    }

    /**
     * Stellt den gewünschten Zustand dieser Instanz her.
     * <ul>
     *   <li>Die Ordner dieser Instanz werden als "gebraucht" eingetragen und eingehängt (flache zuerst).</li>
     *   <li>Ordner, die diese Instanz nicht mehr will, und Ordner toter Instanzen werden getrennt, aber nur,
     *       wenn keine andere lebende Instanz sie braucht.</li>
     *   <li>Ein Ordner ist schreibbar, sobald eine lebende Instanz ihn schreibbar haben will. Das lässt sich
     *       bei einem gemeinsamen Mount nicht trennen, die Instanz mit Schreibschutz bekommt einen Hinweis.</li>
     * </ul>
     * Gibt Fehler und Hinweise zurück. Nicht auf dem EDT aufrufen.
     */
    public List<String> syncInstance(Leases.Instance me, SandboxSettings.State s) {
        List<String> notes = new ArrayList<>();
        try {
            Leases.locked(() -> {
                doSync(me, s, notes);
                return null;
            });
        } catch (SandboxException e) {
            notes.add(e.getMessage());
        }
        LOG.info("Claude Sandbox: Sync für " + me.project() + " fertig, Meldungen: " + notes);
        fireChanged();
        return notes;
    }

    private void doSync(Leases.Instance me, SandboxSettings.State s, List<String> notes) throws SandboxException {
        Env env = env(s);
        Map<String, Boolean> mounted = mountedTargets(s);
        Leases.Snapshot snap = Leases.read(s.distro, me);
        Leases.Lease mine = snap.mine != null ? snap.mine : Leases.create(me, s.distro);

        List<SandboxSettings.MountEntry> wanted = new ArrayList<>();
        Set<String> wantedKeys = new HashSet<>();
        for (SandboxSettings.MountEntry e : s.mounts) {
            if (e.enabled) {
                wanted.add(e);
                wantedKeys.add(Leases.key(e.windowsPath));
            }
        }
        wanted.sort(Comparator.comparingInt(m -> PathMapping.depth(m.windowsPath)));

        // Zu trennen: was ich früher wollte und jetzt nicht mehr, plus alles von toten Instanzen.
        Map<String, String> release = new LinkedHashMap<>();
        for (String p : mine.paths()) {
            release.put(Leases.key(p), p);
        }
        for (Leases.Lease d : snap.dead) {
            for (String p : d.paths()) {
                release.put(Leases.key(p), p);
            }
        }
        release.keySet().removeAll(wantedKeys);

        // Distribution wachhalten, solange diese IDE etwas eingehängt haben will, sonst beendet WSL sie nach ~15 s.
        boolean sameProcessUses = snap.others.stream().anyMatch(l -> l.pid == me.pid() && !l.mounts.isEmpty());
        if (!wanted.isEmpty()) {
            ensureKeepAlive(s.distro, mine);
        } else if (!sameProcessUses) {
            stopKeepAlive(s.distro);
            mine.keepAlivePid = 0;
            mine.keepAliveStartMillis = 0;
        }
        for (Leases.Lease d : snap.dead) {
            killStaleKeepAlive(d);
        }

        // Erst eintragen, dann mounten: Andere Instanzen sehen sofort, dass ich den Ordner brauche.
        mine.setMounts(wanted);
        Leases.write(mine);

        List<String> failed = unmountUnowned(s, env, mounted, release.values(), snap.others, notes);
        Leases.settleDead(s.distro, snap.dead, failed);

        for (SandboxSettings.MountEntry e : wanted) {
            String key = Leases.key(e.windowsPath);
            boolean otherWantsWritable = snap.others.stream().anyMatch(l -> l.wantsWritable(key));
            boolean readOnly = e.readOnly && !otherWantsWritable;
            String target = PathMapping.linuxTarget(env.home(), e.windowsPath);
            Boolean current = mounted.get(target);
            if (current == null || current != readOnly) {
                try {
                    mount(s, env, new SandboxSettings.MountEntry(e.windowsPath, readOnly, true));
                    mounted.put(target, readOnly);
                } catch (SandboxException ex) {
                    notes.add(ex.getMessage());
                    continue;
                }
            }
            if (e.readOnly && !readOnly) {
                notes.add("Hinweis: " + e.windowsPath + " ist schreibbar eingehängt, weil eine andere Instanz ihn schreibbar braucht.");
            }
        }
    }

    /**
     * Wird beim Schließen eines Projekts aufgerufen: Gibt die Ordner dieser Instanz frei. Getrennt wird nur,
     * was keine andere lebende Instanz braucht. Läuft die Distribution nicht mehr, ist nichts zu trennen.
     */
    public List<String> release(Leases.Instance me, SandboxSettings.State s) {
        List<String> notes = new ArrayList<>();
        try {
            Leases.locked(() -> {
                doRelease(me, s, notes);
                return null;
            });
        } catch (SandboxException e) {
            notes.add(e.getMessage());
        }
        fireChanged();
        return notes;
    }

    private void doRelease(Leases.Instance me, SandboxSettings.State s, List<String> notes) throws SandboxException {
        Leases.Snapshot snap = Leases.read(s.distro, me);
        if (snap.mine == null && snap.dead.isEmpty()) {
            return;
        }
        Map<String, String> release = new LinkedHashMap<>();
        if (snap.mine != null) {
            for (String p : snap.mine.paths()) {
                release.put(Leases.key(p), p);
            }
        }
        for (Leases.Lease d : snap.dead) {
            for (String p : d.paths()) {
                release.put(Leases.key(p), p);
            }
        }
        List<String> failed = new ArrayList<>();
        if (!release.isEmpty() && distroRunning(s.distro)) {
            Env env = env(s);
            Map<String, Boolean> mounted = mountedTargets(s);
            failed = unmountUnowned(s, env, mounted, release.values(), snap.others, notes);
        }
        if (snap.mine != null) {
            Leases.delete(snap.mine);
        }
        boolean sameProcessUses = snap.others.stream().anyMatch(l -> l.pid == me.pid() && !l.mounts.isEmpty());
        if (!sameProcessUses) {
            stopKeepAlive(s.distro);
        }
        for (Leases.Lease d : snap.dead) {
            killStaleKeepAlive(d);
        }
        Leases.settleDead(s.distro, snap.dead, failed);
    }

    /**
     * Trennt die genannten Ordner (tiefe zuerst), sofern sie gemountet sind und keine der lebenden
     * anderen Instanzen sie braucht. Gibt die Ordner zurück, die sich nicht trennen ließen.
     */
    private List<String> unmountUnowned(SandboxSettings.State s, Env env, Map<String, Boolean> mounted,
                                        java.util.Collection<String> paths, List<Leases.Lease> others, List<String> notes) {
        List<String> sorted = new ArrayList<>(paths);
        sorted.sort(Comparator.comparingInt((String p) -> PathMapping.depth(p)).reversed());
        List<String> failed = new ArrayList<>();
        for (String path : sorted) {
            String key = Leases.key(path);
            if (others.stream().anyMatch(l -> l.has(key))) {
                continue; // eine andere offene Instanz braucht den Ordner noch
            }
            String target = PathMapping.linuxTarget(env.home(), path);
            if (!mounted.containsKey(target)) {
                continue;
            }
            try {
                unmount(s, env, new SandboxSettings.MountEntry(path, false, false));
                mounted.remove(target);
            } catch (SandboxException ex) {
                notes.add(ex.getMessage());
                failed.add(path);
            }
        }
        return failed;
    }

    private WslRunner.Result run(SandboxSettings.State s, boolean root, String script) throws SandboxException {
        try {
            WslRunner.Result r = WslRunner.sh(s.distro, s.linuxUser, root, script);
            if (!r.ok() && r.out().isBlank() && !r.err().isBlank() && r.exitCode() != 1) {
                throw new SandboxException(r.message());
            }
            return r;
        } catch (IOException ex) {
            throw new SandboxException("wsl.exe: " + ex.getMessage());
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            throw new SandboxException("Abgebrochen");
        }
    }

    /** /proc/mounts maskiert Sonderzeichen oktal, zum Beispiel \040 für ein Leerzeichen. */
    private static String unescape(String s) {
        Matcher m = OCTAL.matcher(s);
        StringBuilder sb = new StringBuilder();
        while (m.find()) {
            m.appendReplacement(sb, Matcher.quoteReplacement(String.valueOf((char) Integer.parseInt(m.group(1), 8))));
        }
        m.appendTail(sb);
        return sb.toString();
    }
}
