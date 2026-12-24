// One cgroup v2 directory per tree and one below it per invocation. The tree is
// on while its group has processes. Later invocations join its mounts.
#include "dcau.h"

#include <dirent.h>
#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define HIERARCHY "/sys/fs/cgroup"
#define TREES HIERARCHY "/chroot"

typedef void visit_fn(pid_t pid, void *arg);

static int write_file(const char *path, const char *value)
{
    int fd = open(path, O_WRONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    ssize_t n = write(fd, value, strlen(value));
    int saved = errno;
    close(fd);
    errno = saved;
    return n < 0 ? -1 : 0;
}

static int move_self(const char *group)
{
    char path[PATH_MAX];
    path_join(path, group, "cgroup.procs");
    return write_file(path, "0");
}

static int populated(const char *group)
{
    char path[PATH_MAX], line[64];
    path_join(path, group, "cgroup.events");
    FILE *fp = fopen(path, "re");
    if (!fp) {
        if (errno == ENOENT || errno == ENODEV)
            return 0;
        err(1, "%s", path);
    }
    int value = 0;
    while (fgets(line, sizeof line, fp))
        sscanf(line, "populated %d", &value);
    fclose(fp);
    return value;
}

/* Debian programs can create groups below their session. */
static void each_child(const char *group, void (*fn)(const char *, void *), void *arg)
{
    DIR *dir = opendir(group);
    if (!dir)
        return;
    struct dirent *entry;
    while ((entry = readdir(dir))) {
        if (entry->d_type != DT_DIR || entry->d_name[0] == '.')
            continue;
        char path[PATH_MAX];
        path_join(path, group, entry->d_name);
        fn(path, arg);
    }
    closedir(dir);
}

struct visit { visit_fn *fn; void *arg; };

static void visit_group(const char *group, void *arg)
{
    struct visit *v = arg;
    char path[PATH_MAX];
    path_join(path, group, "cgroup.procs");
    FILE *fp = fopen(path, "re");
    if (fp) {
        int pid;
        while (fscanf(fp, "%d", &pid) == 1)
            if (pid > 1 && pid != getpid()) // Never pass 0 or 1 to kill.
                v->fn(pid, v->arg);
        fclose(fp);
    }
    each_child(group, visit_group, v);
}

/* The kernel refuses to remove a group that still has processes. */
static void prune(const char *group, void *arg)
{
    each_child(group, prune, arg);
    rmdir(group);
}

void session_join(const char *tree)
{
    // Magisk's su passes on -1000, which hides the session from the OOM killer.
    if (write_file("/proc/self/oom_score_adj", "0"))
        warn("oom_score_adj");

    if (!mounted_as(HIERARCHY, "cgroup2")) {
        warnx("no cgroup2 at " HIERARCHY "; this session cannot be shared or stopped");
        return;
    }
    if (access(TREES, F_OK) == 0)
        each_child(TREES, prune, NULL);

    // A recycled PID can meet an older session. Another launcher can prune
    // a new group before this process enters it.
    char parent[PATH_MAX];
    path_join(parent, TREES, tree);
    for (int i = 0; i < 100; ++i) {
        char group[PATH_MAX], id[32];
        if (i)
            snprintf(id, sizeof id, "%d.%d", getpid(), i);
        else
            snprintf(id, sizeof id, "%d", getpid());
        path_join(group, parent, id);
        if ((mkdir(TREES, 0755) && errno != EEXIST) ||
            (mkdir(parent, 0755) && errno != EEXIST && errno != ENOENT))
            err(1, "mkdir %s", parent);
        if (mkdir(group, 0755)) {
            if (errno == EEXIST || errno == ENOENT)
                continue;
            err(1, "mkdir %s", group);
        }
        if (!move_self(group))
            return;
        if (errno != ENOENT && errno != ENODEV)
            err(1, "enter %s", group);
    }
    errx(1, "cannot create a session in %s", parent);
}

struct search { const char *rootfs; int ns, root; };

/* Accept a process only in the mount namespace its tree was built in. A
   program can unshare its own copy or change its root. */
static void match(pid_t pid, void *arg)
{
    struct search *s = arg;
    if (s->ns >= 0)
        return;
    char path[PATH_MAX], built[64] = "", now[64] = "";
    struct stat ours, theirs;
    snprintf(path, sizeof path, "/proc/%d/ns/mnt", pid);
    int ns = open(path, O_RDONLY | O_CLOEXEC);
    ssize_t n = readlink(path, now, sizeof now - 1);
    snprintf(path, sizeof path, "/proc/%d/root", pid);
    int root = open(path, O_PATH | O_DIRECTORY | O_CLOEXEC);
    int mark = root < 0 ? -1 : openat(root, "run/tree", O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    ssize_t m = mark < 0 ? -1 : read(mark, built, sizeof built - 1);
    if (mark >= 0)
        close(mark);
    path_join(path, s->rootfs, "usr");
    if (ns >= 0 && n > 0 && n == m && !strcmp(now, built) &&
        !stat(path, &ours) && !fstatat(root, "usr", &theirs, 0) &&
        ours.st_dev == theirs.st_dev && ours.st_ino == theirs.st_ino) {
        s->ns = ns;
        s->root = root;
        return;
    }
    if (ns >= 0)
        close(ns);
    if (root >= 0)
        close(root);
}

/* Open the mount namespace and root of a running tree. */
int tree_find(const char *tree, const char *rootfs, int *root)
{
    char group[PATH_MAX];
    struct search s = {rootfs, -1, -1};
    path_join(group, TREES, tree);
    visit_group(group, &(struct visit) {match, &s});
    *root = s.root;
    return s.ns;
}

static void count(pid_t pid, void *arg)
{
    int *n = arg;
    if (!n[0]++)
        n[1] = pid;
}

static void print_session(const char *group, void *arg)
{
    (void)arg;
    int n[2] = {0, 0};
    visit_group(group, &(struct visit) {count, n});
    if (!n[0])
        return;
    char path[64], command[128] = "";
    snprintf(path, sizeof path, "/proc/%d/cmdline", n[1]);
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    ssize_t size = fd < 0 ? 0 : read(fd, command, sizeof command - 1);
    if (fd >= 0)
        close(fd);
    for (ssize_t i = 0; i + 1 < size; ++i)
        if ((unsigned char)command[i] < ' ')
            command[i] = ' ';
    printf("%s\t%d\t%s\n", strrchr(group, '/') + 1, n[0], command);
}

void session_list(const char *tree)
{
    char group[PATH_MAX];
    path_join(group, TREES, tree);
    puts("ID\tPROCS\tCOMMAND");
    each_child(group, print_session, NULL);
}

int tree_populated(const char *tree)
{
    char group[PATH_MAX];
    path_join(group, TREES, tree);
    return populated(group);
}

static void send_signal(pid_t pid, void *arg)
{
    if (kill(pid, *(int *)arg) && errno != ESRCH)
        warn("signal %d", pid);
}

static void signal_group(const char *group, int sig)
{
    visit_group(group, &(struct visit) {send_signal, &sig});
}

static int wait_empty(const char *group, int ms)
{
    for (; populated(group); ms -= 20) {
        if (ms <= 0)
            return 0;
        usleep(20000);
    }
    return 1;
}

int session_stop(const char *tree, const char *id)
{
    char group[PATH_MAX], parent[PATH_MAX];
    path_join(group, TREES, tree);
    if (id) {
        if (!*id || id[strspn(id, "0123456789.")] || *id == '.')
            errx(2, "invalid session ID %s", id);
        memcpy(parent, group, sizeof parent);
        path_join(group, parent, id);
    }
    if (access(group, F_OK)) {
        if (id || errno != ENOENT)
            err(1, "%s", group);
        return 0; // The tree is off.
    }

    // Survive stopping the session that ran this command.
    signal(SIGHUP, SIG_IGN);
    signal(SIGTERM, SIG_IGN);
    signal(SIGPIPE, SIG_IGN);
    if (move_self(HIERARCHY))
        err(1, "leave session");

    // Interactive shells ignore SIGTERM and exit on SIGHUP.
    signal_group(group, SIGTERM);
    signal_group(group, SIGHUP);
    signal_group(group, SIGCONT);
    int empty = wait_empty(group, 5000);
    // Repeat to catch children forked while the list was being read.
    for (int i = 0; !empty && i < 250; ++i) {
        signal_group(group, SIGKILL);
        empty = wait_empty(group, 20);
    }
    if (!empty) {
        warnx("processes remain in %s", group);
        return 1;
    }
    prune(group, NULL);
    return 0;
}
