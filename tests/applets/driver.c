// SPDX-License-Identifier: Apache-2.0
// Test-only adapter for smoke scripts that pass [driver, applet, ...].
// run.py supplies the adjacent bin symlink in a private temporary directory.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 2 || !argv[1][0] || strchr(argv[1], '/') ||
        !strcmp(argv[1], ".") || !strcmp(argv[1], ".."))
        return 2;

    char *slash = strrchr(argv[0], '/');
    if (!slash) return 2;
    *slash = '\0';
    size_t size = strlen(argv[0]) + sizeof("/bin/") + strlen(argv[1]);
    char *path = malloc(size);
    if (!path) return 1;
    snprintf(path, size, "%s/bin/%s", argv[0], argv[1]);
    execv(path, argv + 1);
    perror(path);
    return 126;
}
