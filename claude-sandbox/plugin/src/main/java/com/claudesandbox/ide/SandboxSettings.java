package com.claudesandbox.ide;

import com.intellij.openapi.application.ApplicationManager;
import com.intellij.openapi.components.PersistentStateComponent;
import com.intellij.openapi.components.State;
import com.intellij.openapi.components.Storage;
import com.intellij.util.xmlb.XmlSerializerUtil;
import org.jetbrains.annotations.NotNull;

import java.util.ArrayList;
import java.util.List;

/**
 * Gespeicherte Einstellungen. Gelten für die ganze IDE (nicht pro Projekt),
 * weil die Sandbox eine Distribution pro Rechner ist.
 */
@State(name = "ClaudeSandboxSettings", storages = @Storage("claudeSandbox.xml"))
public final class SandboxSettings implements PersistentStateComponent<SandboxSettings.State> {

    public static final class MountEntry {
        /** Windows-Ordner, normalisiert, zum Beispiel C:/Projects. */
        public String windowsPath = "";
        public boolean readOnly = false;
        /** Gewünschter Zustand: true = soll gemountet sein. */
        public boolean enabled = true;

        public MountEntry() {
        }

        MountEntry(String windowsPath, boolean readOnly, boolean enabled) {
            this.windowsPath = windowsPath;
            this.readOnly = readOnly;
            this.enabled = enabled;
        }

        MountEntry copy() {
            return new MountEntry(windowsPath, readOnly, enabled);
        }
    }

    public static final class State {
        public String distro = "ClaudeSandbox";
        /** Leer = Standardbenutzer der Distribution. */
        public String linuxUser = "";
        public String claudeCommand = "claude";
        public boolean readOnlyByDefault = false;
        /** true = Claude in einem eigenen Windows-Konsolenfenster statt im IDE-Terminal starten. */
        public boolean externalWindow = true;
        /** true = aktivierte Ordner beim Start der IDE automatisch einhängen. */
        public boolean autoMountOnStart = true;
        public List<MountEntry> mounts = new ArrayList<>();
    }

    private State state = new State();

    public static SandboxSettings getInstance() {
        return ApplicationManager.getApplication().getService(SandboxSettings.class);
    }

    @Override
    public @NotNull State getState() {
        return state;
    }

    @Override
    public void loadState(@NotNull State loaded) {
        XmlSerializerUtil.copyBean(loaded, state);
    }

    /** Unabhängige Kopie für Hintergrund-Threads. */
    public State snapshot() {
        State copy = new State();
        copy.distro = state.distro;
        copy.linuxUser = state.linuxUser;
        copy.claudeCommand = state.claudeCommand;
        copy.readOnlyByDefault = state.readOnlyByDefault;
        copy.externalWindow = state.externalWindow;
        copy.autoMountOnStart = state.autoMountOnStart;
        for (MountEntry e : state.mounts) {
            copy.mounts.add(e.copy());
        }
        return copy;
    }

    /** Nur auf dem EDT aufrufen. Gibt false zurück, wenn der Ordner schon eingetragen ist. */
    public boolean addMount(String windowsPath) {
        String n = PathMapping.normalize(windowsPath);
        for (MountEntry e : state.mounts) {
            if (PathMapping.normalize(e.windowsPath).equalsIgnoreCase(n)) {
                e.enabled = true;
                return false;
            }
        }
        state.mounts.add(new MountEntry(n, state.readOnlyByDefault, true));
        return true;
    }
}
