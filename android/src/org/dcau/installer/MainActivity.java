package org.dcau.installer;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ContentValues;
import android.content.Context;
import android.content.DialogInterface;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.os.Environment;
import android.os.PowerManager;
import android.provider.MediaStore;
import android.provider.OpenableColumns;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;

public class MainActivity extends Activity {
    private static final String DEST = "/data/local/chroot/debian";
    private static final String PARENT = "/data/local/chroot";
    private static final String BASE_URL =
            "https://github.com/jronminh/DCAU/releases/latest/download/";
    private static final String ARCHIVE_NAME = "dcau.tar.gz";
    private static final String CHECKSUM_NAME = "dcau.tar.gz.sha256";
    private static final int REQUEST_LOCAL_FILE = 1001;
    private static final String ROOT_DENIED =
            "Root access denied.\n\n"
            + "Magisk 31.1 and newer do not show a root prompt. Open Magisk, go to "
            + "Superuser > Grant Superuser, enable DCAU, then reopen this app.\n\n"
            + "(Older Magisk versions: allow the root request when prompted.)";

    private static final String STATUS_SCRIPT =
            "export PATH=/system/bin:/system/xbin:/system_ext/bin:$PATH\n" +
            "D=/data/local/chroot/debian\n" +
            "if [ ! -e \"$D\" ]; then echo STATE=absent; exit 0; fi\n" +
            "if [ -f \"$D/rootfs/provision/started\" ] && [ ! -f \"$D/rootfs/provision/complete\" ]; then\n" +
            "  echo STATE=incomplete\n" +
            // DCAU 0.1 named the launcher dcau.
            "elif { [ -x \"$D/launch\" ] || [ -x \"$D/dcau\" ]; } && [ -d \"$D/rootfs\" ]; then\n" +
            "  echo STATE=installed\n" +
            "else\n" +
            "  echo STATE=incomplete\n" +
            "fi\n" +
            "if [ -f \"$D/payload.info\" ]; then echo INFO_BEGIN; cat \"$D/payload.info\"; echo INFO_END; fi\n";

    private static final String DELETE_SCRIPT =
            "set -e\n" +
            "export PATH=/system/bin:/system/xbin:/system_ext/bin:$PATH\n" +
            "[ \"$(id -u)\" = 0 ] || { echo 'not root' >&2; exit 1; }\n" +
            "rm -rf /data/local/chroot/debian\n" +
            "echo DCAU_DELETE_OK\n";

    private enum State { UNKNOWN, ABSENT, INSTALLED, INCOMPLETE }

    private static final class ShellResult {
        final int code;
        final String output;

        ShellResult(int code, String output) {
            this.code = code;
            this.output = output;
        }
    }

    private static final class StatusResult {
        boolean ok;
        State state;
        String error;
        final Map<String, String> info = new LinkedHashMap<String, String>();
    }

    private interface Progress {
        void update(long done, long total);
    }

