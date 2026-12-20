package com.claudesandbox.ide;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;

/**
 * Ruft wsl.exe auf. Skripte werden über stdin an "sh -s" übergeben. So gibt es kein
 * Quoting-Problem mit Windows-Pfaden und Backslashes auf der Kommandozeile.
 */
final class WslRunner {
    private WslRunner() {
    }

    record Result(int exitCode, String out, String err) {
        boolean ok() {
            return exitCode == 0;
        }

        String message() {
            String m = err.isBlank() ? out : err;
            return m.trim();
        }
    }

    static Result exec(List<String> wslArgs, String stdin, int timeoutSeconds) throws IOException, InterruptedException {
        List<String> cmd = new ArrayList<>();
        cmd.add("wsl.exe");
        cmd.addAll(wslArgs);
        Process p = new ProcessBuilder(cmd).start();
        CompletableFuture<byte[]> out = CompletableFuture.supplyAsync(() -> readAll(p.getInputStream()));
        CompletableFuture<byte[]> err = CompletableFuture.supplyAsync(() -> readAll(p.getErrorStream()));
        try (OutputStream os = p.getOutputStream()) {
            if (stdin != null) {
                os.write(stdin.getBytes(StandardCharsets.UTF_8));
            }
        } catch (IOException ignored) {
            // Prozess hat sich beendet, bevor er die Eingabe gelesen hat. Das Ergebnis steht in Exit-Code und stderr.
        }
        if (!p.waitFor(timeoutSeconds, TimeUnit.SECONDS)) {
            p.destroyForcibly();
            throw new IOException("wsl.exe antwortet nicht (Zeitüberschreitung nach " + timeoutSeconds + " s)");
        }
        return new Result(p.exitValue(), decode(out.join()), decode(err.join()));
    }

    /** Führt ein sh-Skript in der Distribution aus. root = true nutzt "wsl -u root" (ohne Passwort). */
    static Result sh(String distro, String user, boolean root, String script) throws IOException, InterruptedException {
        List<String> args = new ArrayList<>();
        args.add("-d");
        args.add(distro);
        if (root) {
            args.add("-u");
            args.add("root");
        } else if (user != null && !user.isBlank()) {
            args.add("-u");
            args.add(user.trim());
        }
        args.add("--cd");
        args.add("~");
        args.add("--");
        args.add("sh");
        args.add("-s");
        return exec(args, script.endsWith("\n") ? script : script + "\n", 60);
    }

    /** Einfaches Quoting für sh: 'text' mit maskierten Hochkommas. */
    static String q(String s) {
        return "'" + s.replace("'", "'\\''") + "'";
    }

    private static byte[] readAll(InputStream in) {
        try (in) {
            return in.readAllBytes();
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }

    /** wsl.exe schreibt eigene Meldungen als UTF-16LE, Linux-Programme als UTF-8. */
    static String decode(byte[] b) {
        boolean utf16 = b.length >= 2 && b[0] != 0 && b[1] == 0;
        String s = new String(b, utf16 ? StandardCharsets.UTF_16LE : StandardCharsets.UTF_8);
        return s.replace("﻿", "").replace("\r", "").replace("\0", "");
    }
}
