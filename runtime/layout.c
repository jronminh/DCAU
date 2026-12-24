#include <dirent.h>
#include <err.h>
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

#include "dcau.h"

static void kernel(const char *root, const char *source, const char *type,
                   unsigned long flags, const char *alias)
{
    if (!mounted_as(source, type)) return;
    char target[PATH_MAX];
    path_join(target, root, alias ? alias : source + 1);
    directory(target);
    bind_path(source, target, flags);
}

static void tmpfs(const char *name, const char *target, unsigned long flags,
                  const char *options)
{
    if (mount(name, target, "tmpfs", flags, options) < 0)
        err(1, "mount tmpfs on %s", target);
}

static void interfaces(const char *root)
{
    char target[PATH_MAX];
    directory("sys");
    path_join(target, root, "sys");
    bind_path("/sys", target, 0);

    directory("proc");
    if (mount("proc", "proc", "proc", 0, NULL) < 0) err(1, "mount proc");
    path_join(target, root, "proc/sys");
    bind_path(target, target, MS_RDONLY);
    directory("tmp");
    tmpfs("tree-tmp", "tmp", 0, "mode=1777");
    directory("run");
    tmpfs("tree-run", "run", 0, "mode=0755");

    // Use a plain bind to leave out FunctionFS and other device submounts.
    directory("dev");
    directory("/dev/shm");
    path_join(target, root, "dev");
    bind_path("/dev", target, MS_RDONLY);
    path_join(target, root, "dev/pts");
    bind_path("/dev/pts", target, 0);
    tmpfs("tree-block", "dev/block", MS_RDONLY | MS_NOSUID | MS_NODEV, "mode=0755");
    tmpfs("tree-shm", "dev/shm", MS_NOSUID | MS_NODEV, "mode=1777");

    static const char *const groups[] = {
        "/dev/cpuctl", "/dev/cpuset", "/dev/blkio", "/dev/memcg",
        "/dev/stune", "/dev/freezer", NULL
    };
    for (int i = 0; groups[i]; ++i)
        kernel(root, groups[i], "cgroup", 0, NULL);
    kernel(root, "/sys/fs/selinux", "selinuxfs", 0, NULL);
    kernel(root, "/sys/fs/cgroup", "cgroup2", 0, NULL);
    kernel(root, "/sys/kernel/tracing", "tracefs", MS_RDONLY, NULL);
    kernel(root, "/sys/fs/bpf", "bpf", MS_RDONLY, NULL);
    kernel(root, "/sys/fs/pstore", "pstore", MS_RDONLY, NULL);
    kernel(root, "/sys/fs/fuse/connections", "fusectl", MS_RDONLY, NULL);
    kernel(root, "/config", "configfs", MS_RDONLY, "sys/kernel/config");
}

static void debian(const char *rootfs, const char *root)
{
    DIR *dir = opendir(rootfs);
    if (!dir) err(1, "opendir %s", rootfs);
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(dir);
        if (!entry) {
            if (errno) err(1, "readdir %s", rootfs);
            break;
        }
        const char *name = entry->d_name;
        if (!strcmp(name, ".") || !strcmp(name, "..")) continue;

        // Keep all paths already claimed by the synthetic tree.
        char source[PATH_MAX], target[PATH_MAX];
        struct stat st;
        path_join(target, root, name);
        if (lstat(target, &st) == 0) continue;
        if (errno != ENOENT) err(1, "lstat %s", target);
        path_join(source, rootfs, name);
        if (lstat(source, &st) < 0) err(1, "lstat %s", source);
        if (S_ISLNK(st.st_mode)) {
            copy_link(source, target);
        } else if (S_ISDIR(st.st_mode)) {
            directory(target);
            bind_path(source, target, 0);
            rebind(target, MS_NODEV);
        }
    }
    closedir(dir);
}

/* Kernel interfaces and Debian. android.c adds everything from Android. */
void assemble(const char *base, const char *rootfs, const char *root, int android)
{
    sync_timezone(rootfs);
    char path[PATH_MAX];
    path_join(path, rootfs, "mnt");
    directory(path);
    path_join(path, rootfs, "mnt/shared");
    directory(path);

    tmpfs("tree-root", root, 0, "size=128k,mode=0755");
    if (chdir(root) < 0) err(1, "chdir %s", root);
    if (android)
        android_claim(root);
    interfaces(root);
    if (android)
        kernel(root, "/acct", "cgroup", 0, NULL); // Adds a directory to the root.
    debian(rootfs, root);
    // Later launchers join only processes that are still in this namespace.
    char ns[64];
    ssize_t n = readlink("/proc/self/ns/mnt", ns, sizeof ns);
    FILE *mark = n < 0 ? NULL : fopen("run/tree", "we");
    if (!mark || fwrite(ns, 1, (size_t)n, mark) != (size_t)n || fclose(mark))
        err(1, "mark tree");
    if (android)
        android_attach(root);
    additional_mounts(base, root);
    if (mount(NULL, root, NULL, MS_REMOUNT | MS_RDONLY, NULL) < 0)
        err(1, "remount %s read-only", root);
}
