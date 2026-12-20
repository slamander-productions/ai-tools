package com.claudesandbox.ide;

import com.intellij.openapi.application.ApplicationManager;
import com.intellij.openapi.diagnostic.Logger;
import com.intellij.openapi.project.DumbAware;
import com.intellij.openapi.project.Project;
import com.intellij.openapi.startup.StartupActivity;
import com.intellij.openapi.util.SystemInfo;
import org.jetbrains.annotations.NotNull;

import java.util.List;

/**
 * Beim Öffnen eines Projekts: Die Ordner dieses Projekts (aus {@code .sandbox/mounts.json}) werden
 * automatisch eingehängt, ohne dass man vorher den Claude-Button drücken muss.
 */
public final class StartupMounter implements StartupActivity.DumbAware, DumbAware {
    private static final Logger LOG = Logger.getInstance(StartupMounter.class);

    @Override
    public void runActivity(@NotNull Project project) {
        if (!SystemInfo.isWindows) {
            return;
        }
        SandboxSettings.State snap = ProjectMounts.getInstance(project).effectiveSnapshot();
        // Ohne aktivierte Einträge nichts tun, damit WSL nicht unnötig gestartet wird.
        if (!snap.autoMountOnStart || snap.mounts.stream().noneMatch(m -> m.enabled)) {
            LOG.info("Claude Sandbox: Auto-Mount übersprungen für " + project.getBasePath()
                    + " (autoMountOnStart=" + snap.autoMountOnStart + ", Einträge=" + snap.mounts.size() + ")");
            return;
        }
        LOG.info("Claude Sandbox: Auto-Mount beim Öffnen von " + project.getBasePath());
        Leases.Instance me = Leases.Instance.of(project);
        ApplicationManager.getApplication().executeOnPooledThread(() -> {
            SandboxService service = SandboxService.getInstance();
            try {
                if (!service.distroExists(snap.distro)) {
                    LOG.info("Claude Sandbox: Distribution " + snap.distro + " nicht gefunden, kein Auto-Mount");
                    return;
                }
            } catch (SandboxService.SandboxException e) {
                LOG.info("Claude Sandbox: Auto-Mount übersprungen: " + e.getMessage());
                return;
            }
            List<String> problems = service.syncInstance(me, snap);
            if (!problems.isEmpty()) {
                Notify.warn(project, "Beim Einhängen der Ordner:\n" + String.join("\n", problems));
            }
        });
    }
}
