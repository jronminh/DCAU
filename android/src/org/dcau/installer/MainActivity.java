package org.dcau.installer;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ContentValues;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.TypedArray;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.PowerManager;
import android.provider.MediaStore;
import android.text.InputType;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import android.widget.Toast;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.security.MessageDigest;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Set;

/** Lists the trees in /data/local/chroot and manages one of them at a time. */
public class MainActivity extends Activity {
    private static final int REQUEST_ARCHIVE = 1;
    private static final int MATCH = LinearLayout.LayoutParams.MATCH_PARENT;
    private static final int WRAP = LinearLayout.LayoutParams.WRAP_CONTENT;

    private interface Work {
        /** Returns a message for the user, or null. */
        String run() throws Exception;
    }

    private LinearLayout page;
    private TextView progressText;
    private View progress;
    private SharedPreferences settings;
    private PowerManager.WakeLock wakeLock;

    private Tree.Listing listing;
    private String error;
    /** The tree on screen, or null for the list. */
    private String selected;
    /** The name typed before choosing an archive. */
    private String newName;
    private String ownVersion = "";
    private String ownRevision = "";
    private boolean busy;

    @Override
    protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        settings = getSharedPreferences("trees", MODE_PRIVATE);
        wakeLock = getSystemService(PowerManager.class)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "dcau:work");
        wakeLock.setReferenceCounted(false);
        if (saved != null) {
            selected = saved.getString("selected");
            newName = saved.getString("newName");
        }
        try {
            for (String line : Root.text(this, "payload.info").split("\n")) {
                if (line.startsWith("DCAU_VERSION=")) ownVersion = line.substring(13);
                if (line.startsWith("REVISION=")) ownRevision = line.substring(9);
            }
        } catch (IOException e) {
            error = e.getMessage();
        }

        LinearLayout root = column();
        root.setFitsSystemWindows(true);
        LinearLayout bar = new LinearLayout(this);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(20), dp(8), dp(20), dp(8));
        bar.addView(new ProgressBar(this), new LinearLayout.LayoutParams(dp(24), dp(24)));
        progressText = label("", 14);
        progressText.setPadding(dp(12), 0, 0, 0);
        bar.addView(progressText);
        progress = bar;
        page = column();
        page.setPadding(dp(20), dp(16), dp(20), dp(24));
        ScrollView scroll = new ScrollView(this);
        scroll.addView(page);
        root.addView(scroll, new LinearLayout.LayoutParams(MATCH, 0, 1));
        root.addView(progress);
        setContentView(root);
        progress.setVisibility(View.GONE);
    }

    @Override
    protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putString("selected", selected);
        state.putString("newName", newName);
    }

    @Override
    protected void onResume() {
        super.onResume();
        refresh();
    }

    @Override
    public void onBackPressed() {
        if (selected == null) {
            super.onBackPressed();
        } else if (!busy) {
            show(null);
        }
    }

    // Work

    private void refresh() {
        work("Reading the trees…", () -> null);
    }

    /** Runs work outside the UI thread, then reads all trees again. */
    private void work(String text, Work work) {
        if (busy) return;
        busy = true;
        error = null;
        progressText.setText(text);
        progress.setVisibility(View.VISIBLE);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        wakeLock.acquire(60 * 60 * 1000L);
        draw();
        new Thread(() -> {
            String message = null;
            String failure = null;
            Tree.Listing result = null;
            try {
                message = work.run();
            } catch (Exception e) {
                failure = describe(e);
            }
            try {
                result = Tree.parse(Root.run(this, "list"));
            } catch (Exception e) {
                if (failure == null) failure = describe(e);
            }
            String done = message;
            String failed = failure;
            Tree.Listing trees = result;
            runOnUiThread(() -> {
                busy = false;
                wakeLock.release();
                getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                progress.setVisibility(View.GONE);
                listing = trees;
                error = failed;
                if (trees != null && selected != null && trees.find(selected) == null) selected = null;
                if (done != null) Toast.makeText(this, done, Toast.LENGTH_LONG).show();
                if (!isDestroyed()) draw();
            });
        }).start();
    }

    private void progress(String text) {
        runOnUiThread(() -> progressText.setText(text));
    }

    private static String describe(Exception e) {
        String message = e.getMessage();
        return message == null || message.isEmpty() ? e.toString() : message;
    }

    private static String megabytes(long bytes) {
        return String.format(Locale.US, "%.1f MB", bytes / 1048576.0);
    }

    // Pages

    private void show(String name) {
        selected = name;
        error = null;
        draw();
    }

    private void draw() {
        page.removeAllViews();
        Tree tree = listing == null || selected == null ? null : listing.find(selected);
        if (tree == null) {
            drawList();
        } else {
            drawTree(tree);
        }
        if (busy) disable(page);
    }

    private void disable(View view) {
        if (view instanceof LinearLayout) {
            LinearLayout group = (LinearLayout) view;
            for (int i = 0; i < group.getChildCount(); i++) disable(group.getChildAt(i));
        }
        if (view.isClickable()) view.setEnabled(false);
    }

    private void drawError() {
        if (error == null) return;
        TextView view = label(error, 14);
        view.setTextColor(0xFFD32F2F);
        view.setTextIsSelectable(true);
        view.setPadding(0, dp(12), 0, dp(4));
        page.addView(view);
    }

    private void drawList() {
        page.addView(title("DCAU"));
        page.addView(faint("Version " + ownVersion));
        drawError();
        if (listing != null) {
            for (Tree tree : listing.trees) {
                LinearLayout row = row(() -> show(tree.name));
                row.addView(label(tree.name, 18));
                row.addView(faint(tree.stateText()));
                page.addView(row);
            }
            if (listing.trees.isEmpty()) {
                TextView empty = label("There are no trees yet.", 16);
                empty.setPadding(0, dp(20), 0, dp(8));
                page.addView(empty);
            }
            page.addView(button("Install a new tree", this::askName));
        }
        page.addView(button("Refresh", this::refresh));
    }

    private void drawTree(Tree tree) {
        page.addView(title(tree.name));
        page.addView(label(tree.stateText(), 16));
        StringBuilder facts = new StringBuilder();
        if (!tree.debian.isEmpty()) facts.append("Debian ").append(tree.debian).append('\n');
        if (!tree.version.isEmpty()) {
            facts.append("DCAU ").append(tree.version).append(" (").append(tree.revision).append(")\n");
        }
        if (tree.on()) facts.append(tree.android ? "Android is available inside\n" : "Without Android\n");
        page.addView(faint(facts.append(tree.path()).toString()));
        drawError();

        if (tree.state.equals("unknown")) {
            page.addView(note("This directory has a rootfs but no launcher that the app knows. "
                    + "It can only be managed by hand."));
        } else if (tree.unfinished()) {
            page.addView(note("The installation was interrupted. It continues where it stopped."));
            page.addView(button("Resume", () -> work("Configuring Debian…", () -> {
                Root.run(this, "resume", tree.name);
                return null;
            })));
            page.addView(button("Delete", () -> confirmDelete(tree)));
        } else if (tree.old()) {
            if (tree.state.equals("old-on")) {
                page.addView(note("This tree was started by DCAU 0.1, which cannot stop it. "
                        + "Restart the phone to turn it off."));
            }
            drawAccess(tree);
            drawMaintenance(tree);
        } else if (tree.on() || tree.off()) {
            drawPower(tree);
            drawAccess(tree);
            drawMaintenance(tree);
        } else {
            page.addView(note("The tree is starting, stopping or being installed."));
        }
        page.addView(button("Refresh", this::refresh));
    }

    private void drawPower(Tree tree) {
        if (tree.on()) {
            page.addView(section("Sessions"));
            for (Tree.Session session : tree.sessions) {
                LinearLayout line = new LinearLayout(this);
                line.setGravity(Gravity.CENTER_VERTICAL);
                LinearLayout text = column();
                text.addView(code(session.command));
                text.addView(faint(session.processes.equals("1")
                        ? "1 process" : session.processes + " processes"));
                line.addView(text, new LinearLayout.LayoutParams(0, WRAP, 1));
                line.addView(button("Stop", () -> work("Stopping…", () -> {
                    Root.run(this, "stop", tree.name, session.id);
                    return null;
                })), new LinearLayout.LayoutParams(WRAP, WRAP));
                page.addView(line);
            }
            page.addView(button("Turn off", () -> confirm("Turn off " + tree.name + "?",
                    "Everything running in this tree is stopped.", "Turn off",
                    () -> work("Turning off…", () -> {
                        Root.run(this, "stop", tree.name);
                        return null;
                    }))));
        }

        page.addView(section("Run in the background"));
        EditText command = new EditText(this);
        command.setTypeface(Typeface.MONOSPACE);
        command.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        command.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        command.setHint("For example: service ssh start");
        command.setText(settings.getString("command:" + tree.name, ""));
        page.addView(command);
        if (tree.off()) {
            Switch android = new Switch(this);
            android.setText("Make Android available inside");
            android.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
            android.setPadding(dp(4), dp(8), dp(4), dp(8));
            android.setChecked(useAndroid(tree));
            android.setOnCheckedChangeListener((view, on) -> {
                settings.edit().putBoolean("android:" + tree.name, on)
                        .putString("command:" + tree.name, command.getText().toString()).apply();
                draw();
            });
            page.addView(android);
        }
        page.addView(button("Run", () -> {
            String line = command.getText().toString().trim();
            if (line.isEmpty()) {
                command.setError("Enter a command");
                return;
            }
            settings.edit().putString("command:" + tree.name, line).apply();
            // A tree that is on keeps the choice it was started with.
            String android = (tree.on() ? tree.android : useAndroid(tree)) ? "yes" : "no";
            work("Starting…", () -> {
                Root.run(this, "run", tree.name, android, line);
                return null;
            });
        }));
    }

    private boolean useAndroid(Tree tree) {
        return settings.getBoolean("android:" + tree.name, true);
    }

    private void drawAccess(Tree tree) {
        page.addView(section("Access"));
        page.addView(faint("Tap a command to copy it."));
        String launcher = tree.launcher();
        if (tree.off() && !useAndroid(tree) || tree.on() && !tree.android) launcher += " --no-android";
        if (!tree.user.isEmpty()) {
            String login = "su -c '" + launcher + " runuser -l " + tree.user + "'";
            access("Terminal on this phone", login);
            access("From a computer", "adb shell -t \"" + login + "\"");
        }
        access("As root", "su -c '" + launcher + "'");
        if (!tree.on()) return;
        Set<String> commands = new LinkedHashSet<>();
        String user = tree.user.isEmpty() ? "root" : tree.user;
        for (String socket : tree.ssh) {
            int split = socket.lastIndexOf(':');
            if (split < 0) continue;
            String host = socket.substring(0, split);
            String port = socket.substring(split + 1);
            if (host.equals("0.0.0.0") || host.equals("::") || host.equals("[::]") || host.equals("*")) {
                for (String address : listing.addresses) {
                    commands.add("ssh -p " + port + " " + user + "@" + address);
                }
            } else {
                commands.add("ssh -p " + port + " " + user + "@" + host);
            }
        }
        for (String command : commands) access("SSH", command);
    }

    private void access(String name, String command) {
        LinearLayout row = row(() -> {
            getSystemService(ClipboardManager.class)
                    .setPrimaryClip(ClipData.newPlainText(name, command));
            // Android 13 and newer confirm the copy themselves.
            if (Build.VERSION.SDK_INT < 33) Toast.makeText(this, "Copied", Toast.LENGTH_SHORT).show();
        });
        row.addView(faint(name));
        row.addView(code(command));
        page.addView(row);
    }

    private void drawMaintenance(Tree tree) {
        page.addView(section("Maintenance"));
        boolean current = tree.version.equals(ownVersion) && tree.revision.equals(ownRevision);
        if (tree.old() || !current) {
            page.addView(button("Install launcher " + ownVersion + " (" + ownRevision + ")",
                    () -> confirm("Replace the launcher of " + tree.name + "?",
                            "Debian and all files in the tree are kept, and so is the current launcher. "
                                    + "Programs that are running continue.",
                            "Replace", () -> upgrade(tree))));
        }
        if (tree.state.equals("old-on")) return;
        page.addView(button("Back up", () -> {
            if (tree.on()) {
                confirm("Turn off " + tree.name + " and back it up?",
                        "Everything running in this tree is stopped first.",
                        "Turn off and back up", () -> backup(tree));
            } else {
                backup(tree);
            }
        }));
        if (!tree.old()) {
            page.addView(button("Configure again", () -> work("Configuring…", () -> {
                Root.run(this, "configure", tree.name);
                return "Configured " + tree.name;
            })));
        }
        page.addView(button("Delete", () -> confirmDelete(tree)));
    }

    // Actions

    private void askName() {
        EditText name = new EditText(this);
        name.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        name.setSingleLine();
        String free = "debian";
        for (int i = 2; listing.find(free) != null; i++) free = "debian" + i;
        name.setText(free);
        name.setSelection(free.length());
        LinearLayout box = column();
        box.setPadding(dp(20), dp(8), dp(20), 0);
        box.addView(name);
        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle("Install a new tree")
                .setMessage("Name of the directory in " + Tree.PARENT)
                .setView(box)
                .setPositiveButton("Install", null)
                .setNeutralButton("From a backup", null)
                .setNegativeButton("Cancel", null)
                .create();
        dialog.show();
        // Set here so that a bad name keeps the dialog open.
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(view -> {
            if (!accept(name)) return;
            dialog.dismiss();
            install(newName, null);
        });
        dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener(view -> {
            if (!accept(name)) return;
            dialog.dismiss();
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("*/*");
            startActivityForResult(intent, REQUEST_ARCHIVE);
        });
    }

    private boolean accept(EditText field) {
        String name = field.getText().toString().trim();
        if (!name.matches("[A-Za-z0-9][A-Za-z0-9._-]*")) {
            field.setError("Use letters, digits, dots, dashes and underscores");
        } else if (listing != null && listing.find(name) != null) {
            field.setError("This name is taken");
        } else {
            newName = name;
            return true;
        }
        return false;
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        if (request != REQUEST_ARCHIVE || result != RESULT_OK || data == null) return;
        if (data.getData() != null && newName != null) install(newName, data.getData());
    }

    private void install(String name, Uri source) {
        work("Preparing…", () -> {
            InputStream in = source == null
                    ? getAssets().open("payload.bin") : getContentResolver().openInputStream(source);
            if (in == null) throw new IOException("The file cannot be opened");
            File archive = Root.save(this, in, "archive.tar.gz",
                    bytes -> progress("Preparing… " + megabytes(bytes)));
            try {
                progress("Installing " + name + "…");
                Root.run(this, "install", name, archive.getPath());
            } finally {
                archive.delete();
            }
            settings.edit().remove("command:" + name).remove("android:" + name).apply();
            return "Installed " + name;
        });
    }

    private void upgrade(Tree tree) {
        work("Replacing the launcher…", () -> {
            File launcher = Root.save(this, getAssets().open("launch"), "launch", null);
            try {
                MessageDigest digest = MessageDigest.getInstance("SHA-256");
                byte[] buffer = new byte[65536];
                try (InputStream in = getAssets().open("launch")) {
                    int n;
                    while ((n = in.read(buffer)) > 0) digest.update(buffer, 0, n);
                }
                StringBuilder hash = new StringBuilder();
                for (byte b : digest.digest()) hash.append(String.format("%02x", b & 0xff));
                Root.run(this, "upgrade", tree.path(), launcher.getPath(), hash.toString());
            } finally {
                launcher.delete();
            }
            return "Replaced the launcher of " + tree.name;
        });
    }

    private void backup(Tree tree) {
        String file = tree.name + "-"
                + new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(new Date()) + ".tar.gz";
        work("Backing up…", () -> {
            if (tree.on()) Root.run(this, "stop", tree.name);
            ContentValues values = new ContentValues();
            values.put(MediaStore.MediaColumns.DISPLAY_NAME, file);
            values.put(MediaStore.MediaColumns.MIME_TYPE, "application/gzip");
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
            values.put(MediaStore.MediaColumns.IS_PENDING, 1);
            Uri uri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
            if (uri == null) throw new IOException("Cannot create a file in Download");
            boolean complete = false;
            try {
                try (OutputStream out = getContentResolver().openOutputStream(uri)) {
                    Root.run(this, out, bytes -> progress("Backing up… " + megabytes(bytes)),
                            "backup", tree.name);
                }
                values.clear();
                values.put(MediaStore.MediaColumns.IS_PENDING, 0);
                getContentResolver().update(uri, values, null, null);
                complete = true;
            } finally {
                if (!complete) getContentResolver().delete(uri, null, null);
            }
            return "Saved Download/" + file;
        });
    }

    private void confirmDelete(Tree tree) {
        confirm("Delete " + tree.name + "?",
                (tree.on() ? "Everything running in this tree is stopped. " : "")
                        + "All its files, including the home directories, are erased. "
                        + "This cannot be undone.",
                "Delete", () -> work("Deleting…", () -> {
                    if (tree.on()) Root.run(this, "stop", tree.name);
                    Root.run(this, "delete", tree.name);
                    settings.edit().remove("command:" + tree.name)
                            .remove("android:" + tree.name).apply();
                    return "Deleted " + tree.name;
                }));
    }

    private void confirm(String title, String message, String action, Runnable run) {
        new AlertDialog.Builder(this).setTitle(title).setMessage(message)
                .setPositiveButton(action, (dialog, which) -> run.run())
                .setNegativeButton("Cancel", null).show();
    }

    // Views

    private int dp(int value) {
        return (int) TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, value, getResources().getDisplayMetrics());
    }

    private LinearLayout column() {
        LinearLayout view = new LinearLayout(this);
        view.setOrientation(LinearLayout.VERTICAL);
        return view;
    }

    private LinearLayout row(Runnable click) {
        LinearLayout view = column();
        view.setPadding(dp(4), dp(10), dp(4), dp(10));
        TypedArray style = obtainStyledAttributes(new int[] {android.R.attr.selectableItemBackground});
        view.setBackground(style.getDrawable(0));
        style.recycle();
        view.setOnClickListener(v -> click.run());
        return view;
    }

    private TextView label(String text, int size) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setTextSize(TypedValue.COMPLEX_UNIT_SP, size);
        TypedArray style = obtainStyledAttributes(new int[] {android.R.attr.textColorPrimary});
        view.setTextColor(style.getColorStateList(0));
        style.recycle();
        return view;
    }

    private TextView faint(String text) {
        TextView view = label(text, 14);
        view.setAlpha(0.7f);
        return view;
    }

    private TextView note(String text) {
        TextView view = label(text, 15);
        view.setPadding(0, dp(16), 0, dp(8));
        return view;
    }

    private TextView title(String text) {
        TextView view = label(text, 26);
        view.setTypeface(Typeface.DEFAULT_BOLD);
        return view;
    }

    private TextView section(String text) {
        TextView view = label(text, 18);
        view.setTypeface(Typeface.DEFAULT_BOLD);
        view.setPadding(0, dp(24), 0, dp(4));
        return view;
    }

    private TextView code(String text) {
        TextView view = label(text, 14);
        view.setTypeface(Typeface.MONOSPACE);
        return view;
    }

    private Button button(String text, Runnable click) {
        Button view = new Button(this);
        view.setText(text);
        view.setAllCaps(false);
        view.setOnClickListener(v -> click.run());
        return view;
    }
}
