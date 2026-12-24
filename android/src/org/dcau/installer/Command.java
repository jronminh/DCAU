package org.dcau.installer;

import android.os.Handler;
import android.os.Looper;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;

/**
 * A command sent to a tree: one run of its launcher. It belongs to the app, which
 * keeps its output in memory until the app ends. Use it on the UI thread only.
 */
final class Command {
    private static final int LIMIT = 128 * 1024;
    private static final int HISTORY = 20;
    private static final Handler UI = new Handler(Looper.getMainLooper());
    private static final Map<String, List<Command>> ALL = new HashMap<>();

    /** Hears about new output and states. Null while there is no page. */
    static Consumer<Command> listener;

    final String tree;
    final String text;
    /** ID for "launch --stop", empty until the launcher runs. */
    String session = "";
    boolean running = true;
    boolean stopped;
    int status;
    /** Why the command could not run, or null. */
    String failure;

    private byte[] output = new byte[0];
    /** Filled by the reader and emptied by the UI thread. */
    private final ByteArrayOutputStream fresh = new ByteArrayOutputStream();
    private boolean posted;

    private Command(String tree, String text) {
        this.tree = tree;
        this.text = text;
    }

    static List<Command> of(String tree) {
        return ALL.computeIfAbsent(tree, name -> new ArrayList<>());
    }

    /** Forgets the commands that have ended, except the newest ones. */
    static void forget(String tree, int keep) {
        List<Command> commands = of(tree);
        int ended = 0;
        for (int i = commands.size() - 1; i >= 0; i--) {
            if (!commands.get(i).running && ++ended > keep) commands.remove(i);
        }
    }

    static Command send(String tree, boolean android, String text) {
        Command command = new Command(tree, text);
        forget(tree, HISTORY - 1);
        of(tree).add(command);
        // The launcher takes over the process of the shell, whose PID is the session ID.
        String launch = (android ? "" : "--no-android ") + Root.command("/usr/bin/env",
                "HOME=/root", "USER=root", "LOGNAME=root", "SHELL=/bin/bash", "TERM=dumb",
                "DEBIAN_FRONTEND=noninteractive",
                "/bin/bash", "-lc", "cd; eval \"$1\"", "bash", text);
        String line = "echo $$; exec " + Root.quote(Tree.PARENT + tree + "/launch") + " " + launch;
        new Thread(() -> command.follow(line)).start();
        return command;
    }

    private void follow(String line) {
        try {
            Process process = Root.start(line, true);
            Thread reader = new Thread(() -> read(process.getInputStream()));
            reader.start();
            int code = process.waitFor();
            // A daemon can keep the output open after its command has ended.
            reader.join(1000);
            UI.post(() -> end(code, null));
        } catch (IOException | InterruptedException e) {
            UI.post(() -> end(-1, e.getMessage()));
        }
    }

    private void read(InputStream in) {
        ByteArrayOutputStream first = new ByteArrayOutputStream();
        byte[] buffer = new byte[16384];
        try {
            int b;
            while ((b = in.read()) >= 0 && b != '\n') first.write(b);
            String id = new String(first.toByteArray(), StandardCharsets.UTF_8);
            if (id.matches("[0-9]+")) {
                UI.post(() -> {
                    session = id;
                    changed();
                });
            } else { // An error of su.
                first.write('\n');
                add(first.toByteArray(), first.size());
            }
            int n;
            while ((n = in.read(buffer)) > 0) add(buffer, n);
        } catch (IOException ignored) {
            // Closed because the command has ended.
        }
    }

    /** Collects output for a moment, so that a busy command does not flood the page. */
    private void add(byte[] data, int size) {
        synchronized (fresh) {
            if (fresh.size() > LIMIT) fresh.reset();
            fresh.write(data, 0, size);
            if (posted) return;
            posted = true;
        }
        UI.postDelayed(() -> {
            take();
            changed();
        }, 200);
    }

    private void take() {
        byte[] data;
        synchronized (fresh) {
            data = fresh.toByteArray();
            fresh.reset();
            posted = false;
        }
        int size = Math.min(data.length, LIMIT);
        int keep = Math.min(output.length, LIMIT - size);
        byte[] all = new byte[keep + size];
        System.arraycopy(output, output.length - keep, all, 0, keep);
        System.arraycopy(data, data.length - size, all, keep, size);
        output = all;
    }

    private void end(int code, String reason) {
        take();
        running = false;
        status = code;
        failure = reason;
        if (code != 0 && session.isEmpty() && reason == null) failure = Root.explain(output().trim());
        changed();
    }

    private void changed() {
        if (listener != null) listener.accept(this);
    }

    /** The output without colors, and without lines that a progress display has overwritten. */
    String output() {
        return new String(output, StandardCharsets.UTF_8)
                .replaceAll("\u001b\\[[0-9;?]*[ -/]*[@-~]|\u001b[()][A-Z0-9]", "")
                .replaceAll("\r+\n", "\n")
                .replaceAll("[^\n]*\r(?=[^\n])", "")
                .replaceAll("[\\x00-\\x08\\x0b-\\x1f]", "")
                .replaceAll("\n+$", "");
    }
}
