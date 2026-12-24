// Finish the Debian tree on first use. An interrupted installation resumes.
#include "dcau.h"

#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <ftw.h>
#include <stdio.h>
#include <string.h>
#include <sys/file.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

#define AREA "rootfs/provision"

__asm__(".section .rodata\n"
        "configure_script: .incbin \"configure.sh\"\n"
        ".byte 0\n"
        ".previous\n");
extern const char configure_script[];

_Noreturn void configure(const char *root, int first)
{
    enter(root, (char *[]) {"/bin/sh", "-c", (char *)configure_script, "dcau-configure",
                            first ? "--first-install" : NULL, NULL});
}

static int exists(const char *path)
{
    if (!access(path, F_OK))
        return 1;
    if (errno != ENOENT)
        err(1, "%s", path);
    return 0;
}

static int cleanup(const char *path, const struct stat *st, int type, struct FTW *ftw)
{
    (void)st;
    (void)type;
    if (ftw->level && strcmp(path, AREA "/complete") && remove(path))
        err(1, "remove %s", path);
    return 0;
}

/* Report the state without changing it. NULL means installed. */
const char *provision_state(void)
{
    if (!exists(AREA) || exists(AREA "/complete"))
        return NULL;
    int lock = open(AREA, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (lock < 0)
        return NULL;
    int busy = flock(lock, LOCK_SH | LOCK_NB) && errno == EWOULDBLOCK;
    close(lock);
    return busy ? "installing" : exists(AREA "/started") ? "incomplete" : "new";
}

/* Remove the marker last, so an interrupted cleanup never looks unfinished. */
static void finish(void)
{
    if (nftw(AREA, cleanup, 8, FTW_DEPTH | FTW_PHYS) ||
        unlink(AREA "/complete") || rmdir(AREA))
        err(1, "clean up provisioning");
}

/* Keep one UUID across attempts. */
static void write_uuid(void)
{
    if (exists(AREA "/uuid"))
        return;
    char uuid[40];
    FILE *in = fopen("/proc/sys/kernel/random/uuid", "re");
    if (!in || !fgets(uuid, sizeof uuid, in))
        err(1, "read installation UUID");
    fclose(in);
    FILE *out = fopen(AREA "/uuid.new", "we");
    if (!out || fputs(uuid, out) == EOF || fclose(out) ||
        rename(AREA "/uuid.new", AREA "/uuid"))
        err(1, "write installation UUID");
}

void provision(const char *rootfs, const char *root)
{
    // An empty area is a cleanup that stopped before its last step.
    if (!rmdir(AREA) || errno == ENOENT)
        return;
    // The installer inherits this descriptor and holds the lock until it exits.
    int lock = open(AREA, O_RDONLY | O_DIRECTORY);
    if (lock < 0) {
        if (errno == ENOENT)
            return;
        err(1, AREA);
    }
    if (flock(lock, LOCK_EX | (exists(AREA "/complete") ? 0 : LOCK_NB))) {
        if (errno == EWOULDBLOCK)
            errx(1, "installation is already running; see %s/provision/install.log", rootfs);
        err(1, "lock " AREA);
    }
    if (!exists(AREA)) // Another launcher finished the cleanup.
        return;
    if (exists(AREA "/complete")) {
        finish();
        close(lock);
        return;
    }

    int resume = mkdir(AREA "/started", 0755) != 0;
    if (resume && errno != EEXIST)
        err(1, "start installation");
    write_uuid();

    dprintf(STDOUT_FILENO, "%s; see %s/provision/install.log\n",
            resume ? "Resuming installation" : "Installing", rootfs);
    int log = open(AREA "/install.log", O_CREAT | O_APPEND | O_WRONLY, 0666);
    if (log < 0 || dup2(log, STDOUT_FILENO) < 0 || dup2(log, STDERR_FILENO) < 0)
        err(1, "installation log");
    if (log > STDERR_FILENO)
        close(log);

    bind_path(rootfs, root, 0);
    rebind(root, 0); // Enable dev and suid for package setup.
    if (mount("install-dev", "mnt/dev", "tmpfs", 0, "mode=0755"))
        err(1, "mount installation /dev");
    if (mount("proc", "mnt/proc", "proc", 0, NULL))
        err(1, "mount installation /proc");
    // The image build supplies its own step to finish the tree.
    if (exists(AREA "/install"))
        enter(root, (char *[]) {"/provision/install", NULL});
    configure(root, 1);
}
