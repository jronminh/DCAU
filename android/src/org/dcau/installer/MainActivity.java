package org.dcau.installer;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ContentValues;
import android.content.Intent;
import android.content.SharedPreferences;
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
import android.view.Menu;
import android.view.MenuItem;
import android.view.View;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import android.widget.Toast;
import android.widget.Toolbar;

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
import java.util.function.Consumer;

/** Lists the trees in /data/local/chroot and sends commands to one of them. */
public class MainActivity extends Activity {
    private static final int REQUEST_ARCHIVE = 1;
    private static final int MATCH = LinearLayout.LayoutParams.MATCH_PARENT;
    private static final int WRAP = LinearLayout.LayoutParams.WRAP_CONTENT;

    private interface Work {
        /** Returns a message for the user, or null. */
        String run() throws Exception;
    }

    private Toolbar toolbar;
    private FrameLayout content;
    private View progress;
    private TextView progressText;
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

    /** The page of a tree that takes commands. */
    private Console console;
    private final Consumer<Command> hears = this::changed;
    private View consolePage;
    private EditText input;
    private Button send;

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

        toolbar = new Toolbar(this);
        toolbar.setNavigationOnClickListener(v -> onBackPressed());
        content = new FrameLayout(this);
        LinearLayout bar = new LinearLayout(this);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(20), dp(8), dp(20), dp(8));
        bar.addView(new ProgressBar(this), new LinearLayout.LayoutParams(dp(24), dp(24)));
        progressText = Views.label(this, "", 14);
        progressText.setPadding(dp(12), 0, 0, 0);
        bar.addView(progressText);
        progress = bar;
        progress.setVisibility(View.GONE);

        LinearLayout root = Views.column(this);
        root.setFitsSystemWindows(true);
        root.addView(toolbar);
        root.addView(content, new LinearLayout.LayoutParams(MATCH, 0, 1));
        root.addView(progress);
        setContentView(root);
        Command.listener = hears;
    }

    @Override
    protected void onDestroy() {
        // Another instance may have taken over already.
        if (Command.listener == hears) Command.listener = null;
        super.onDestroy();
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

    private int dp(int value) {
        return Views.dp(this, value);
    }

    // Work

    private void refresh() {
        work("Reading the trees…", () -> null);
    }

    /** Runs work outside the UI thread, then reads all trees again. */
    private void work(String text, Work work) {
        work(text, work, null);
    }

    /** after runs on the UI thread when nothing failed. */
    private void work(String text, Work work, Runnable after) {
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
                result = list();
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
                if (isDestroyed()) return;
                draw();
                if (after != null && failed == null) after.run();
            });
        }).start();
    }

    private Tree.Listing list() throws IOException {
        return Tree.parse(Root.run(Root.script(this, "manage/list")));
    }

    private Tree.Info info(String name) throws IOException {
        return Tree.parseInfo(Root.run(Root.script(this, "manage/info", name)));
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

    private Tree current() {
        return listing == null || selected == null ? null : listing.find(selected);
    }

    private void draw() {
        Tree tree = current();
        toolbar.setTitle(tree == null ? "DCAU" : tree.name);
        toolbar.setSubtitle(tree == null ? null : tree.stateText());
        toolbar.setNavigationIcon(tree == null
                ? null : Views.drawable(this, android.R.attr.homeAsUpIndicator));
        Menu menu = toolbar.getMenu();
        menu.clear();
        if (tree == null) {
            listMenu(menu);
        } else {
            treeMenu(menu, tree);
        }

        boolean commands = tree != null && (tree.on() || tree.off());
        if (console != null && (!commands || !console.tree.equals(tree.name))) {
            console = null;
        }
        View page;
        if (commands) {
            if (console == null) consolePage = commandPage(tree);
            send.setEnabled(!busy);
            page = consolePage;
        } else {
            page = scroll(tree == null ? listPage() : otherPage(tree));
        }
        if (content.getChildAt(0) != page) {
            content.removeAllViews();
            content.addView(page);
        }
        if (commands && error != null) {
            String message = error;
            error = null;
            alert(message);
        }
    }

    private void item(Menu menu, String text, Runnable click) {
        menu.add(text).setEnabled(!busy).setOnMenuItemClickListener(i -> {
            click.run();
            return true;
        });
    }

    private void listMenu(Menu menu) {
        if (listing != null) item(menu, "Install a new tree", this::askName);
        item(menu, "Refresh", this::refresh);
        item(menu, "Info", () -> {
            String[] su = {""};
            work("Reading…", () -> {
                su[0] = Root.run("command -v su || :").trim();
                return null;
            }, () -> {
                LinearLayout rows = Views.column(this);
                detail(rows, "DCAU", ownVersion + " (" + ownRevision + ")");
                detail(rows, "su", su[0]);
                detail(rows, "Trees", Tree.PARENT);
                info("DCAU", rows);
            });
        });
    }

    private void treeMenu(Menu menu, Tree tree) {
        boolean ready = tree.on() || tree.off();
        boolean busyTree = tree.state.equals("busy");
        if (ready || busyTree) {
            MenuItem power = menu.add(tree.off() ? "Launch" : "Terminate");
            power.setShowAsAction(MenuItem.SHOW_AS_ACTION_ALWAYS);
            power.setEnabled(!busy).setOnMenuItemClickListener(i -> {
                if (tree.off()) {
                    launch(tree);
                } else {
                    terminate(tree.name);
                }
                return true;
            });
        }
        item(menu, "Info", () -> treeInfo(tree));
        if ((tree.old() || ready) && tree.olderThan(ownVersion)) {
            item(menu, "Upgrade", () -> confirm("Upgrade " + tree.name + "?",
                    "This brings it from DCAU " + tree.version + " to " + ownVersion + ". Debian, your "
                            + "files and settings are kept, and so is the current launcher. "
                            + "Programs that are running continue.",
                    "Upgrade", () -> upgrade(tree)));
        }
        if (tree.on()) {
            item(menu, "Back up", () -> confirm("Terminate " + tree.name + " and back it up?",
                    "Everything running in this tree is stopped first.",
                    "Terminate and back up", () -> backup(tree)));
        } else if (tree.off() || tree.state.equals("old")) {
            item(menu, "Back up", () -> backup(tree));
        }
        if (ready || tree.unfinished() || tree.state.equals("old")) {
            item(menu, "Delete", () -> confirmDelete(tree));
        }
    }

    private void launch(Tree tree) {
        String[] start = useAndroid(tree) ? new String[] {"--start"} : new String[] {"--no-android", "--start"};
        work("Launching…", () -> {
            Root.run(Tree.launch(tree.name, start));
            return null;
        });
    }

    /** Asks only when something would be lost. */
    private void terminate(String name) {
        Runnable stop = () -> work("Terminating…", () -> {
            stop(name);
            return null;
        });
        Tree.Info[] info = new Tree.Info[1];
        work("Reading the tree…", () -> {
            info[0] = info(name);
            return null;
        }, () -> {
            Tree now = current();
            if (now == null || now.off()) return;
            int workloads = info[0].workloads();
            if (now.on() && workloads == 0) {
                stop.run();
            } else {
                confirm("Terminate " + name + "?",
                        workloads > 1 ? workloads + " commands or daemons are stopped."
                                : "What runs in this tree is stopped.", "Terminate", stop);
            }
        });
    }

    private static void stop(String name) throws IOException {
        Root.run(Tree.launch(name, "--stop"));
    }

    private ScrollView scroll(View view) {
        ScrollView scroll = new ScrollView(this);
        scroll.addView(view);
        return scroll;
    }

    private View listPage() {
        LinearLayout page = Views.column(this);
        if (error != null) {
            TextView view = text(error);
            view.setTextColor(0xFFE05555);
            view.setTextIsSelectable(true);
            page.addView(view);
        }
        if (listing == null) return page;
        for (Tree tree : listing.trees) {
            LinearLayout row = Views.row(this, () -> {
                if (!busy) show(tree.name);
            });
            row.addView(Views.label(this, tree.name, 18));
            row.addView(Views.faint(this, tree.stateText()));
            page.addView(row);
        }
        if (listing.trees.isEmpty()) {
            page.addView(text("There are no trees yet. Install one from the menu."));
        }
        return page;
    }

    /** A tree that cannot take commands. */
    private View otherPage(Tree tree) {
        LinearLayout page = Views.column(this);
        if (error != null) {
            TextView view = text(error);
            view.setTextColor(0xFFE05555);
            view.setTextIsSelectable(true);
            page.addView(view);
        }
        if (tree.unfinished()) {
            page.addView(text("The installation was interrupted. Delete this tree and install it again."));
        } else if (tree.old()) {
            page.addView(text("Upgrade this tree from the menu to launch it and send commands."
                    + (tree.state.equals("old-on") ? " The launcher that started it cannot stop it. "
                    + "Restart the phone to turn it off." : "")));
        } else if (tree.state.equals("unknown")) {
            page.addView(text("This directory has a rootfs but no launcher that the app knows. "
                    + "It can only be managed by hand."));
        } else {
            page.addView(text("The tree is starting, stopping or being installed."));
        }
        return page;
    }

    private TextView text(String text) {
        TextView view = Views.label(this, text, 15);
        view.setPadding(dp(20), dp(12), dp(20), dp(12));
        return view;
    }

    private View commandPage(Tree tree) {
        input = new EditText(this);
        input.setTypeface(Typeface.MONOSPACE);
        input.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        input.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        input.setImeOptions(EditorInfo.IME_ACTION_SEND | EditorInfo.IME_FLAG_NO_FULLSCREEN);
        input.setHint("Command");
        input.setOnEditorActionListener((view, action, event) -> {
            if (event == null || event.getAction() == android.view.KeyEvent.ACTION_DOWN) send(tree.name);
            return true;
        });
        send = new Button(this, null, android.R.attr.borderlessButtonStyle);
        send.setText("Send");
        send.setAllCaps(false);
        send.setOnClickListener(v -> send(tree.name));
        console = new Console(this, tree.name, command -> {
            input.setText(command);
            input.setSelection(command.length());
        }, this::stop);
        LinearLayout line = new LinearLayout(this);
        line.setPadding(dp(12), 0, dp(4), dp(4));
        line.addView(input, new LinearLayout.LayoutParams(0, WRAP, 1));
        line.addView(send, new LinearLayout.LayoutParams(WRAP, WRAP));
        LinearLayout page = Views.column(this);
        page.addView(console.view, new LinearLayout.LayoutParams(MATCH, 0, 1));
        page.addView(line);
        return page;
    }

    private void send(String name) {
        Tree tree = current();
        String text = input.getText().toString().trim();
        if (tree == null || text.isEmpty() || !send.isEnabled()) return;
        input.setText("");
        if (text.equals("clear")) {
            Command.forget(name, 0);
            console.fill();
            return;
        }
        // A tree that is on keeps the choice it was started with.
        console.update(Command.send(name, tree.on() || useAndroid(tree), text));
    }

    /** Hears about every command that this app has sent. */
    private void changed(Command command) {
        if (console != null && console.tree.equals(command.tree)) console.update(command);
        // A command turns the tree on, and the last one to end turns it off.
        Tree tree = listing == null ? null : listing.find(command.tree);
        if (!command.running) {
            refreshQuietly();
        } else if (tree != null && !busy && tree.off() && !command.session.isEmpty()) {
            tree.state = "on";
            draw();
        }
    }

    /** Reads the trees again without blocking the page. */
    private void refreshQuietly() {
        new Thread(() -> {
            try {
                Tree.Listing trees = list();
                runOnUiThread(() -> {
                    if (busy || isDestroyed()) return;
                    listing = trees;
                    draw();
                });
            } catch (IOException ignored) {
                // The next refresh reports it.
            }
        }).start();
    }

    private void stop(Command command) {
        if (busy) return;
        confirm("Stop this command?", command.text, "Stop", () -> {
            if (!command.running) return;
            command.stopped = true;
            work("Stopping…", () -> {
                Root.run(Tree.launch(command.tree, "--stop", command.session));
                return null;
            });
        });
    }

    private void alert(String message) {
        if (!isFinishing()) {
            new AlertDialog.Builder(this).setMessage(message).setPositiveButton("OK", null).show();
        }
    }

    // Info

    private boolean useAndroid(Tree tree) {
        return settings.getBoolean("android:" + tree.name, true);
    }

    private void treeInfo(Tree tree) {
        Tree.Info[] info = new Tree.Info[1];
        work("Reading the tree…", () -> {
            info[0] = info(tree.name);
            return null;
        }, () -> {
            Tree now = current();
            if (now != null) showTree(now, info[0]);
        });
    }

    private void showTree(Tree tree, Tree.Info info) {
        String launcher = info.get("LAUNCHER");
        String user = info.get("USER");
        boolean android = tree.on() ? info.get("ANDROID").equals("yes") : useAndroid(tree);
        LinearLayout rows = Views.column(this);
        detail(rows, "su", info.get("SU"));
        if (!launcher.isEmpty()) detail(rows, "Launcher", launcher);
        detail(rows, "Rootfs", tree.path() + "/rootfs");
        if (!launcher.isEmpty() && !tree.unfinished()) {
            // Only the launchers of trees that are on or off know the option.
            String option = (tree.on() || tree.off()) && !android ? " --no-android" : "";
            detail(rows, "Shell", "su -c '" + launcher + option
                    + (user.isEmpty() ? "" : " runuser -l " + user) + "'");
        }
        for (String command : ssh(info)) detail(rows, "SSH", command);
        String versions = "Debian " + info.get("DEBIAN");
        if (!tree.version.isEmpty()) {
            versions += ", DCAU " + tree.version + " (" + info.get("REVISION") + ")";
        }
        detail(rows, "Version", versions);
        if (tree.on() || tree.off()) {
            Switch choice = new Switch(this);
            choice.setText(tree.on() ? "Android inside (terminate the tree to change)" : "Android inside");
            choice.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
            choice.setPadding(dp(20), dp(12), dp(20), dp(12));
            // A tree that is on keeps the choice it was started with.
            choice.setChecked(android);
            choice.setEnabled(tree.off());
            choice.setOnCheckedChangeListener((view, on) ->
                    settings.edit().putBoolean("android:" + tree.name, on).apply());
            rows.addView(choice);
        }
        info(tree.name, rows);
    }

    private Set<String> ssh(Tree.Info info) {
        Set<String> commands = new LinkedHashSet<>();
        String user = info.get("USER").isEmpty() ? "root" : info.get("USER");
        for (String socket : info.all("SSH")) {
            int split = socket.lastIndexOf(':');
            if (split < 0) continue;
            String host = socket.substring(0, split);
            String start = "ssh -p " + socket.substring(split + 1) + " " + user + "@";
            if (host.equals("0.0.0.0") || host.equals("::") || host.equals("[::]") || host.equals("*")) {
                for (String address : info.all("ADDRESS")) commands.add(start + address);
            } else {
                commands.add(start + host);
            }
        }
        return commands;
    }

    private void detail(LinearLayout rows, String name, String value) {
        LinearLayout row = Views.row(this, () -> {
            getSystemService(ClipboardManager.class)
                    .setPrimaryClip(ClipData.newPlainText(name, value));
            // Android 13 and newer confirm the copy themselves.
            if (Build.VERSION.SDK_INT < 33) Toast.makeText(this, "Copied", Toast.LENGTH_SHORT).show();
        });
        row.addView(Views.faint(this, name));
        row.addView(Views.code(this, value));
        rows.addView(row);
    }

    private void info(String title, LinearLayout rows) {
        TextView hint = Views.faint(this, "Tap a line to copy it.");
        hint.setPadding(dp(20), dp(8), dp(20), 0);
        rows.addView(hint);
        new AlertDialog.Builder(this).setTitle(title).setView(scroll(rows))
                .setPositiveButton("Close", null).show();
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
        LinearLayout box = Views.column(this);
        box.setPadding(Views.dp(this, 20), Views.dp(this, 8), Views.dp(this, 20), 0);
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
                Root.run(Root.script(this, "setup/install", name, archive.getPath()));
            } finally {
                archive.delete();
            }
            settings.edit().remove("android:" + name).apply();
            return "Installed " + name;
        });
    }

    private void upgrade(Tree tree) {
        work("Upgrading…", () -> {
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
                Root.run(Root.script(this, "setup/upgrade", tree.name, launcher.getPath(), hash.toString()));
            } finally {
                launcher.delete();
            }
            return "Upgraded " + tree.name + " to DCAU " + ownVersion;
        });
    }

    private void backup(Tree tree) {
        String file = tree.name + "-"
                + new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(new Date()) + ".tar.gz";
        work("Backing up…", () -> {
            if (tree.on()) stop(tree.name);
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
                    Root.run(Root.script(this, "manage/backup", tree.name), out,
                            bytes -> progress("Backing up… " + megabytes(bytes)));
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
                    if (tree.on()) stop(tree.name);
                    Root.run(Root.script(this, "manage/delete", tree.name));
                    settings.edit().remove("android:" + tree.name).apply();
                    return "Deleted " + tree.name;
                }, () -> Command.forget(tree.name, 0)));
    }

    private void confirm(String title, String message, String action, Runnable run) {
        new AlertDialog.Builder(this).setTitle(title).setMessage(message)
                .setPositiveButton(action, (dialog, which) -> run.run())
                .setNegativeButton("Cancel", null).show();
    }
}
