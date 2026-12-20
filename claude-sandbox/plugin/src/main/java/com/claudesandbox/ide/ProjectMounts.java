package com.claudesandbox.ide;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import com.google.gson.JsonParseException;
import com.intellij.openapi.components.Service;
import com.intellij.openapi.diagnostic.Logger;
import com.intellij.openapi.project.Project;

import java.io.IOException;
import java.io.Reader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * Die Ordnerauswahl eines Projekts. Gespeichert in {@code <Projekt>/.sandbox/mounts.json},
 * damit jedes Projekt (jede Instanz) seine eigene Auswahl hat.
 * <p>
 * Neben der Datei legt das Plugin eine {@code .gitignore} mit {@code *} an: Die Pfade sind
 * rechnerspezifisch und gehören nicht ins Repository.
 */
@Service(Service.Level.PROJECT)
public final class ProjectMounts {
    private static final Logger LOG = Logger.getInstance(ProjectMounts.class);
    private static final Gson GSON = new GsonBuilder().setPrettyPrinting().create();

    private static final class Item {
        String path = "";
        boolean readOnly;
        boolean enabled = true;
    }

    private static final class Model {
        List<Item> mounts = new ArrayList<>();
    }

    private final Project project;
    private final List<SandboxSettings.MountEntry> mounts = new CopyOnWriteArrayList<>();
    private volatile boolean loaded;

    public ProjectMounts(Project project) {
        this.project = project;
    }

    public static ProjectMounts getInstance(Project project) {
        return project.getService(ProjectMounts.class);
    }

    /** Die Datei, oder null, wenn das Projekt keinen Ordner hat. */
    Path file() {
        String base = project.getBasePath();
        return base == null ? null : Path.of(base, ".sandbox", "mounts.json");
    }

    /** Die Liste dieses Projekts. Änderungen danach mit {@link #save()} festhalten. */
    public List<SandboxSettings.MountEntry> mounts() {
        ensureLoaded();
        return mounts;
    }

    private synchronized void ensureLoaded() {
        if (!loaded) {
            load();
            loaded = true;
        }
    }

    /** Liest die Datei neu ein (zum Beispiel, wenn sie von Hand geändert wurde). */
    public synchronized void reload() {
        load();
        loaded = true;
    }

    private void load() {
        mounts.clear();
        Path f = file();
        if (f == null || !Files.isRegularFile(f)) {
            return;
        }
        try (Reader r = Files.newBufferedReader(f, StandardCharsets.UTF_8)) {
            Model m = GSON.fromJson(r, Model.class);
            if (m != null && m.mounts != null) {
                for (Item i : m.mounts) {
                    if (i != null && i.path != null && !i.path.isBlank()) {
                        mounts.add(new SandboxSettings.MountEntry(PathMapping.normalize(i.path), i.readOnly, i.enabled));
                    }
                }
            }
        } catch (IOException | JsonParseException e) {
            LOG.warn("Claude Sandbox: " + f + " ließ sich nicht lesen", e);
            Notify.warn(project, "Die Datei " + f + " ließ sich nicht lesen: " + e.getMessage());
        }
    }

    public synchronized void save() {
        Path f = file();
        if (f == null) {
            return;
        }
        try {
            Files.createDirectories(f.getParent());
            Path ignore = f.getParent().resolve(".gitignore");
            if (!Files.exists(ignore)) {
                Files.writeString(ignore, "*\n", StandardCharsets.UTF_8);
            }
            Model m = new Model();
            for (SandboxSettings.MountEntry e : mounts) {
                Item i = new Item();
                i.path = e.windowsPath;
                i.readOnly = e.readOnly;
                i.enabled = e.enabled;
                m.mounts.add(i);
            }
            Files.writeString(f, GSON.toJson(m), StandardCharsets.UTF_8);
        } catch (IOException e) {
            LOG.warn("Claude Sandbox: " + f + " ließ sich nicht schreiben", e);
            Notify.warn(project, "Die Auswahl ließ sich nicht speichern (" + f + "): " + e.getMessage());
        }
    }

    /** Fügt einen Ordner hinzu oder aktiviert ihn. Gibt false zurück, wenn er schon in der Liste stand. */
    public boolean addMount(String windowsPath, boolean readOnly) {
        String n = PathMapping.normalize(windowsPath);
        for (SandboxSettings.MountEntry e : mounts()) {
            if (PathMapping.normalize(e.windowsPath).equalsIgnoreCase(n)) {
                e.enabled = true;
                return false;
            }
        }
        mounts.add(new SandboxSettings.MountEntry(n, readOnly, true));
        return true;
    }

    /** Globale Einstellungen plus die Ordner dieses Projekts, als unabhängige Kopie für Hintergrund-Threads. */
    public SandboxSettings.State effectiveSnapshot() {
        SandboxSettings.State s = SandboxSettings.getInstance().snapshot();
        s.mounts = new ArrayList<>();
        for (SandboxSettings.MountEntry e : mounts()) {
            s.mounts.add(e.copy());
        }
        return s;
    }
}
