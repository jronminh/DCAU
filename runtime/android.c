// Everything a session takes from Android. --no-android skips this file.
#include "dcau.h"

#include <dirent.h>
#include <err.h>
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

static FILE *open_file(const char *path, const char *mode)
{
    FILE *fp = fopen(path, mode);
    if (!fp)
        err(1, "%s", path);
    return fp;
}

static void finish_file(FILE *fp, const char *path)
{
    if (ferror(fp) || fclose(fp))
        err(1, "%s", path);
}

// This script runs in Debian. Android services need pipes for regular files.
static const char bridge[] =
    "#!/bin/bash\n"
    "mapfile -t vars </run/android/env\n"
    "run=(/usr/bin/env -i \"${vars[@]}\" \"/system/bin/${0##*/}\" \"$@\")\n"
    "relays=()\n"
    "if [ -f /dev/fd/0 ]; then exec < <(exec cat); fi\n"
    "if [ -f /dev/fd/1 ]; then exec > >(exec cat); relays+=($!); fi\n"
    "if [ -f /dev/fd/2 ]; then exec 2> >(exec cat >&2); relays+=($!); fi\n"
    "[ ${#relays[@]} != 0 ] || exec \"${run[@]}\"\n"
    "\"${run[@]}\"\n"
    "status=$?\n"
    "exec >&- 2>&-\n"
    "wait \"${relays[@]}\"\n"
    "exit $status\n";

static void write_environment(FILE *out)
{
    const char *init_env = "/proc/1/environ";
    FILE *in = open_file(init_env, "r");
    char *line = NULL;
    size_t size = 0;
    int path = 0, boot = 0, root = 0;
    while (getdelim(&line, &size, '\0', in) >= 0) {
        if (strncmp(line, "PATH=", 5) == 0) {
            fprintf(out, "%s\n", line);
            path = 1;
        }
    }
    finish_file(in, init_env);

    // Parse init exports as literal data. Preserve spaces inside the value.
    const char *sources[] = {"/init.environ.rc", "/data/system/environ/classpath", NULL};
    for (const char **p = sources; *p; ++p) {
        // ROMs can supply both required exports from a single source.
        in = fopen(*p, "r");
        if (!in) {
            warn("%s", *p);
            continue;
        }
        while (getline(&line, &size, in) >= 0) {
            char *rest;
            char *word = strtok_r(line, " \t\n", &rest);
            if (!word || strcmp(word, "export"))
                continue;
            char *key = strtok_r(NULL, " \t\n", &rest);
            if (!key)
                continue;
            char *value = rest ? rest + strspn(rest, " \t") : "";
            size_t n = strlen(value);
            while (n && strchr(" \t\n", value[n - 1]))
                value[--n] = '\0';
            fprintf(out, "%s=%s\n", key, value);
            if (*value == '/') {
                boot |= !strcmp(key, "BOOTCLASSPATH");
                root |= !strcmp(key, "ANDROID_ROOT");
            }
        }
        finish_file(in, *p);
    }
    free(line);
    if (!path || !boot || !root)
        errx(1, "missing PATH, BOOTCLASSPATH or ANDROID_ROOT in Android environment");
}

static void android_commands(void)
{
    if (mkdir("run/android", 0755))
        err(1, "run/android");
    FILE *fp = open_file("run/android/run", "w");
    fputs(bridge, fp);
    finish_file(fp, "run/android/run");
    fp = open_file("run/android/env", "w");
    write_environment(fp);
    finish_file(fp, "run/android/env");
    if (chmod("run/android/run", 0755) || chmod("run/android/env", 0644))
        err(1, "chmod Android command files");
}

static void storage_links(void)
{
    if (mkdir("storage", 0755) || mkdir("storage/emulated", 0755) ||
        mkdir("storage/self", 0755) ||
        symlink("/storage/emulated/0", "storage/self/primary") ||
        symlink("/storage/self/primary", "sdcard"))
        err(1, "prepare shared storage paths");
}

static void attach_storage(const char *root)
{
    DIR *dir = opendir("mnt/shared");
    if (!dir)
        err(1, "mnt/shared");
    errno = 0;
    struct dirent *entry;
    while ((entry = readdir(dir))) {
        if (strcmp(entry->d_name, ".") && strcmp(entry->d_name, ".."))
            errx(1, "/mnt/shared must be empty");
    }
    if (errno || closedir(dir))
        err(1, "mnt/shared");

    struct stat st;
    if (!mounted_as("/storage/emulated", "fuse") ||
        stat("/storage/emulated/0", &st) || !S_ISDIR(st.st_mode))
        return;

    // Exclude Android's separate data and obb mounts from this namespace view.
    if (mount(NULL, "/storage/emulated", NULL, MS_PRIVATE, NULL))
        err(1, "make /storage/emulated private");
    char target[PATH_MAX], primary[PATH_MAX];
    path_join(target, root, "storage/emulated");
    bind_path("/storage/emulated", target, 0);
    path_join(primary, target, "0");
    path_join(target, root, "mnt/shared");
    bind_path(primary, target, 0);
}

static void partition(const char *root, const char *source, int optional)
{
    char target[PATH_MAX];
    path_join(target, root, source + 1);
    if (optional) {
        struct stat st;
        if (lstat(source, &st) < 0) {
            if (errno == ENOENT) return;
            err(1, "lstat %s", source);
        }
        if (S_ISLNK(st.st_mode)) {
            copy_link(source, target);
            return;
        }
        if (!S_ISDIR(st.st_mode)) return;
    }
    directory(target);
    bind_path(source, target, MS_REC | MS_RDONLY);
}

static void partitions(const char *root)
{
    partition(root, "/system", 0);
    partition(root, "/vendor", 0);
    partition(root, "/apex", 0);
    partition(root, "/linkerconfig", 0);
    partition(root, "/product", 1);
    partition(root, "/system_ext", 1);
    partition(root, "/odm", 1);
}

/* Take the paths Android needs before Debian's own directories are bound. */
void android_claim(const char *root)
{
    partitions(root);
    storage_links();
}

void android_attach(const char *root)
{
    android_commands();
    if (access("/dev/binderfs/binder", F_OK) == 0) {
        char target[PATH_MAX];
        path_join(target, root, "dev/binderfs");
        bind_path("/dev/binderfs", target, 0);
    }
    attach_storage(root);
}
