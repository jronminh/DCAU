#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "dcau.h"

#include <err.h>
#include <errno.h>
#include <limits.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

void isolate(void)
{
    if (unshare(CLONE_NEWNS) < 0)
        err(1, "unshare mount namespace");
    if (mount(NULL, "/", NULL, MS_REC | MS_SLAVE, NULL) < 0)
        err(1, "set slave propagation on /");
}

void rebind(const char *target, unsigned long flags)
{
    if (mount(NULL, target, NULL, MS_REMOUNT | MS_BIND | flags, NULL) < 0)
        err(1, "remount bind %s", target);
}

/* Kernel mount tables escape spaces, tabs, newlines and backslashes. */
static void decode_path(char *path)
{
    char *out = path;
    while (*path) {
        if (*path == '\\' && strspn(path + 1, "01234567") >= 3) {
            *out++ = (char)((path[1] - '0') * 64 + (path[2] - '0') * 8 + path[3] - '0');
            path += 4;
        } else {
            *out++ = *path++;
        }
    }
    *out = '\0';
}

int mounted_as(const char *path, const char *type)
{
    FILE *fp = fopen("/proc/self/mounts", "re");
    if (!fp)
        err(1, "open /proc/self/mounts");

    char *line = NULL;
    size_t size = 0;
    int found = 0;
    while (getline(&line, &size, fp) >= 0) {
        char *fields = line;
        strsep(&fields, " "); /* source */
        char *at = strsep(&fields, " ");
        char *fs = strsep(&fields, " ");
        if (!at || !fs)
            errx(1, "invalid /proc/self/mounts record");
        decode_path(at);
        if (!strcmp(at, path) && !strcmp(fs, type)) {
            found = 1;
            break;
        }
    }
    if (!found && !feof(fp))
        err(1, "read /proc/self/mounts");
    free(line);
    fclose(fp);
    return found;
}

/* A bind remount replaces the per-mount flags. Keep the source restrictions. */
static unsigned long readonly_flags(char *options)
{
    unsigned long flags = MS_RDONLY;
    char *opt;
    while ((opt = strsep(&options, ","))) {
        if (!strcmp(opt, "nosuid")) flags |= MS_NOSUID;
        if (!strcmp(opt, "nodev")) flags |= MS_NODEV;
        if (!strcmp(opt, "noexec")) flags |= MS_NOEXEC;
        if (!strcmp(opt, "nosymfollow")) flags |= MS_NOSYMFOLLOW;
        if (!strcmp(opt, "noatime")) flags |= MS_NOATIME;
        if (!strcmp(opt, "nodiratime")) flags |= MS_NODIRATIME;
        if (!strcmp(opt, "relatime")) flags |= MS_RELATIME;
    }
    if (!(flags & (MS_NOATIME | MS_RELATIME)))
        flags |= MS_STRICTATIME;
    return flags;
}

/* A read-only parent leaves every child mount's flags unchanged. */
static void check_subtree(const char *target, int seal)
{
    FILE *fp = fopen("/proc/self/mountinfo", "re");
    if (!fp)
        err(1, "open /proc/self/mountinfo");

    char *line = NULL;
    size_t size = 0, len = strlen(target);
    int found = 0;
    while (getline(&line, &size, fp) >= 0) {
        char *fields = line;
        for (int i = 0; i < 4; ++i)
            strsep(&fields, " "); /* ID, parent, device, root */
        char *at = strsep(&fields, " ");
        char *options = strsep(&fields, " ");
        if (!at || !options)
            errx(1, "invalid /proc/self/mountinfo record");
        decode_path(at);
        if (strncmp(at, target, len))
            continue;
        if (!at[len])
            found = 1;
        else if (at[len] != '/')
            continue;
        if (!seal)
            errx(1, "target would hide mount %s", at);
        if (!strncmp(options, "rw", 2))
            rebind(at, readonly_flags(options));
    }
    if (!feof(fp))
        err(1, "read /proc/self/mountinfo");
    free(line);
    fclose(fp);
    if (seal && !found)
        errx(1, "missing bind mount at %s", target);
}

void require_unmounted(const char *target)
{
    check_subtree(target, 0);
}

void bind_path(const char *source, const char *target, unsigned long flags)
{
    if (mount(source, target, NULL, MS_BIND | (flags & MS_REC), NULL) < 0)
        err(1, "bind %s at %s", source, target);
    if (flags & MS_RDONLY)
        check_subtree(target, 1);
}

void directory(const char *path)
{
    struct stat st;
    if (stat(path, &st) < 0) {
        if (errno != ENOENT) err(1, "stat %s", path);
        if (mkdir(path, 0755) == 0) return;
        if (errno != EEXIST || stat(path, &st) < 0) err(1, "mkdir %s", path);
    }
    if (!S_ISDIR(st.st_mode)) errx(1, "%s is not a directory", path);
}

void copy_link(const char *source, const char *target)
{
    char value[PATH_MAX];
    ssize_t n = readlink(source, value, sizeof(value));
    if (n < 0) err(1, "readlink %s", source);
    if ((size_t)n == sizeof(value)) errx(1, "link too long at %s", source);
    value[n] = 0;
    if (symlink(value, target) < 0) err(1, "symlink %s", target);
}
