package com.claudesandbox.ide;

import com.intellij.openapi.project.Project;
import com.intellij.openapi.project.ProjectManagerListener;
import com.intellij.openapi.util.SystemInfo;
import org.jetbrains.annotations.NotNull;

import java.util.List;

/**
 * Beim Schließen eines Projekts (auch beim Beenden der IDE): Die Ordner dieser Instanz werden freigegeben.
 * Getrennt wird nur, was keine andere offene Instanz mehr braucht.
 * <p>
 * Das läuft bewusst im Vordergrund, damit die Mounts weg sind, bevor die IDE verschwindet. Bei einem Absturz
 * greift stattdessen die Prüfung auf tote Instanzen beim nächsten Mounten oder Schließen.
 */
public final class SandboxProjectListener implements ProjectManagerListener {

    @Override
    public void projectClosing(@NotNull Project project) {
        if (!SystemInfo.isWindows) {
            return;
        }
        // Nur globale Einstellungen nötig (Distribution, Benutzer). Die Besitzer-Datei kennt die Ordner.
        SandboxSettings.State snap = SandboxSettings.getInstance().snapshot();
        List<String> problems = SandboxService.getInstance().release(Leases.Instance.of(project), snap);
        if (!problems.isEmpty()) {
            Notify.warn(null, "Beim Freigeben der Ordner:\n" + String.join("\n", problems));
        }
    }
}
