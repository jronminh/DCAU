package org.dcau.installer;

import android.content.Context;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

/** Runs the commands of install/device.sh as root. */
final class Root {
    interface Progress {
        void update(long bytes);
    }

    private static final String[] SU = {
            "su", "/system_ext/bin/su", "/system/bin/su", "/system/xbin/su", "/debug_ramdisk/su"
    };
    static final String DENIED =
            "DCAU has no root access.\n\n"
            + "Magisk 31.1 and newer do not show a root prompt. Open Magisk, go to "
            + "Superuser > Grant Superuser and enable DCAU, then come back here.";

    private Root() {
    }

    static String explain(String error) {
        return error.contains("Permission denied") && error.length() < 60 ? DENIED : error;
    }

    static String quote(String value) {
        return "'" + value.replace("'", "'\\''") + "'";
    }

    /** Runs a command and returns what it prints. */
    static String run(Context context, String... command) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        run(context, out, null, command);
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }

    static void run(Context context, OutputStream out, Progress progress, String... command)
            throws IOException {
        Process process = start(context, command);
        process.getOutputStream().close();
        ByteArrayOutputStream errors = new ByteArrayOutputStream();
        Thread reader = new Thread(() -> {
            try {
                copy(process.getErrorStream(), errors, null);
            } catch (IOException ignored) {
                // The exit status still tells whether the command worked.
            }
        });
        reader.start();
        try {
            copy(process.getInputStream(), out, progress);
            int code = process.waitFor();
            reader.join(1000);
            if (code == 0) return;
            String message = new String(errors.toByteArray(), StandardCharsets.UTF_8).trim();
            message = explain(message);
            if (message.isEmpty()) message = "The root command ended with status " + code;
            if (message.length() > 800) message = message.substring(message.length() - 800);
            throw new IOException(message);
        } catch (InterruptedException e) {
            throw new IOException("Interrupted");
        } finally {
            process.destroy();
        }
    }

    /** Starts a command and leaves its input open. */
    static Process start(Context context, String... command) throws IOException {
        StringBuilder script = new StringBuilder("set --");
        for (String word : command) script.append(' ').append(quote(word));
        script.append('\n').append(text(context, "device.sh"));
        for (String su : SU) {
            try {
                return new ProcessBuilder(su, "-c", script.toString()).start();
            } catch (IOException ignored) {
                // Try the next location.
            }
        }
        throw new IOException(DENIED);
    }

    static void copy(InputStream in, OutputStream out, Progress progress) throws IOException {
        byte[] buffer = new byte[65536];
        long done = 0;
        long last = 0;
        int n;
        while ((n = in.read(buffer)) > 0) {
            out.write(buffer, 0, n);
            done += n;
            long now = System.currentTimeMillis();
            if (progress != null && now - last >= 200) {
                last = now;
                progress.update(done);
            }
        }
    }

    static String text(Context context, String asset) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (InputStream in = context.getAssets().open(asset)) {
            copy(in, out, null);
        }
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }

    /** Copies a stream to a file that root can read. */
    static File save(Context context, InputStream in, String name, Progress progress)
            throws IOException {
        File file = new File(context.getCacheDir(), name);
        try (InputStream source = in; OutputStream out = new FileOutputStream(file)) {
            copy(source, out, progress);
        } catch (IOException e) {
            file.delete();
            throw e;
        }
        return file;
    }
}
