#define _GNU_SOURCE
#include "dcau.h"

#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <stdio.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

void path_join(char out[PATH_MAX], const char *dir, const char *name)
{
    int n = snprintf(out, PATH_MAX, "%s/%s", dir, name);
    if (n < 0 || n >= PATH_MAX)
        errx(1, "path too long: %s/%s", dir, name);
}

static int has_type(const char *path, mode_t type)
{
    struct stat st;
    if (stat(path, &st) == 0)
        return (st.st_mode & S_IFMT) == type;
    if (errno != ENOENT)
        err(1, "stat %s", path);
    return 0;
}

/* Lines of KEY=value for the app and scripts. */
static int status(const char *tree, const char *rootfs)
{
    const char *state = provision_state();
    int inside = -1;
    if (!state && tree_find(tree, rootfs, &inside) >= 0)
        printf("STATE=on\nANDROID=%s\n",
               faccessat(inside, "run/android", F_OK, 0) ? "no" : "yes");
    else
        printf("STATE=%s\n", state ? state : tree_populated(tree) ? "busy" : "off");
    return 0;
}

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "--help")) {
        puts("Usage: launch [--no-android] [COMMAND [ARG...]] (default: /bin/sh as root)\n"
             "       --no-android      Leave out Android's partitions, commands and storage.\n"
             "       launch --status     Print whether the tree is installed and running.\n"
             "       launch --list       List the tree's sessions.\n"
             "       launch --stop [ID]  Stop the tree, or one session.\n"
             "       launch --configure  Check and repair DCAU's settings in Debian.\n"
             "       launch --version    Print the launcher's version.\n"
             "First use installs the payload and exits without running COMMAND.");
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "--version")) {
        // The same fields as payload.info, for install/upgrade.sh.
        puts("DCAU_VERSION=" VERSION "\nREVISION=" REVISION);
        return 0;
    }
    int maintain = argc > 1 && !strcmp(argv[1], "--configure");
    if (maintain && argc != 2)
        errx(2, "usage: launch --configure");
    int android = 1;
    if (argc > 1 && !strcmp(argv[1], "--no-android")) {
        android = 0;
        ++argv;
        --argc;
    }

    char base[PATH_MAX], rootfs[PATH_MAX], root[PATH_MAX];
    ssize_t n = readlink("/proc/self/exe", base, sizeof base);
    if (n < 0)
        err(1, "resolve executable");
    if (n == sizeof base)
        errx(1, "executable path too long");
    base[n] = '\0';
    char *end = strrchr(base, '/');
    if (!end)
        errx(1, "invalid executable path");
    *end = '\0';
    if (chdir(base))
        err(1, "cd %s", base);
    path_join(rootfs, base, "rootfs");
    path_join(root, base, "mnt");
    if (!has_type(rootfs, S_IFDIR))
        errx(1, "missing directory %s", rootfs);
    const char *tree = strrchr(base, '/') + 1; // The directory names the tree.
    if (!*tree)
        errx(1, "invalid installation directory");

    if (argc > 1 && !strcmp(argv[1], "--status"))
        return status(tree, rootfs);
    if (argc > 1 && !strcmp(argv[1], "--list")) {
        session_list(tree);
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "--stop")) {
        if (argc > 3)
            errx(2, "usage: launch --stop [ID]");
        return session_stop(tree, argv[2]);
    }

    session_join(tree);
    // One launcher builds the tree while others wait. exec releases the lock.
    int lock = open(".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (lock < 0 || flock(lock, LOCK_EX))
        err(1, "lock %s", base);
    char *shell[] = {"/bin/sh", NULL};
    char **command = argc > 1 ? argv + 1 : shell;
    int inside, ns = provision_state() ? -1 : tree_find(tree, rootfs, &inside);
    if (ns >= 0) {
        if (!android && !faccessat(inside, "run/android", F_OK, 0))
            errx(1, "%s is running with Android; stop it first", tree);
        if (setns(ns, CLONE_NEWNS) || fchdir(inside))
            err(1, "join %s", tree);
        if (maintain)
            configure(".", 0);
        enter(".", command);
    }
    isolate();
    if (mkdir(root, 0755) && errno != EEXIST)
        err(1, "mkdir %s", root);
    provision(rootfs, root);

    assemble(base, rootfs, root, android);
    if (maintain)
        configure(root, 0);
    enter(root, command);
}
