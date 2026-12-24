#include "dcau.h"

#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <ftw.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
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

static int cleanup(const char *path, const struct stat *st, int type, struct FTW *ftw)
{
    (void)st;
    (void)type;
    (void)ftw;
    if (remove(path) < 0)
        err(1, "remove %s", path);
    return 0;
}

static _Noreturn void provision(const char *rootfs, const char *root)
{
    if (access("rootfs/provision/install", X_OK))
        err(1, "rootfs/provision/install");
    if (mkdir("rootfs/provision/started", 0755))
        err(1, "cannot start installation; inspect rootfs/provision/install.log and extract a fresh payload");

    dprintf(STDOUT_FILENO, "Installing; see %s/provision/install.log\n", rootfs);
    int log = open("rootfs/provision/install.log", O_CREAT | O_TRUNC | O_WRONLY, 0666);
    if (log < 0 || dup2(log, STDOUT_FILENO) < 0 || dup2(log, STDERR_FILENO) < 0)
        err(1, "installation log");
    if (log > STDERR_FILENO)
        close(log);

    FILE *in = fopen("/proc/sys/kernel/random/uuid", "r");
    char uuid[40];
    if (!in || !fgets(uuid, sizeof uuid, in))
        err(1, "read installation UUID");
    fclose(in);
    FILE *out = fopen("rootfs/provision/uuid", "w");
    if (!out || fputs(uuid, out) == EOF || fclose(out))
        err(1, "write installation UUID");

    bind_path(rootfs, root, 0);
    rebind(root, 0); // Enable dev and suid for debootstrap.
    if (mount("install-dev", "mnt/dev", "tmpfs", 0, "mode=0755"))
        err(1, "mount installation /dev");
    enter(root, (char *[]) {"/provision/install", NULL});
}

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "--help")) {
        puts("Usage: dcau [COMMAND [ARG...]] (default: /bin/sh as root)\n"
             "       dcau --list     List running sessions.\n"
             "       dcau --stop ID  Stop one session.\n"
             "First use installs the payload and exits without running COMMAND.");
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "--list")) {
        session_list();
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "--stop")) {
        if (argc != 3)
            errx(2, "usage: dcau --stop ID (see dcau --list)");
        return session_stop(argv[2]);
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

    if (has_type("rootfs/provision/complete", S_IFREG) &&
        nftw("rootfs/provision", cleanup, 8, FTW_DEPTH | FTW_PHYS))
        err(1, "clean up provisioning");

    session_join();
    isolate();
    if (mkdir(root, 0755) && errno != EEXIST)
        err(1, "mkdir %s", root);
    if (has_type("rootfs/provision", S_IFDIR))
        provision(rootfs, root);

    assemble(base, rootfs, root);
    char *shell[] = {"/bin/sh", NULL};
    enter(root, argc > 1 ? argv + 1 : shell);
}
