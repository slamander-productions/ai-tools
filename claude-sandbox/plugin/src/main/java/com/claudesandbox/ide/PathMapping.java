package com.claudesandbox.ide;

import java.util.List;

/**
 * Abbildung Windows-Pfad -> Linux-Pfad in der Sandbox.
 *
 * <pre>
 *   C:/Projects        ->  ~/Projects
 *   C:/Users/me/code   ->  ~/Users/me/code
 *   D:/data            ->  ~/D/data      (andere Laufwerke bekommen den Laufwerksbuchstaben als Ordner)
 * </pre>
 *
 * Die Windows-Struktur ab C: bleibt damit im Home-Verzeichnis der Distribution erhalten.
 */
final class PathMapping {
    private PathMapping() {
    }

    /** Vereinheitlicht auf "C:/Ordner/Unterordner" (Vorwärtsstriche, Laufwerksbuchstabe groß, kein Schlussstrich). */
    static String normalize(String path) {
        String s = path.trim().replace('\\', '/');
        while (s.length() > 3 && s.endsWith("/")) {
            s = s.substring(0, s.length() - 1);
        }
        if (s.length() >= 2 && s.charAt(1) == ':') {
            s = Character.toUpperCase(s.charAt(0)) + s.substring(1);
        }
        if (s.length() == 2 && s.charAt(1) == ':') {
            s += "/";
        }
        return s;
    }

    static boolean isWindowsAbsolute(String normalized) {
        return normalized.length() >= 3
                && Character.isLetter(normalized.charAt(0))
                && normalized.charAt(1) == ':'
                && normalized.charAt(2) == '/';
    }

    /** Wurzel eines Laufwerks, zum Beispiel "C:/". */
    static boolean isDriveRoot(String normalized) {
        return normalized.length() == 3 && isWindowsAbsolute(normalized);
    }

    /**
     * Pfad relativ zum Linux-Home. C:/Projects ergibt "Projects", D:/data ergibt "D/data".
     * Die Wurzel von C: ergibt "" und darf nicht gemountet werden (sie würde das Home überdecken).
     */
    static String relativeLinux(String windowsPath) {
        String n = normalize(windowsPath);
        char drive = n.charAt(0);
        String rest = n.length() > 3 ? n.substring(3) : "";
        if (drive == 'C') {
            return rest;
        }
        return rest.isEmpty() ? String.valueOf(drive) : drive + "/" + rest;
    }

    /**
     * Projekte, die direkt in der Distribution liegen, öffnet die IDE über einen Netzwerkpfad:
     * \\wsl.localhost\Distro\home\me\proj oder \\wsl$\Distro\home\me\proj ergibt /home/me/proj.
     * Gibt null zurück, wenn es kein solcher Pfad ist oder er zu einer anderen Distribution gehört.
     */
    static String wslUncToLinux(String path, String distro) {
        String p = path.trim().replace('\\', '/');
        if (!p.startsWith("//")) {
            return null;
        }
        String[] parts = p.substring(2).split("/", 3);
        if (parts.length < 2) {
            return null;
        }
        String host = parts[0].toLowerCase();
        if (!host.equals("wsl$") && !host.equals("wsl.localhost")) {
            return null;
        }
        if (!parts[1].equalsIgnoreCase(distro.trim())) {
            return null;
        }
        String rest = parts.length > 2 ? parts[2] : "";
        while (rest.endsWith("/")) {
            rest = rest.substring(0, rest.length() - 1);
        }
        return "/" + rest;
    }

    /** Anzeige mit Tilde, zum Beispiel "~/Projects". */
    static String displayTarget(String windowsPath) {
        String rel = relativeLinux(windowsPath);
        return rel.isEmpty() ? "~" : "~/" + rel;
    }

    static String linuxTarget(String home, String windowsPath) {
        String rel = relativeLinux(windowsPath);
        return rel.isEmpty() ? home : home + "/" + rel;
    }

    /** Quelle für "mount -t drvfs", zum Beispiel C:\Projects. */
    static String drvfsSource(String windowsPath) {
        return normalize(windowsPath).replace('/', '\\');
    }

    static int depth(String windowsPath) {
        String rel = relativeLinux(windowsPath);
        if (rel.isEmpty()) {
            return 0;
        }
        int d = 1;
        for (int i = 0; i < rel.length(); i++) {
            if (rel.charAt(i) == '/') {
                d++;
            }
        }
        return d;
    }

    /**
     * Linux-Pfad für einen beliebigen Windows-Pfad, sofern er in einem aktiven Mount liegt.
     * Bei verschachtelten Mounts gewinnt der tiefste. Sonst null.
     */
    static String mapIntoMounts(String home, List<SandboxSettings.MountEntry> mounts, String windowsPath) {
        String path = normalize(windowsPath);
        SandboxSettings.MountEntry best = null;
        String bestNorm = "";
        for (SandboxSettings.MountEntry m : mounts) {
            if (!m.enabled) {
                continue;
            }
            String base = normalize(m.windowsPath);
            boolean covers = path.equals(base) || path.startsWith(base.endsWith("/") ? base : base + "/");
            if (covers && base.length() > bestNorm.length()) {
                best = m;
                bestNorm = base;
            }
        }
        if (best == null) {
            return null;
        }
        String tail = path.substring(bestNorm.length());
        if (tail.startsWith("/")) {
            tail = tail.substring(1);
        }
        String target = linuxTarget(home, best.windowsPath);
        return tail.isEmpty() ? target : target + "/" + tail;
    }
}
