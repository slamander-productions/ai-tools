package com.claudesandbox.ide;

import com.intellij.openapi.project.Project;
import com.intellij.openapi.wm.ToolWindow;
import org.jetbrains.plugins.terminal.TerminalToolWindowManager;

import java.util.List;

/** Öffnet einen Tab im Terminal-Toolfenster der IDE und startet darin einen Befehl (ohne Shell-Quoting). */
final class TerminalLauncher {
    private TerminalLauncher() {
    }

    /**
     * Startet den Befehl in einem eigenen Windows-Konsolenfenster ("cmd /c start"). Das Fenster gehört
     * Windows und lässt sich frei auf jeden Bildschirm schieben. Die Argumente werden von Java für
     * cmd.exe gequotet, die Titelzeile darf keine Sonderzeichen enthalten.
     */
    static void openExternal(String title, List<String> command, boolean light) throws java.io.IOException {
        // Windows Terminal: Farbschema passend zum Theme der IDE. Eingebaute Schemata, immer vorhanden.
        List<String> wt = new java.util.ArrayList<>(List.of("wt.exe", "new-tab", "--title", title, "--suppressApplicationTitle",
                "--colorScheme", light ? "One Half Light" : "One Half Dark"));
        wt.addAll(command);
        try {
            new ProcessBuilder(wt).start();
            return;
        } catch (java.io.IOException ignored) {
            // Windows Terminal ist nicht installiert: normales Konsolenfenster (Farben dann vom System).
        }
        List<String> cmd = new java.util.ArrayList<>(List.of("cmd.exe", "/c", "start", title));
        cmd.addAll(command);
        new ProcessBuilder(cmd).start();
    }

    /** Auf dem EDT aufrufen. */
    static void open(Project project, String tabName, String windowsWorkDir, List<String> command) {
        TerminalToolWindowManager manager = TerminalToolWindowManager.getInstance(project);
        manager.createNewSession(windowsWorkDir, tabName, command, true, false);
        ToolWindow tw = manager.getToolWindow();
        if (tw != null) {
            tw.activate(null);
        }
    }
}
