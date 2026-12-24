#pragma once

#include <limits.h>

void path_join(char out[PATH_MAX], const char *dir, const char *name);

void isolate(void);
void require_unmounted(const char *target);
void additional_mounts(const char *base, const char *root);
void bind_path(const char *source, const char *target, unsigned long flags);
void rebind(const char *target, unsigned long flags);
int mounted_as(const char *path, const char *type);

void sync_timezone(const char *rootfs);
void android_commands(void);
void storage_links(void);
void attach_storage(const char *root);

void session_join(void);
void session_list(void);
int session_stop(const char *id);

void provision(const char *rootfs, const char *root);

void assemble(const char *base, const char *rootfs, const char *root, int android);
_Noreturn void enter(const char *root, char *const argv[]);
