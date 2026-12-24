// "launch --start" builds the tree without running anything in it. The kernel
// keeps mounts only while a process uses them, so the launcher leaves a child
// that does nothing. It is a session like any other and ends with --stop.
#include "dcau.h"

#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/file.h>
#include <sys/wait.h>
#include <unistd.h>

// The child holds a lock on this file, which is new with every tree.
#define MARK "run/tree"

/* Whether --start keeps the tree with this root on. */
int started(int root)
{
    int mark = openat(root, MARK, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (mark < 0)
        return 0;
    int held = flock(mark, LOCK_SH | LOCK_NB) && errno == EWOULDBLOCK;
    close(mark);
    return held;
}

/* Finish a new installation in a child and return when it is usable. */
void start_provision(const char *rootfs, const char *root)
{
    int status;
    pid_t pid = fork();
    if (pid < 0)
        err(1, "fork");
    if (!pid) {
        isolate();
        provision(rootfs, root);
        _exit(0);
    }
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR)
            err(1, "wait for installation");
    if (status || provision_state())
        errx(1, "installation failed; see %s/provision/install.log", rootfs);
}

_Noreturn void start(const char *root)
{
    if (chroot(root) || chdir("/"))
        err(1, "enter %s", root);
    int mark = open(MARK, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (mark < 0)
        err(1, "/" MARK);
    if (flock(mark, LOCK_EX | LOCK_NB)) {
        if (errno == EWOULDBLOCK)
            exit(0); // Started before.
        err(1, "lock /" MARK);
    }
    int null = open("/dev/null", O_RDWR | O_CLOEXEC);
    if (null < 0)
        err(1, "/dev/null");
    pid_t pid = fork();
    if (pid < 0)
        err(1, "fork");
    if (pid)
        exit(0); // The child shares the lock already.

    setsid();
    signal(SIGTERM, SIG_DFL);
    signal(SIGHUP, SIG_DFL);
    for (int fd = 0; fd <= STDERR_FILENO; ++fd)
        dup2(null, fd);
    // Close the installation lock and whatever the caller left open.
    for (int fd = STDERR_FILENO + 1, end = (int)sysconf(_SC_OPEN_MAX); fd < end; ++fd)
        if (fd != mark)
            close(fd);
    for (;;)
        pause();
}
