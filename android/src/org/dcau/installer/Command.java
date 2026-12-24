package org.dcau.installer;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.TimeUnit;

/** The fixed commands that show whether a tree works. Each is one run of its launcher. */
enum Command {
    PROCESSES("Running processes", null),
    DISK("Disk space", "df -h --output=avail,size,pcent /usr"
            + " | awk 'NR == 2 { print $1 \" free of \" $2 \" (\" $3 \" used)\" }'"),
    PACKAGES("Packages", "problems=$(dpkg --audit; apt-get check 2>&1 >/dev/null)\n"
            + "echo \"$(dpkg-query -W | wc -l) packages\"\n"
            + "echo \"${problems:-No broken packages}\"; [ -z \"$problems\" ]"),
    NETWORK("Network", "host=deb.debian.org\n"
            + "address=$(getent ahostsv4 $host | awk '{ print $1; exit }')\n"
            + "[ -n \"$address\" ] || { echo \"Cannot resolve $host\"; exit 1; }\n"
            + "echo \"$host is $address\"\n"
            + "if timeout 10 bash -c \"exec 3<>/dev/tcp/$address/80\" 2>/dev/null; then echo \"Connected to port 80\"\n"
            + "else echo \"Cannot connect to port 80\"; exit 1; fi"),
    ANDROID("Android access", "[ -d /run/android ] || { echo \"This tree runs without Android\"; exit 1; }\n"
            + "echo \"$(getprop ro.product.model), Android $(getprop ro.build.version.release)\"\n"
            + "echo \"$(pm list packages | wc -l) Android packages\"");

    private static final int SECONDS = 30;
    private static final int LIMIT = 64 * 1024;

    final String title;
    /** Runs in Debian. Null asks the launcher itself. */
    private final String script;

    Command(String title, String script) {
        this.title = title;
        this.script = script;
    }

    /** Runs in the tree, which is on for that long if it was off. Returns the output. */
    String run(String tree, boolean android) throws IOException {
        if (script == null) {
            String list = Root.run(Tree.launch(tree, "--list")).trim();
            return list.indexOf('\n') < 0 ? "Nothing is running" : list.replace('\t', ' ');
        }
        // The launcher takes over the process of the shell, whose PID is the session ID.
        Process process = Root.start("echo $$; exec " + (android
                ? Tree.launch(tree, "/bin/bash", "-c", script)
                : Tree.launch(tree, "--no-android", "/bin/bash", "-c", script)), true);
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        Thread reader = new Thread(() -> read(process.getInputStream(), out));
        reader.start();
        try {
            boolean ended = process.waitFor(SECONDS, TimeUnit.SECONDS);
            if (!ended) stop(tree, text(out));
            reader.join(1000);
            String text = text(out);
            int line = text.indexOf('\n');
            String output = line < 0 ? "" : text.substring(line + 1).trim();
            if (!text.matches("(?s)[0-9]+\n.*")) throw new IOException(Root.explain(text.trim()));
            if (!ended) return (output + "\nStopped after " + SECONDS + " seconds").trim();
            int status = process.exitValue();
            return status == 0 ? output : (output + "\nExit " + status).trim();
        } catch (InterruptedException e) {
            throw new IOException("Interrupted");
        } finally {
            process.destroy();
        }
    }

    private static void stop(String tree, String text) throws IOException {
        int line = text.indexOf('\n');
        if (line > 0) Root.run(Tree.launch(tree, "--stop", text.substring(0, line)));
    }

    private static void read(InputStream in, ByteArrayOutputStream out) {
        byte[] buffer = new byte[8192];
        try {
            int n;
            while ((n = in.read(buffer)) > 0) {
                synchronized (out) {
                    if (out.size() < LIMIT) out.write(buffer, 0, n);
                }
            }
        } catch (IOException ignored) {
            // Closed because the command has ended.
        }
    }

    private static String text(ByteArrayOutputStream out) {
        synchronized (out) {
            return new String(out.toByteArray(), StandardCharsets.UTF_8);
        }
    }
}
