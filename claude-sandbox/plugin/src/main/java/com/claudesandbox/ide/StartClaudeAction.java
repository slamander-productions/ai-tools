package com.claudesandbox.ide;

import com.intellij.openapi.actionSystem.ActionUpdateThread;
import com.intellij.openapi.actionSystem.AnAction;
import com.intellij.openapi.actionSystem.AnActionEvent;
import com.intellij.openapi.application.ApplicationManager;
import com.intellij.openapi.application.ModalityState;
import com.intellij.openapi.progress.ProgressIndicator;
import com.intellij.openapi.progress.Task;
import com.intellij.openapi.project.DumbAware;
import com.intellij.openapi.project.Project;
import com.intellij.openapi.util.SystemInfo;
import org.jetbrains.annotations.NotNull;

import java.util.ArrayList;
import java.util.List;

/**
 * Button in der Haupt-Toolbar: startet Claude Code in einem Terminal-Tab, im Projektordner innerhalb
 * der Sandbox. Die Ordnerverwaltung ist davon getrennt ({@link ManageFoldersAction}).
 */
public final class StartClaudeAction extends AnAction implements DumbAware {

    @Override
    public @NotNull ActionUpdateThread getActionUpdateThread() {
        return ActionUpdateThread.BGT;
    }

    @Override
    public void update(@NotNull AnActionEvent e) {
        e.getPresentation().setEnabledAndVisible(SystemInfo.isWindows && e.getProject() != null);
    }

    @Override
    public void actionPerformed(@NotNull AnActionEvent e) {
        Project project = e.getProject();
        if (project == null) {
            return;
        }
        new Task.Backgroundable(project, "Claude Sandbox wird vorbereitet…", false) {
            @Override
            public void run(@NotNull ProgressIndicator indicator) {
                start(project, indicator);
            }
        }.queue();
    }

    private static void start(Project project, ProgressIndicator indicator) {
        SandboxService service = SandboxService.getInstance();
        // Globale Einstellungen plus die Ordner dieses Projekts (.sandbox/mounts.json).
        SandboxSettings.State snap = ProjectMounts.getInstance(project).effectiveSnapshot();

        try {
            indicator.setText("Distribution prüfen");
            if (!service.distroExists(snap.distro)) {
                Notify.error(project, "Die WSL-Distribution „" + snap.distro + "“ gibt es nicht.\n"
                        + "Lege sie an (siehe README) oder ändere den Namen unter Einstellungen > Tools > Claude Sandbox.");
                return;
            }

            // Die Liste der Ordner ändert dieser Button nie. Er stellt nur her, was dort aktiviert ist
            // (nach einem Neustart der Distribution sind die Mounts weg), und startet Claude.
            indicator.setText("Aktivierte Ordner einhängen");
            List<String> problems = service.syncInstance(Leases.Instance.of(project), snap);
            if (!problems.isEmpty()) {
                Notify.warn(project, String.join("\n", problems));
            }

            SandboxService.Env env = service.env(snap);
            String base = project.getBasePath();
            // 1. Projekt liegt direkt in der Distribution (\\wsl.localhost\...): kein Mount nötig.
            String linuxDir = base == null ? null : PathMapping.wslUncToLinux(base, snap.distro);
            boolean projectInDistro = linuxDir != null;
            // 2. Projekt liegt auf Windows: nur wenn ein aktiver Mount es abdeckt.
            if (linuxDir == null && base != null) {
                linuxDir = PathMapping.mapIntoMounts(env.home(), snap.mounts, PathMapping.normalize(base));
            }
            // 3. Nicht gemountet, aber der zugeordnete Ordner existiert in der Distribution (zum Beispiel ein Klon).
            if (linuxDir == null && base != null) {
                String normalized = PathMapping.normalize(base);
                if (PathMapping.isWindowsAbsolute(normalized) && !PathMapping.relativeLinux(normalized).isEmpty()) {
                    String candidate = PathMapping.linuxTarget(env.home(), normalized);
                    if (service.dirExists(snap, candidate)) {
                        linuxDir = candidate;
                        Notify.info(project, "Der Projektordner ist nicht gemountet, es gibt aber " + candidate
                                + " in der Sandbox. Claude arbeitet dort in der Linux-Kopie, nicht in deinen Windows-Dateien.");
                    }
                }
            }
            if (linuxDir == null) {
                linuxDir = env.home();
                Notify.info(project, "Der Projektordner ist nicht in der Sandbox eingehängt. Claude startet in " + env.home()
                        + ".\nOrdner fügst du im Tool-Fenster „Claude Sandbox“ hinzu.");
            }

            List<String> command = buildCommand(snap, linuxDir);
            String tabName = "Claude (Sandbox)";
            // Netzwerkpfade (\\wsl...) taugen nicht als Arbeitsverzeichnis eines Windows-Prozesses.
            String windowsWorkDir = base != null && !projectInDistro ? base : System.getProperty("user.home");
            if (snap.externalWindow) {
                try {
                    TerminalLauncher.openExternal("Claude Sandbox", command, com.intellij.ui.JBColor.isBright());
                } catch (java.io.IOException ex) {
                    Notify.error(project, "Das Konsolenfenster ließ sich nicht öffnen: " + ex.getMessage());
                }
                return;
            }
            ApplicationManager.getApplication().invokeLater(
                    () -> TerminalLauncher.open(project, tabName, windowsWorkDir, command), ModalityState.any());
        } catch (SandboxService.SandboxException ex) {
            Notify.error(project, ex.getMessage());
        }
    }

    static List<String> buildCommand(SandboxSettings.State s, String linuxDir) {
        List<String> cmd = new ArrayList<>();
        cmd.add("wsl.exe");
        cmd.add("-d");
        cmd.add(s.distro);
        if (s.linuxUser != null && !s.linuxUser.isBlank()) {
            cmd.add("-u");
            cmd.add(s.linuxUser.trim());
        }
        cmd.add("--cd");
        cmd.add(linuxDir);
        cmd.add("--");
        cmd.add("bash");
        cmd.add("-lic");
        cmd.add(s.claudeCommand == null || s.claudeCommand.isBlank() ? "claude" : s.claudeCommand.trim());
        return cmd;
    }
}
