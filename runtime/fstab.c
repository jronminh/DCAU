#include "dcau.h"

#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

static unsigned long options(char *list)
{
    int mode = 0, access = 0;
    unsigned long flags = 0;
    while (list) {
        char *opt = strsep(&list, ",");
        if (!mode && (!strcmp(opt, "bind") || !strcmp(opt, "rbind"))) {
            mode = 1;
            if (*opt == 'r') flags |= MS_REC;
        } else if (!access && (!strcmp(opt, "ro") || !strcmp(opt, "rw"))) {
            access = 1;
            if (!strcmp(opt, "ro")) flags |= MS_RDONLY;
        } else {
            errx(1, "invalid or conflicting option '%s'", opt);
        }
    }
    if (!mode || !access)
        errx(1, "expected bind or rbind and ro or rw");
    return flags;
}

// Start at the synthetic root. An absolute symlink would still resolve
// against Android before chroot, so never follow links on the target side.
static void prepare_target(char *path, int directory)
{
    int fd = open(".", O_DIRECTORY | O_CLOEXEC);
    if (fd < 0) err(1, "open root");
    while (path) {
        char *part = strsep(&path, "/");
        if (!path && !directory) {
            struct stat st;
            if (fstatat(fd, part, &st, AT_SYMLINK_NOFOLLOW) == 0) {
                if (!S_ISREG(st.st_mode)) errx(1, "expected regular file: %s", part);
            } else {
                if (errno != ENOENT) err(1, "stat %s", part);
                int file = openat(fd, part, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0644);
                if (file < 0) err(1, "create %s", part);
                close(file);
            }
            break;
        }
        int next = openat(fd, part, O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        if (next < 0 && errno == ENOENT) {
            if (mkdirat(fd, part, 0755)) err(1, "mkdir %s", part);
            next = openat(fd, part, O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC);
        }
        if (next < 0) err(1, "open directory %s", part);
        close(fd);
        fd = next;
    }
    close(fd);
}

static void attach_entry(const char *root, char *source, char *dest, char *type, char *opts)
{
    if (!opts || strcmp(type, "none"))
        errx(1, "expected SOURCE TARGET none OPTIONS");
    if (*source != '/' || *dest != '/' || !dest[1] || dest[strlen(dest)-1] == '/' ||
        strstr(dest, "//") || strstr(dest, "/./") || strstr(dest, "/../") ||
        !strcmp(strrchr(dest, '/'), "/.") || !strcmp(strrchr(dest, '/'), "/.."))
        errx(1, "expected absolute source and clean absolute target");
    unsigned long flags = options(opts);
    struct stat st;
    if (stat(source, &st)) err(1, "stat %s", source);
    if (!S_ISDIR(st.st_mode) && (!S_ISREG(st.st_mode) || (flags & MS_REC)))
        errx(1, "expected a directory or a regular file for bind: %s", source);

    char target[PATH_MAX];
    path_join(target, root, dest + 1);
    require_unmounted(target);
    prepare_target(dest + 1, S_ISDIR(st.st_mode));
    bind_path(source, target, flags);
}

void additional_mounts(const char *base, const char *root)
{
    char file[PATH_MAX];
    path_join(file, base, "mount.fstab");
    FILE *fp = fopen(file, "re");
    if (!fp && errno == ENOENT) return;
    if (!fp) err(1, "open %s", file);

    // Include the line in diagnostics from the shared mount helpers too.
    const char *program = getprogname();
    char context[64], *line = NULL;
    size_t capacity = 0, number = 0;
    ssize_t n;
    while ((n = getline(&line, &capacity, fp)) >= 0) {
        snprintf(context, sizeof context, "mount.fstab:%zu", ++number);
        setprogname(context);
        if (memchr(line, '\0', n)) errx(1, "embedded NUL");
        line[strcspn(line, "#")] = '\0';
        const char *space = " \t\r\n";
        char *rest, *source = strtok_r(line, space, &rest);
        if (!source) continue;
        char *target = strtok_r(NULL, space, &rest);
        char *type = strtok_r(NULL, space, &rest);
        char *opts = strtok_r(NULL, space, &rest);
        if (strtok_r(NULL, space, &rest)) errx(1, "too many fields");
        attach_entry(root, source, target, type, opts);
    }
    setprogname(program ? program : "launch");
    if (!feof(fp)) err(1, "read %s", file);
    free(line);
    fclose(fp);
}
