#include "dcau.h"

#include <err.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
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

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "--help")) {
        puts("Usage: launch [--no-android] [COMMAND [ARG...]] (default: /bin/sh as root)\n"
             "       --no-android      Leave out Android's partitions, commands and storage.\n"
             "       launch --list       List running sessions.\n"
             "       launch --stop ID    Stop one session.\n"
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
    if (argc > 1 && !strcmp(argv[1], "--list")) {
        session_list();
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "--stop")) {
        if (argc != 3)
            errx(2, "usage: launch --stop ID (see launch --list)");
        return session_stop(argv[2]);
    }

    int maintain = argc > 1 && !strcmp(argv[1], "--configure");
    if (maintain && argc != 2)
        errx(2, "usage: launch --configure");
    int android = !maintain;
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

    session_join();
    isolate();
    if (mkdir(root, 0755) && errno != EEXIST)
        err(1, "mkdir %s", root);
    provision(rootfs, root);

    assemble(base, rootfs, root, android);
    if (maintain)
        configure(root, 0);
    char *shell[] = {"/bin/sh", NULL};
    enter(root, argc > 1 ? argv + 1 : shell);
}