    private TextView statusView;
    private TextView detailView;
    private ProgressBar progressBar;
    private Button installButton;
    private Button localButton;
    private Button backupButton;
    private Button deleteButton;
    private PowerManager.WakeLock wakeLock;
    private State state = State.UNKNOWN;
    private volatile boolean busy;
    private volatile boolean checking;
    private volatile String lastBackupName;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(buildContent());
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (!busy) refresh();
    }

    @Override
    protected void onDestroy() {
        if (wakeLock != null && wakeLock.isHeld()) wakeLock.release();
        super.onDestroy();
    }

    private View buildContent() {
        int pad = dp(20);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(pad, pad, pad, pad);
        root.setBackgroundColor(0xFFFFFFFF);

        TextView title = new TextView(this);
        title.setText("DCAU");
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 26);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        title.setTextColor(0xFF111111);
        root.addView(title);

        statusView = new TextView(this);
        statusView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18);
        statusView.setTextColor(0xFF111111);
        statusView.setPadding(0, dp(12), 0, dp(8));
        root.addView(statusView);

        progressBar = new ProgressBar(this);
        progressBar.setIndeterminate(true);
        progressBar.setVisibility(View.GONE);
        LinearLayout.LayoutParams progressParams =
                new LinearLayout.LayoutParams(dp(28), dp(28));
        progressParams.gravity = Gravity.CENTER_HORIZONTAL;
        progressParams.bottomMargin = dp(8);
        root.addView(progressBar, progressParams);

        detailView = new TextView(this);
        detailView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        detailView.setTextColor(0xFF333333);
        detailView.setTextIsSelectable(true);
        detailView.setLineSpacing(0, 1.15f);

        ScrollView scroll = new ScrollView(this);
        scroll.addView(detailView);
        LinearLayout.LayoutParams scrollParams =
                new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f);
        root.addView(scroll, scrollParams);

        LinearLayout topRow = new LinearLayout(this);
        topRow.setOrientation(LinearLayout.HORIZONTAL);
        topRow.setPadding(0, dp(12), 0, 0);
        installButton = new Button(this);
        installButton.setText("Install");
        installButton.setEnabled(false);
        installButton.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                startInstall();
            }
        });
        topRow.addView(installButton, weighted());
        localButton = new Button(this);
        localButton.setText("Local file");
        localButton.setEnabled(false);
        localButton.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                pickLocalFile();
            }
        });
        LinearLayout.LayoutParams localParams = weighted();
        localParams.leftMargin = dp(12);
        topRow.addView(localButton, localParams);
        root.addView(topRow);

        LinearLayout bottomRow = new LinearLayout(this);
        bottomRow.setOrientation(LinearLayout.HORIZONTAL);
        bottomRow.setPadding(0, dp(4), 0, 0);
        backupButton = new Button(this);
        backupButton.setText("Backup");
        backupButton.setEnabled(false);
        backupButton.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                startBackup();
            }
        });
        bottomRow.addView(backupButton, weighted());
        deleteButton = new Button(this);
        deleteButton.setText("Delete");
        deleteButton.setEnabled(false);
        deleteButton.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                confirmDelete();
            }
        });
        LinearLayout.LayoutParams deleteParams = weighted();
        deleteParams.leftMargin = dp(12);
        bottomRow.addView(deleteButton, deleteParams);
        root.addView(bottomRow);
        return root;
    }

    private LinearLayout.LayoutParams weighted() {
        return new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
    }

    private int dp(int value) {
        return (int) TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, value, getResources().getDisplayMetrics());
    }

    private void setButtons(boolean install, boolean local, boolean backup, boolean delete) {
        installButton.setEnabled(install);
        localButton.setEnabled(local);
        backupButton.setEnabled(backup);
        deleteButton.setEnabled(delete);
    }

    private void refresh() {
        if (busy || checking) return;
        checking = true;
        statusView.setText("Checking...");
        detailView.setText("");
        setButtons(false, false, false, false);
        progressBar.setVisibility(View.GONE);
        new Thread(new Runnable() {
            public void run() {
                final StatusResult result = readStatus();
                runOnUiThread(new Runnable() {
                    public void run() {
                        checking = false;
                        if (!busy) applyStatus(result, null);
                    }
                });
            }
        }).start();
    }

    private StatusResult readStatus() {
        return parseStatus(runRoot(STATUS_SCRIPT));
    }

    private StatusResult parseStatus(ShellResult result) {
        StatusResult status = new StatusResult();
        if (result.code != 0) {
            status.ok = false;
            status.error = result.output.length() > 0
                    ? result.output
                    : "su exited with code " + result.code;
            return status;
        }
        String stateName = null;
        boolean inInfo = false;
        for (String line : result.output.split("\n", -1)) {
            if (line.endsWith("\r")) line = line.substring(0, line.length() - 1);
            if (line.equals("INFO_BEGIN")) {
                inInfo = true;
            } else if (line.equals("INFO_END")) {
                inInfo = false;
            } else if (inInfo) {
                int eq = line.indexOf('=');
                if (eq > 0) {
                    status.info.put(line.substring(0, eq).trim(), line.substring(eq + 1).trim());
                }
            } else if (line.startsWith("STATE=")) {
                stateName = line.substring("STATE=".length()).trim();
            }
        }
        if ("absent".equals(stateName)) {
            status.state = State.ABSENT;
        } else if ("installed".equals(stateName)) {
            status.state = State.INSTALLED;
        } else if ("incomplete".equals(stateName)) {
            status.state = State.INCOMPLETE;
        } else {
            status.ok = false;
            status.error = "unexpected status output: " + result.output;
            return status;
        }
        status.ok = true;
        return status;
    }

    private static String rootMessage(String error) {
        if (error != null && error.contains("Permission denied")) return ROOT_DENIED;
        return error;
    }

    private void applyStatus(StatusResult result, String error) {
        if (!result.ok) {
            state = State.UNKNOWN;
            statusView.setText("Error");
            detailView.setText(rootMessage(result.error));
            setButtons(true, true, false, false);
            return;
        }
        state = result.state;
        if (state == State.ABSENT) {
            statusView.setText("Not installed");
            detailView.setText("No installation at " + DEST
                    + ".\nPress Install to download the latest payload, or Local file to install an archive from this phone.");
            setButtons(true, true, false, false);
        } else if (state == State.INSTALLED) {
            statusView.setText("Installed");
            detailView.setText(formatInfo(result.info));
            setButtons(false, false, true, true);
        } else {
            statusView.setText("Incomplete installation");
            detailView.setText("The installation at " + DEST
                    + " is incomplete or failed.\nDelete it and install again.");
            setButtons(false, false, false, true);
        }
        if (error != null) {
            statusView.setText("Error");
            detailView.setText(rootMessage(error));
        }
    }

    private String formatInfo(Map<String, String> info) {
        StringBuilder sb = new StringBuilder();
        String debian = info.get("DEBIAN_VERSION");
        String codename = info.get("DEBIAN_CODENAME");
        String arch = info.get("ARCH");
        if (debian != null) {
            sb.append("Debian ").append(debian);
            if (codename != null) sb.append(" (").append(codename).append(")");
            if (arch != null) sb.append(" ").append(arch);
            sb.append("\n");
        }
        String version = info.get("DCAU_VERSION");
        String revision = info.get("REVISION");
        if (version != null) {
            sb.append("DCAU ").append(version);
            if (revision != null) sb.append(" (").append(revision).append(")");
            sb.append("\n");
        }
        String built = info.get("BUILD_DATE");
        if (built != null) sb.append("Built ").append(built).append("\n");
        sb.append("Path ").append(DEST);
        if (lastBackupName != null) {
            sb.append("\nLast backup: Download/").append(lastBackupName);
        }
        return sb.toString();
    }

    private void setWorking(boolean working) {
        busy = working;
        progressBar.setVisibility(working ? View.VISIBLE : View.GONE);
        if (working) {
            setButtons(false, false, false, false);
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            if (wakeLock == null) {
                PowerManager pm = (PowerManager) getSystemService(Context.POWER_SERVICE);
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "dcau:installer");
                wakeLock.setReferenceCounted(false);
            }
            if (!wakeLock.isHeld()) wakeLock.acquire(60 * 60 * 1000L);
        } else {
            if (wakeLock != null && wakeLock.isHeld()) wakeLock.release();
            getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        }
    }

    private void postProgress(final String status, final String detail) {
        runOnUiThread(new Runnable() {
            public void run() {
                if (busy) {
                    statusView.setText(status);
                    detailView.setText(detail);
                }
            }
        });
    }

    private void startInstall() {
        if (busy) return;
        lastBackupName = null;
        setWorking(true);
        statusView.setText("Downloading...");
        detailView.setText("");
        new Thread(new Runnable() {
            public void run() {
                installFlow();
            }
        }).start();
    }

    private void installFlow() {
        File archive = new File(getCacheDir(), ARCHIVE_NAME);
        String error = null;
        try {
            postProgress("Downloading checksum...", "");
            String expected = parseSha256(downloadText(BASE_URL + CHECKSUM_NAME));

            postProgress("Downloading payload...", "Starting download...");
            downloadFile(BASE_URL + ARCHIVE_NAME, archive, new Progress() {
                public void update(long done, long total) {
                    postProgress("Downloading payload...", formatProgress(done, total));
                }
            });

            postProgress("Verifying...", "Checking SHA-256");
            String actual = sha256(archive);
            if (!actual.equalsIgnoreCase(expected)) {
                throw new IOException("SHA-256 mismatch: expected " + expected + ", got " + actual);
            }

            postProgress("Installing...",
                    "Extracting the payload and provisioning Debian. This takes about a minute.");
            ShellResult result = runRoot(installScript(archive));
            if (result.code != 0) {
                throw new IOException("Install failed (exit " + result.code + ")"
                        + outputDetail(result.output));
            }
        } catch (Exception e) {
            error = describe(e);
        }
        archive.delete();
        StatusResult status = readStatus();
        finishWork(status, error);
    }

    private void pickLocalFile() {
        if (busy) return;
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        try {
            startActivityForResult(intent, REQUEST_LOCAL_FILE);
        } catch (Exception e) {
            showErrorToast("Cannot open file picker: " + describe(e));
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_LOCAL_FILE || resultCode != RESULT_OK || data == null) {
            return;
        }
        final Uri uri = data.getData();
        if (uri == null) return;
        if (busy) return;
        lastBackupName = null;
        setWorking(true);
        statusView.setText("Copying local file...");
        detailView.setText("");
        new Thread(new Runnable() {
            public void run() {
                localInstallFlow(uri);
            }
        }).start();
    }

    private void localInstallFlow(Uri uri) {
        File archive = new File(getCacheDir(), "local-archive.tar.gz");
        String error = null;
        try {
            String displayName = "local file";
            long knownSize = -1;
            Cursor cursor = getContentResolver().query(uri, null, null, null, null);
            if (cursor != null) {
                try {
                    if (cursor.moveToFirst()) {
                        int nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                        if (nameIndex >= 0) displayName = cursor.getString(nameIndex);
                        int sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE);
                        if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
                            knownSize = cursor.getLong(sizeIndex);
                        }
                    }
                } finally {
                    cursor.close();
                }
            }
            if (knownSize > 0 && knownSize > getCacheDir().getUsableSpace() - 32L * 1024 * 1024) {
                throw new IOException("Not enough free space to copy " + displayName);
            }
            postProgress("Copying local file...", displayName);
            InputStream in = getContentResolver().openInputStream(uri);
            if (in == null) throw new IOException("cannot open selected file");
            FileOutputStream out = new FileOutputStream(archive);
            long done = 0;
            long last = 0;
            try {
                byte[] buffer = new byte[65536];
                int n;
                while ((n = in.read(buffer)) > 0) {
                    out.write(buffer, 0, n);
                    done += n;
                    long now = System.currentTimeMillis();
                    if (now - last >= 200) {
                        last = now;
                        postProgress("Copying local file...", formatProgress(done, knownSize));
                    }
                }
            } finally {
                try {
                    out.close();
                } catch (IOException ignored) {
                }
                try {
                    in.close();
                } catch (IOException ignored) {
                }
            }
            if (done == 0) throw new IOException("selected file is empty");

            postProgress("Installing...",
                    "Extracting " + displayName + " and setting it up.");
            ShellResult result = runRoot(installScript(archive));
            if (result.code != 0) {
                throw new IOException("Install failed (exit " + result.code + ")"
                        + outputDetail(result.output));
            }
        } catch (Exception e) {
            error = describe(e);
        }
        archive.delete();
        StatusResult status = readStatus();
        finishWork(status, error);
    }

    private void confirmDelete() {
        if (busy) return;
        new AlertDialog.Builder(this)
                .setTitle("Delete installation?")
                .setMessage("This removes " + DEST + " and all Debian files in it.")
                .setPositiveButton("Delete", new DialogInterface.OnClickListener() {
                    public void onClick(DialogInterface dialog, int which) {
                        startDelete();
                    }
                })
                .setNegativeButton("Cancel", null)
                .show();
    }

    private void startDelete() {
        if (busy) return;
        lastBackupName = null;
        setWorking(true);
        statusView.setText("Deleting...");
        detailView.setText("");
        new Thread(new Runnable() {
            public void run() {
                deleteFlow();
            }
        }).start();
    }

    private void deleteFlow() {
        String error = null;
        try {
            ShellResult result = runRoot(DELETE_SCRIPT);
            if (result.code != 0) {
                throw new IOException("Delete failed (exit " + result.code + ")"
                        + outputDetail(result.output));
            }
        } catch (Exception e) {
            error = describe(e);
        }
        new File(getCacheDir(), ARCHIVE_NAME).delete();
        new File(getCacheDir(), "local-archive.tar.gz").delete();
        StatusResult status = readStatus();
        finishWork(status, error);
    }

    private void startBackup() {
        if (busy) return;
        setWorking(true);
        statusView.setText("Backing up...");
        detailView.setText("Starting backup to Download...");
        new Thread(new Runnable() {
            public void run() {
                backupFlow();
            }
        }).start();
    }

    private void backupFlow() {
        String error = null;
        String savedName = null;
        Uri outputUri = null;
        Process process = null;
        final String fileName = "dcau-backup-"
                + new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(new Date())
                + ".tar.gz";
        try {
            ContentValues values = new ContentValues();
            values.put(MediaStore.MediaColumns.DISPLAY_NAME, fileName);
            values.put(MediaStore.MediaColumns.MIME_TYPE, "application/gzip");
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
            values.put(MediaStore.MediaColumns.IS_PENDING, 1);
            outputUri = getContentResolver().insert(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
            if (outputUri == null) throw new IOException("cannot create file in Download");

            final Process proc = startSu(
                    "set -e\n" +
                    "export PATH=/system/bin:/system/xbin:/system_ext/bin:$PATH\n" +
                    "[ \"$(id -u)\" = 0 ] || { echo 'not root' >&2; exit 1; }\n" +
                    "cd " + DEST + "\n" +
                    "exec tar --numeric-owner -czf - .\n");
            process = proc;
            final ByteArrayOutputStream errors = new ByteArrayOutputStream();
            Thread errorReader = new Thread(new Runnable() {
                public void run() {
                    try {
                        InputStream stderr = proc.getErrorStream();
                        byte[] buffer = new byte[4096];
                        int n;
                        while ((n = stderr.read(buffer)) > 0) {
                            errors.write(buffer, 0, n);
                        }
                    } catch (IOException ignored) {
                    }
                }
            });
            errorReader.start();

            OutputStream out = getContentResolver().openOutputStream(outputUri);
            if (out == null) throw new IOException("cannot open file in Download");
            long done = 0;
            long last = 0;
            try {
                InputStream in = proc.getInputStream();
                byte[] buffer = new byte[65536];
                int n;
                while ((n = in.read(buffer)) > 0) {
                    out.write(buffer, 0, n);
                    done += n;
                    long now = System.currentTimeMillis();
                    if (now - last >= 200) {
                        last = now;
                        final long bytes = done;
                        postProgress("Backing up...", String.format(Locale.US,
                                "%.1f MB written to Download", bytes / (1024.0 * 1024.0)));
                    }
                }
            } finally {
                try {
                    out.close();
                } catch (IOException ignored) {
                }
            }
            int code = process.waitFor();
            errorReader.join(1000);
            String errText = new String(errors.toByteArray(), StandardCharsets.UTF_8).trim();
            if (code != 0) {
                throw new IOException("Backup failed (exit " + code + ")" + outputDetail(errText));
            }
            ContentValues doneValues = new ContentValues();
            doneValues.put(MediaStore.MediaColumns.IS_PENDING, 0);
            getContentResolver().update(outputUri, doneValues, null, null);
            savedName = fileName;
            outputUri = null;
        } catch (Exception e) {
            error = describe(e);
            if (process != null) process.destroy();
            if (outputUri != null) {
                try {
                    getContentResolver().delete(outputUri, null, null);
                } catch (Exception ignored) {
                }
            }
        }
        if (savedName != null) lastBackupName = savedName;
        StatusResult status = readStatus();
        finishWork(status, error);
        if (savedName != null) {
            final String name = savedName;
            runOnUiThread(new Runnable() {
                public void run() {
                    Toast.makeText(MainActivity.this,
                            "Backup saved to Download/" + name, Toast.LENGTH_LONG).show();
                }
            });
        }
    }

    private void finishWork(final StatusResult status, final String error) {
        runOnUiThread(new Runnable() {
            public void run() {
                setWorking(false);
                applyStatus(status, error);
            }
        });
    }

    private void showErrorToast(final String message) {
        runOnUiThread(new Runnable() {
            public void run() {
                Toast.makeText(MainActivity.this, message, Toast.LENGTH_LONG).show();
            }
        });
    }

    private static String installScript(File archive) {
        return "set -e\n" +
                "export PATH=/system/bin:/system/xbin:/system_ext/bin:$PATH\n" +
                "[ \"$(id -u)\" = 0 ] || { echo 'not root' >&2; exit 1; }\n" +
                "D=" + DEST + "\n" +
                "P=" + PARENT + "\n" +
                "[ ! -e \"$D\" ] || { echo \"$D already exists\" >&2; exit 1; }\n" +
                "mkdir -p -m 0700 \"$P\"\n" +
                "[ \"$(stat -c %u:%a \"$P\")\" = \"0:700\" ] || { echo \"$P must be owned by root with mode 0700\" >&2; exit 1; }\n" +
                "mkdir \"$D\"\n" +
                "cp " + shellQuote(archive.getAbsolutePath()) + " \"$D/payload.tar.gz\"\n" +
                "cd \"$D\"\n" +
                "tar --numeric-owner -xpzf payload.tar.gz\n" +
                "rm -f payload.tar.gz\n" +
                "./launch true\n" +
                "./launch true\n" +
                "echo DCAU_INSTALL_OK\n";
    }

    private static String shellQuote(String value) {
        return "'" + value.replace("'", "'\\''") + "'";
    }

    private Process startSu(String script) throws IOException {
        String[] candidates = {
                "su", "/system_ext/bin/su", "/system/bin/su",
                "/system/xbin/su", "/debug_ramdisk/su"
        };
        IOException last = null;
        for (String su : candidates) {
            try {
                ProcessBuilder builder = new ProcessBuilder(su, "-c", script);
                Process process = builder.start();
                try {
                    process.getOutputStream().close();
                } catch (IOException ignored) {
                }
                return process;
            } catch (IOException e) {
                last = e;
            }
        }
        throw new IOException("cannot run su: " + (last != null ? last.getMessage() : "not found"));
    }

    private ShellResult runRoot(String script) {
        String[] candidates = {
                "su", "/system_ext/bin/su", "/system/bin/su",
                "/system/xbin/su", "/debug_ramdisk/su"
        };
        IOException last = null;
        for (String su : candidates) {
            Process process;
            try {
                ProcessBuilder builder = new ProcessBuilder(su, "-c", script);
                builder.redirectErrorStream(true);
                process = builder.start();
            } catch (IOException e) {
                last = e;
                continue;
            }
            try {
                process.getOutputStream().close();
            } catch (IOException ignored) {
            }
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            try {
                InputStream in = process.getInputStream();
                byte[] buffer = new byte[4096];
                int n;
                while ((n = in.read(buffer)) > 0) {
                    out.write(buffer, 0, n);
                }
                int code = process.waitFor();
                return new ShellResult(code,
                        new String(out.toByteArray(), StandardCharsets.UTF_8).trim());
            } catch (IOException e) {
                return new ShellResult(-1, "read failed: " + e.getMessage());
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return new ShellResult(-1, "interrupted");
            }
        }
        return new ShellResult(-1,
                "cannot run su: " + (last != null ? last.getMessage() : "not found"));
    }

    private static String downloadText(String url) throws IOException {
        HttpURLConnection connection = open(url);
        try {
            int code = connection.getResponseCode();
            if (code != HttpURLConnection.HTTP_OK) {
                throw new IOException("HTTP " + code + " for " + url);
            }
            InputStream in = connection.getInputStream();
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[4096];
            int n;
            int total = 0;
            while ((n = in.read(buffer)) > 0) {
                total += n;
                if (total > 1024 * 1024) throw new IOException("response too large");
                out.write(buffer, 0, n);
            }
            return new String(out.toByteArray(), StandardCharsets.UTF_8);
        } finally {
            connection.disconnect();
        }
    }

    private static void downloadFile(String url, File dest, Progress progress) throws IOException {
        HttpURLConnection connection = open(url);
        InputStream in = null;
        FileOutputStream out = null;
        try {
            int code = connection.getResponseCode();
            if (code != HttpURLConnection.HTTP_OK) {
                throw new IOException("HTTP " + code + " for " + url);
            }
            long total = connection.getContentLengthLong();
            in = connection.getInputStream();
            out = new FileOutputStream(dest);
            byte[] buffer = new byte[65536];
            long done = 0;
            long last = 0;
            int n;
            while ((n = in.read(buffer)) > 0) {
                out.write(buffer, 0, n);
                done += n;
                long now = System.currentTimeMillis();
                if (now - last >= 200) {
                    last = now;
                    progress.update(done, total);
                }
            }
            progress.update(done, total);
        } finally {
            if (out != null) {
                try {
                    out.close();
                } catch (IOException ignored) {
                }
            }
            if (in != null) {
                try {
                    in.close();
                } catch (IOException ignored) {
                }
            }
            connection.disconnect();
        }
    }

    private static HttpURLConnection open(String url) throws IOException {
        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
        connection.setConnectTimeout(20000);
        connection.setReadTimeout(60000);
        connection.setInstanceFollowRedirects(true);
        connection.setRequestProperty("User-Agent", "DCAU-Installer");
        return connection;
    }

    private static String formatProgress(long done, long total) {
        double mb = done / (1024.0 * 1024.0);
        if (total > 0) {
            int percent = (int) (done * 100 / total);
            return String.format(Locale.US, "%.1f / %.1f MB (%d%%)",
                    mb, total / (1024.0 * 1024.0), percent);
        }
        return String.format(Locale.US, "%.1f MB", mb);
    }

    private static String parseSha256(String text) throws IOException {
        String trimmed = text.trim();
        int space = trimmed.indexOf(' ');
        String token = space > 0 ? trimmed.substring(0, space) : trimmed;
        if (!token.matches("[0-9a-fA-F]{64}")) {
            throw new IOException("invalid checksum file");
        }
        return token.toLowerCase(Locale.US);
    }

    private static String sha256(File file) throws IOException {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            FileInputStream in = new FileInputStream(file);
            try {
                byte[] buffer = new byte[65536];
                int n;
                while ((n = in.read(buffer)) > 0) digest.update(buffer, 0, n);
            } finally {
                in.close();
            }
            byte[] hash = digest.digest();
            StringBuilder hex = new StringBuilder(hash.length * 2);
            for (byte b : hash) {
                hex.append(String.format(Locale.US, "%02x", b & 0xff));
            }
            return hex.toString();
        } catch (java.security.NoSuchAlgorithmException e) {
            throw new IOException("SHA-256 unavailable");
        }
    }

    private static String describe(Exception e) {
        String message = e.getMessage();
        if (message == null || message.length() == 0) message = e.toString();
        return "Error: " + message;
    }

    private static String outputDetail(String output) {
        if (output == null || output.length() == 0) return "";
        if (output.length() > 800) output = output.substring(output.length() - 800);
        return ": " + output;
    }
}
