// Follow Android's time zone. Write only when it changes.
#include "dcau.h"

#include <err.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/system_properties.h>
#include <unistd.h>

/* Sessions can start together, so replace files instead of rewriting them. */
static void replace(const char *temporary, const char *path)
{
    if (rename(temporary, path))
        err(1, "%s", path);
}

static void set_link(const char *path, const char *target)
{
    char now[PATH_MAX], temporary[PATH_MAX];
    ssize_t n = readlink(path, now, sizeof now);
    if (n == (ssize_t)strlen(target) && !memcmp(now, target, (size_t)n))
        return;
    snprintf(temporary, sizeof temporary, "%s.%d", path, getpid());
    unlink(temporary);
    if (symlink(target, temporary))
        err(1, "%s", temporary);
    replace(temporary, path);
}

static void set_line(const char *path, const char *value)
{
    char now[PROP_VALUE_MAX + 2] = "", line[PROP_VALUE_MAX + 2], temporary[PATH_MAX];
    snprintf(line, sizeof line, "%s\n", value);
    FILE *fp = fopen(path, "re");
    if (fp) {
        now[fread(now, 1, sizeof now - 1, fp)] = '\0';
        fclose(fp);
        if (!strcmp(now, line))
            return;
    }
    snprintf(temporary, sizeof temporary, "%s.%d", path, getpid());
    fp = fopen(temporary, "we");
    if (!fp || fputs(line, fp) == EOF || fclose(fp))
        err(1, "%s", temporary);
    replace(temporary, path);
}

static void read_zone(void *cookie, const char *name, const char *zone, uint32_t serial)
{
    (void)name;
    (void)serial;
    const char *rootfs = cookie;
    if (!*zone || *zone == '/' || strstr(zone, "..") || strlen(zone) >= PROP_VALUE_MAX)
        return;

    char target[PATH_MAX], path[PATH_MAX];
    struct stat st;
    path_join(target, "/usr/share/zoneinfo", zone);
    path_join(path, rootfs, target + 1);
    if (stat(path, &st) || !S_ISREG(st.st_mode))
        return;
    path_join(path, rootfs, "etc/localtime");
    set_link(path, target);
    path_join(path, rootfs, "etc/timezone");
    set_line(path, zone);
}

void sync_timezone(const char *rootfs)
{
    const prop_info *pi = __system_property_find("persist.sys.timezone");
    if (pi)
        __system_property_read_callback(pi, read_zone, (void *)rootfs);
}
