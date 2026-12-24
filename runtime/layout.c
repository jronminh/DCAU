#include <dirent.h>
#include <err.h>
#include <errno.h>
#include <limits.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

#include "dcau.h"

static void directory(const char *path)
{
    struct stat st;
    if (stat(path, &st) < 0) {
        if (errno != ENOENT) err(1, "stat %s", path);
        if (mkdir(path, 0755) == 0) return;
        if (errno != EEXIST || stat(path, &st) < 0) err(1, "mkdir %s", path);
    }
    if (!S_ISDIR(st.st_mode)) errx(1, "%s is not a directory", path);
}

static void copy_link(const char *source, const char *target)
{
    char value[PATH_MAX];
    ssize_t n = readlink(source, value, sizeof(value));
    if (n < 0) err(1, "readlink %s", source);
    if ((size_t)n == sizeof(value)) errx(1, "link too long at %s", source);
    value[n] = 0;
    if (symlink(value, target) < 0) err(1, "symlink %s", target);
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

static void interfaces(const char *root, int android)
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
    if (android && access("/dev/binderfs/binder", F_OK) == 0) {
        path_join(target, root, "dev/binderfs");
        bind_path("/dev/binderfs", target, 0);
    }
    tmpfs("tree-block", "dev/block", MS_RDONLY | MS_NOSUID | MS_NODEV, "mode=0755");
    tmpfs("tree-shm", "dev/shm", MS_NOSUID | MS_NODEV, "mode=1777");

    static const char *const groups[] = {
        "/dev/cpuctl", "/dev/cpuset", "/dev/blkio", "/dev/memcg",
        "/dev/stune", "/dev/freezer", "/acct", NULL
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

/* Debian needs none of the parts guarded by android. */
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
    if (android) {
        partitions(root);
        android_commands();
        storage_links();
    }
    interfaces(root, android);
    debian(rootfs, root);
    if (android)
        attach_storage(root);
    additional_mounts(base, root);
    if (mount(NULL, root, NULL, MS_REMOUNT | MS_RDONLY, NULL) < 0)
        err(1, "remount %s read-only", root);
}
