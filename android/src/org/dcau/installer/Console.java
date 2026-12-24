package org.dcau.installer;

import android.app.Activity;
import android.graphics.Typeface;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.util.HashMap;
import java.util.Map;
import java.util.function.Consumer;

/** Shows the commands sent to one tree and their output. */
final class Console {
    private static final class Row {
        TextView output;
        TextView state;
    }

    final String tree;
    final ScrollView view;
    private final Activity activity;
    private final Consumer<String> reuse;
    private final Consumer<Command> stop;
    private final LinearLayout list;
    private final Map<Command, Row> rows = new HashMap<>();

    /** reuse receives a command that the user tapped, stop one whose state line was tapped. */
    Console(Activity activity, String tree, Consumer<String> reuse, Consumer<Command> stop) {
        this.activity = activity;
        this.tree = tree;
        this.reuse = reuse;
        this.stop = stop;
        list = Views.column(activity);
        int side = Views.dp(activity, 16);
        list.setPadding(side, side / 2, side, side);
        view = new ScrollView(activity);
        view.setFillViewport(true);
        view.addView(list);
        fill();
    }

    /** Shows all commands again, after some were forgotten. */
    void fill() {
        rows.clear();
        list.removeAllViews();
        for (Command command : Command.of(tree)) update(command);
        if (rows.isEmpty()) {
            list.addView(Views.faint(activity, "Each command runs as root in its own shell and ends "
                    + "with the app. Use a terminal for long work and interactive programs."));
        }
    }

    void update(Command command) {
        boolean bottom = view.getScrollY() + view.getHeight() >= list.getHeight() - Views.dp(activity, 24);
        Row row = rows.get(command);
        if (row == null) {
            if (rows.isEmpty()) list.removeAllViews();
            row = add(command);
            bottom = true;
        }
        String output = command.failure != null ? command.failure : command.output();
        row.output.setText(output);
        row.output.setVisibility(output.isEmpty() ? View.GONE : View.VISIBLE);

        boolean alive = command.running && !command.session.isEmpty();
        String text;
        if (command.running) {
            text = alive ? "Running · tap to stop" : "Starting…";
        } else if (command.stopped) {
            text = "Stopped";
        } else if (command.failure != null) {
            text = "Did not run";
        } else {
            text = command.status == 0 ? "" : "Exit " + command.status;
        }
        row.state.setText(text);
        row.state.setVisibility(text.isEmpty() ? View.GONE : View.VISIBLE);
        int pad = alive ? Views.dp(activity, 8) : 0;
        row.state.setPadding(0, pad, 0, pad);
        row.state.setOnClickListener(alive ? v -> stop.accept(command) : null);
        row.state.setClickable(alive);
        if (bottom) view.post(() -> view.scrollTo(0, list.getHeight()));
    }

    private Row add(Command command) {
        TextView title = Views.code(activity, "# " + command.text);
        title.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        title.setPadding(0, Views.dp(activity, 14), 0, Views.dp(activity, 2));
        title.setOnClickListener(v -> reuse.accept(command.text));
        Row row = new Row();
        row.output = Views.code(activity, "");
        row.output.setTextIsSelectable(true);
        row.state = Views.faint(activity, "");
        list.addView(title);
        list.addView(row.output);
        list.addView(row.state);
        rows.put(command, row);
        return row;
    }
}
