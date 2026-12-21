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
#include <sys/system_properties.h>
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

static void read_zone(void *cookie, const char *name, const char *zone, uint32_t serial)
{
    (void)name;
    (void)serial;
    const char *rootfs = cookie;
    if (!*zone || *zone == '/' || strstr(zone, ".."))
        return;

    char target[PATH_MAX], path[PATH_MAX];
    struct stat st;
    path_join(target, "/usr/share/zoneinfo", zone);
    path_join(path, rootfs, target + 1);
    if (stat(path, &st) || !S_ISREG(st.st_mode))
        return;

    path_join(path, rootfs, "etc/localtime");
    if (unlink(path) && errno != ENOENT)
        err(1, "%s", path);
    if (symlink(target, path))
        err(1, "%s", path);
    path_join(path, rootfs, "etc/timezone");
    FILE *fp = open_file(path, "w");
    fprintf(fp, "%s\n", zone);
    finish_file(fp, path);
}

void sync_timezone(const char *rootfs)
{
    const prop_info *pi = __system_property_find("persist.sys.timezone");
    if (pi)
        __system_property_read_callback(pi, read_zone, (void *)rootfs);
}

// This script runs in Debian. Android services need pipes for regular files.
static const char bridge[] =
    "#!/bin/bash\n"
    "mapfile -t vars </.dcau/android.env\n"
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

void android_commands(void)
{
    if (mkdir(".dcau", 0755))
        err(1, ".dcau");
    FILE *fp = open_file(".dcau/android", "w");
    fputs(bridge, fp);
    finish_file(fp, ".dcau/android");
    fp = open_file(".dcau/android.env", "w");
    write_environment(fp);
    finish_file(fp, ".dcau/android.env");
    if (chmod(".dcau/android", 0755) || chmod(".dcau/android.env", 0644))
        err(1, "chmod Android command files");
}

void storage_links(void)
{
    if (mkdir("storage", 0755) || mkdir("storage/emulated", 0755) ||
        mkdir("storage/self", 0755) ||
        symlink("/storage/emulated/0", "storage/self/primary") ||
        symlink("/storage/self/primary", "sdcard"))
        err(1, "prepare shared storage paths");
}

void attach_storage(const char *root)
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
