#pragma once

#include <limits.h>

void path_join(char out[PATH_MAX], const char *dir, const char *name);

void isolate(void);
void require_unmounted(const char *target);
void additional_mounts(const char *base, const char *root);
void bind_path(const char *source, const char *target, unsigned long flags);
void rebind(const char *target, unsigned long flags);
void directory(const char *path);
void copy_link(const char *source, const char *target);
int mounted_as(const char *path, const char *type);

void sync_timezone(const char *rootfs);
void android_claim(const char *root);
void android_attach(const char *root);

void session_join(const char *tree);
void session_list(const char *tree);
int session_stop(const char *tree, const char *id);
int tree_find(const char *tree, const char *rootfs, int *root);
int tree_populated(const char *tree);

const char *provision_state(void);
void provision(const char *rootfs, const char *root);
_Noreturn void configure(const char *root, int first);

int started(int root);
void start_provision(const char *rootfs, const char *root);
_Noreturn void start(const char *root);

void assemble(const char *base, const char *rootfs, const char *root, int android);
_Noreturn void enter(const char *root, char *const argv[]);
