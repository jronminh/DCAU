package org.dcau.installer;

import android.app.Activity;
import android.graphics.Typeface;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.function.Consumer;

/** Shows the commands sent to one tree and their output while "watch" runs. */
final class Console {
    private static final int LIMIT = 128 * 1024;

    interface Listener {
        void power(boolean on);

        /** The user tapped the state line of a command that still runs. */
        void stop(String session, String command);

        void failed(String message);
    }

    private static final class Entry {
        final String session;
        final String command;
        final TextView output;
        final TextView state;
        byte[] bytes = new byte[0];

        Entry(String session, String command, TextView output, TextView state) {
            this.session = session;
            this.command = command;
            this.output = output;
            this.state = state;
        }
    }

    final String tree;
    final ScrollView view;
    private final Activity activity;
    private final Listener listener;
    private final Consumer<String> reuse;
    private final LinearLayout list;
    private final TextView empty;
    private final Map<String, Entry> entries = new LinkedHashMap<>();
    private Process process;

    /** reuse receives a command that the user tapped. */
    Console(Activity activity, String tree, Listener listener, Consumer<String> reuse) {
        this.activity = activity;
        this.tree = tree;
        this.listener = listener;
        this.reuse = reuse;
        list = Views.column(activity);
        int side = Views.dp(activity, 16);
        list.setPadding(side, side / 2, side, side);
        empty = Views.faint(activity, "Commands run as root in their own shell. "
                + "They keep running when the app closes.");
        list.addView(empty);
        view = new ScrollView(activity);
        view.setFillViewport(true);
        view.addView(list);
    }

    void start() {
        if (process != null) return;
        entries.clear();
        list.removeAllViews();
        list.addView(empty);
        empty.setVisibility(View.VISIBLE);
        new Thread(() -> {
            Process started;
            try {
                started = Root.start(activity, "watch", tree);
            } catch (IOException e) {
                activity.runOnUiThread(() -> listener.failed(e.getMessage()));
                return;
            }
            activity.runOnUiThread(() -> {
                if (process != null || wanted == false) {
                    close(started);
                    return;
                }
                process = started;
                new Thread(() -> read(started)).start();
            });
        }).start();
        wanted = true;
    }

    private boolean wanted;

    void stop() {
        wanted = false;
        if (process != null) close(process);
        process = null;
    }

    /** watch ends when its input ends. */
    private static void close(Process process) {
        try {
            process.getOutputStream().close();
        } catch (IOException ignored) {
            // It has ended already.
        }
        process.destroy();
    }

    private void read(Process source) {
        String failure = null;
        try (DataInputStream in = new DataInputStream(
                new java.io.BufferedInputStream(source.getInputStream()))) {
            String line;
            while ((line = line(in)) != null) {
                String[] words = line.split(" ", 4);
                byte[] data = null;
                if (words[0].equals("output")) {
                    data = new byte[Integer.parseInt(words[2])];
                    in.readFully(data);
                }
                byte[] output = data;
                activity.runOnUiThread(() -> {
                    if (process == source) handle(words, output);
                });
            }
            ByteArrayOutputStream errors = new ByteArrayOutputStream();
            Root.copy(source.getErrorStream(), errors, null);
            failure = new String(errors.toByteArray(), StandardCharsets.UTF_8).trim();
        } catch (IOException | RuntimeException e) {
            failure = e.toString();
        }
        String message = failure.isEmpty() ? "The connection to the tree ended" : failure;
        activity.runOnUiThread(() -> {
            if (process != source) return;
            process = null;
            listener.failed(message);
        });
    }

    private static String line(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        int b;
        while ((b = in.read()) >= 0) {
            if (b == '\n') return new String(out.toByteArray(), StandardCharsets.UTF_8);
            out.write(b);
        }
        return null;
    }

    private void handle(String[] words, byte[] output) {
        boolean bottom = view.getScrollY() + view.getHeight() >= list.getHeight() - Views.dp(activity, 24);
        switch (words[0]) {
            case "on":
            case "off":
                listener.power(words[0].equals("on"));
                return;
            case "command":
                add(words[1], words[2], words.length > 3 ? words[3] : "");
                bottom = true;
                break;
            case "output":
                append(entries.get(words[1]), output);
                break;
            case "state":
                state(entries.get(words[1]), words[2], words.length > 3 ? words[3] : "");
                break;
            default:
                return;
        }
        if (bottom) view.post(() -> view.scrollTo(0, list.getHeight()));
    }

    private void add(String key, String session, String command) {
        empty.setVisibility(View.GONE);
        TextView title = Views.code(activity, "# " + command);
        title.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        title.setPadding(0, Views.dp(activity, 14), 0, Views.dp(activity, 2));
        title.setOnClickListener(v -> reuse.accept(command));
        TextView output = Views.code(activity, "");
        output.setTextIsSelectable(true);
        output.setVisibility(View.GONE);
        TextView state = Views.faint(activity, "");
        list.addView(title);
        list.addView(output);
        list.addView(state);
        entries.put(key, new Entry(session, command, output, state));
    }

    private static void append(Entry entry, byte[] data) {
        if (entry == null) return;
        int keep = Math.min(entry.bytes.length, Math.max(0, LIMIT - data.length));
        byte[] all = new byte[keep + data.length];
        System.arraycopy(entry.bytes, entry.bytes.length - keep, all, 0, keep);
        System.arraycopy(data, 0, all, keep, data.length);
        entry.bytes = all;
        entry.output.setText(clean(new String(all, StandardCharsets.UTF_8)));
        entry.output.setVisibility(View.VISIBLE);
    }

    /** Removes colors, and lines that a progress display has overwritten. */
    static String clean(String text) {
        return text.replaceAll("\u001b\\[[0-9;?]*[ -/]*[@-~]|\u001b[()][A-Z0-9]", "")
                .replaceAll("\r+\n", "\n")
                .replaceAll("[^\n]*\r(?=[^\n])", "")
                .replaceAll("[\\x00-\\x08\\x0b-\\x1f]", "")
                .replaceAll("\n+$", "");
    }

    private void state(Entry entry, String state, String status) {
        if (entry == null) return;
        TextView view = entry.state;
        boolean alive = state.equals("running") || state.equals("daemon");
        String text;
        if (state.equals("running")) {
            text = "Running · tap to stop";
        } else if (state.equals("daemon")) {
            text = (status.equals("0") ? "Runs in the background" : "Exit " + status + ", still running")
                    + " · tap to stop";
        } else if (state.equals("interrupted")) {
            text = "Interrupted";
        } else {
            text = state.equals("0") ? "" : "Exit " + state;
        }
        view.setText(text);
        view.setVisibility(text.isEmpty() ? View.GONE : View.VISIBLE);
        int pad = alive ? Views.dp(activity, 8) : 0;
        view.setPadding(0, pad, 0, pad);
        view.setOnClickListener(alive ? v -> listener.stop(entry.session, entry.command) : null);
        view.setClickable(alive);
    }
}
