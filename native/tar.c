// SPDX-License-Identifier: Apache-2.0
// Native file-descriptor operations for tar. The Lean reader validates
// paths and headers and decides which archive entries may be materialized.
#define _GNU_SOURCE
#include <lean/lean.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef lean_obj_res Result;
typedef b_lean_obj_arg Arg;

static Result failure(const char *message) {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

static Result sys_error(void) { return failure(strerror(errno)); }

Result lu_tar_attributes(Arg name) {
    struct stat st;
    if (lstat(lean_string_cstr(name), &st)) return sys_error();
    char buf[96];
    snprintf(buf, sizeof buf, "%u %u %u %lld", st.st_mode & 07777,
             (unsigned)st.st_uid, (unsigned)st.st_gid, (long long)st.st_mtime);
    return lean_io_result_mk_ok(lean_mk_string(buf));
}

// Walk every parent relative to the descriptor already opened. O_NOFOLLOW
// at the leaf alone would allow a symlink in a parent to escape the tree.
static int parent_fd(char *path, char **leaf, int create) {
    int dir = open(".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (dir < 0) return -1;
    for (;;) {
        char *end = strchr(path, '/');
        if (end) *end = 0;
        if (!*path || !strcmp(path, ".") || !strcmp(path, "..")) {
            close(dir);
            errno = EINVAL;
            return -1;
        }
        if (!end) {
            *leaf = path;
            return dir;
        }
        if (create && mkdirat(dir, path, 0777) && errno != EEXIST) {
            int err = errno;
            close(dir);
            errno = err;
            return -1;
        }
        int next = openat(dir, path, O_DIRECTORY | O_NOFOLLOW | O_RDONLY | O_CLOEXEC);
        int err = errno;
        close(dir);
        if (next < 0) {
            errno = err;
            return -1;
        }
        dir = next;
        path = end + 1;
    }
}

static int write_member(int fd, const uint8_t *bytes, size_t left) {
    while (left) {
        ssize_t n = write(fd, bytes, left);
        if (n < 0 && errno == EINTR) continue;
        if (!n) errno = EIO;
        if (n <= 0) return -1;
        bytes += n;
        left -= n;
    }
    return 0;
}

static int hard_link(const char *src, int dir, const char *leaf) {
    char *copy = strdup(src), *target;
    if (!copy) return -1;
    int from = parent_fd(copy, &target, 0);
    int rc = -1;
    if (from >= 0) {
        struct stat st;
        if (!fstatat(from, target, &st, AT_SYMLINK_NOFOLLOW)) {
            if (S_ISREG(st.st_mode)) rc = linkat(from, target, dir, leaf, 0);
            else errno = EINVAL;
        }
        int err = errno;
        close(from);
        errno = err;
    }
    free(copy);
    return rc;
}

// Kinds 0, 1, 2 and 5 correspond to USTAR file, hard link, symbolic link
// and directory. Kind 6 finalizes new directories after writing children.
Result lu_tar_member(Arg name, Arg target, Arg contents, uint32_t mode, uint64_t stamp,
                     uint8_t kind) {
    char *path = strdup(lean_string_cstr(name)), *leaf;
    if (!path) return sys_error();
    int dir = parent_fd(path, &leaf, kind != 6);
    if (dir < 0) {
        Result error = sys_error();
        free(path);
        return error;
    }
    int fd = -1, rc = 0, created = 0;
    if (kind == 1) {
        rc = hard_link(lean_string_cstr(target), dir, leaf);
    } else if (kind == 2) {
        rc = symlinkat(lean_string_cstr(target), dir, leaf);
    } else if (kind == 5) {
        rc = mkdirat(dir, leaf, 0700);
        if (!rc) created = 1;
        else if (errno == EEXIST) {
            fd = openat(dir, leaf, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
            rc = fd < 0;
        }
    } else {
        int flags = kind == 6 ? O_RDONLY | O_DIRECTORY : O_WRONLY | O_CREAT | O_EXCL;
        fd = openat(dir, leaf, flags | O_NOFOLLOW | O_CLOEXEC, 0000);
        if (fd < 0) rc = -1;
        else {
            if (!kind) rc = write_member(fd, lean_sarray_cptr(contents), lean_sarray_size(contents));
            mode_t mask = umask(0777);
            umask(mask);
            struct timespec times[2] = {{0, UTIME_OMIT}, {(time_t)stamp, 0}};
            if (!rc) rc = futimens(fd, times);
            if (!rc) rc = fchmod(fd, mode & 0777 & ~mask);
        }
    }
    int err = errno;
    if (fd >= 0 && close(fd) && !rc) {
        rc = -1;
        err = errno;
    }
    close(dir);
    free(path);
    if (rc) return failure(strerror(err));
    return lean_io_result_mk_ok(lean_box(created));
}

// Load only the requested in-process compression filter. ARCHIVE_WARN can
// indicate an external fallback, which we deliberately decline. Uncompressed
// archives have no dependency on libarchive or command-line codecs.
#define LOAD(ret, name, args) \
    ret (*name) args = dlsym(lib, #name); \
    if (!name) return failure("missing libarchive function " #name)

static Result decompress(void *lib, int (*filter)(void *), Arg source) {
    LOAD(void *, archive_read_new, (void));
    LOAD(int, archive_read_support_format_raw, (void *));
    LOAD(int, archive_read_open_memory, (void *, const void *, size_t));
    LOAD(int, archive_read_next_header, (void *, void **));
    LOAD(ssize_t, archive_read_data, (void *, void *, size_t));
    LOAD(int, archive_read_free, (void *));
    void *reader = archive_read_new(), *entry = NULL;
    if (!reader) return failure("cannot create decompressor");
    if (filter(reader) || archive_read_support_format_raw(reader) ||
        archive_read_open_memory(reader, lean_sarray_cptr(source), lean_sarray_size(source)) ||
        archive_read_next_header(reader, &entry)) {
        archive_read_free(reader);
        return failure("cannot open compressed archive");
    }
    size_t used = 0, capacity = 65536;
    lean_object *out = lean_alloc_sarray(1, 0, capacity);
    for (;;) {
        ssize_t n = archive_read_data(reader, lean_sarray_cptr(out) + used, capacity - used);
        if (n < 0 || used > SIZE_MAX / 2) {
            archive_read_free(reader);
            lean_dec(out);
            return failure("cannot decompress archive");
        }
        if (!n) break;
        used += n;
        if (used == capacity) {
            capacity *= 2;
            lean_object *next = lean_alloc_sarray(1, 0, capacity);
            memcpy(lean_sarray_cptr(next), lean_sarray_cptr(out), used);
            lean_dec(out);
            out = next;
        }
    }
    archive_read_free(reader);
    lean_sarray_set_size(out, used);
    return lean_io_result_mk_ok(out);
}

static Result compress_bytes(void *lib, int (*filter)(void *), Arg source) {
    LOAD(void *, archive_write_new, (void));
    LOAD(int, archive_write_set_format_raw, (void *));
    LOAD(int, archive_write_open_memory, (void *, void *, size_t, size_t *));
    LOAD(int, archive_write_header, (void *, void *));
    LOAD(ssize_t, archive_write_data, (void *, const void *, size_t));
    LOAD(int, archive_write_close, (void *));
    LOAD(int, archive_write_free, (void *));
    LOAD(void *, archive_entry_new, (void));
    LOAD(void, archive_entry_set_size, (void *, int64_t));
    LOAD(void, archive_entry_set_pathname, (void *, const char *));
    LOAD(void, archive_entry_set_filetype, (void *, unsigned int));
    LOAD(void, archive_entry_free, (void *));
    size_t size = lean_sarray_size(source);
    if (size > SIZE_MAX / 2) return failure("archive is too large");
    void *writer = archive_write_new();
    if (!writer) return failure("cannot create compressor");
    void *entry = archive_entry_new();
    if (!entry) {
        archive_write_free(writer);
        return failure("cannot create archive entry");
    }
    archive_entry_set_filetype(entry, S_IFREG);
    archive_entry_set_pathname(entry, "data.tar");
    archive_entry_set_size(entry, size);
    size_t capacity = size + size / 10 + 65536, used = 0;
    lean_object *out = lean_alloc_sarray(1, 0, capacity);
    int error = filter(writer) || archive_write_set_format_raw(writer) ||
        archive_write_open_memory(writer, lean_sarray_cptr(out), capacity, &used) ||
        archive_write_header(writer, entry) ||
        archive_write_data(writer, lean_sarray_cptr(source), size) != (ssize_t)size ||
        archive_write_close(writer);
    archive_entry_free(entry);
    archive_write_free(writer);
    if (error) {
        lean_dec(out);
        return failure("cannot compress archive");
    }
    lean_sarray_set_size(out, used);
    return lean_io_result_mk_ok(out);
}

Result lu_tar_filter(Arg source, uint8_t codec, uint8_t encode) {
    static const char *filters[] = {"none", "gzip", "bzip2", "xz", "zstd"};
    if (!codec || codec >= sizeof filters / sizeof filters[0]) return failure("unknown filter");
    void *lib = dlopen("libarchive.so.13", RTLD_NOW | RTLD_LOCAL);
    if (!lib) return failure("compressed tar needs libarchive.so.13");
    char name[80];
    snprintf(name, sizeof name, "archive_%s_filter_%s",
             encode ? "write_add" : "read_support", filters[codec]);
    int (*filter)(void *) = dlsym(lib, name);
    Result result = !filter ? failure("missing compression filter") :
        encode ? compress_bytes(lib, filter, source) : decompress(lib, filter, source);
    dlclose(lib);
    return result;
}
