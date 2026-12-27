// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

// readlink omits the terminator and may silently truncate a full buffer.
// Keep the target as bytes because POSIX paths need not be valid UTF-8.
Result lu_readlink(Arg path) {
    for (size_t capacity = 256; capacity <= 1024 * 1024; capacity *= 2) {
        lean_object *bytes = lean_alloc_sarray(1, 0, capacity);
        ssize_t n = readlink(lean_string_cstr(path), (char *)lean_sarray_cptr(bytes), capacity);
        if (n < 0) {
            Result error = sys_error();
            lean_dec(bytes);
            return error;
        }
        if ((size_t)n < capacity) {
            lean_sarray_set_size(bytes, (size_t)n);
            return lean_io_result_mk_ok(bytes);
        }
        lean_dec(bytes);
    }
    return failure("symbolic link target too long");
}

// Publish edits by rename, so other links keep pointing to the old file.
// Never truncate the source, even when writing the replacement fails.
Result lu_sed_replace_file(Arg input, Arg name, Arg backup, Arg contents) {
    const char *path = lean_string_cstr(name), *saved = lean_string_cstr(backup);
    struct stat source;
    if (fstat(handle_fd(input), &source)) return sys_error();
    if (!S_ISREG(source.st_mode)) return failure("expected a regular input file");

    const char *base = strrchr(path, '/');
    size_t prefix = base ? (size_t)(base + 1 - path) : 0;
    char *tmp = malloc(prefix + sizeof ".sedXXXXXX");
    if (!tmp) return sys_error();
    memcpy(tmp, path, prefix);
    strcpy(tmp + prefix, ".sedXXXXXX");
    int fd = mkstemp(tmp);
    if (fd < 0) {
        Result error = sys_error();
        free(tmp);
        return error;
    }

    const uint8_t *data = lean_sarray_cptr(contents);
    size_t left = lean_sarray_size(contents);
    while (left) {
        ssize_t n = write(fd, data, left);
        if (n < 0 && errno == EINTR) continue;
        if (!n) errno = EIO;
        if (n <= 0) goto fail;
        data += n;
        left -= n;
    }
    // Never reinstall set-ID bits on modified content.
    if (fchown(fd, source.st_uid, source.st_gid) && errno != EPERM) goto fail;
    if (fchmod(fd, source.st_mode & 0777)) goto fail;
    int rc = close(fd);
    fd = -1;
    if (rc) goto fail;
    if (*saved && rename(path, saved)) goto fail;
    if (rename(tmp, path)) {
        int err = errno;
        if (*saved && rename(saved, path)) goto fail;
        errno = err;
        goto fail;
    }
    free(tmp);
    return done();
fail:;
    Result error = sys_error();
    if (fd >= 0) close(fd);
    unlink(tmp);
    free(tmp);
    return error;
}

Result lu_symlink(Arg target, Arg path) {
    return symlink(lean_string_cstr(target), lean_string_cstr(path)) ? sys_error() : done();
}

Result lu_chown(Arg path, Arg owner, Arg group) {
    const char *user = lean_string_cstr(owner), *grp = lean_string_cstr(group);
    unsigned uid = -1, gid = -1;
    if (*user && !numeric_id(user, &uid)) {
        struct passwd *p = getpwnam(user);
        if (!p) return failure("unknown user");
        uid = p->pw_uid;
    }
    if (*grp && !numeric_id(grp, &gid)) {
        struct group *g = getgrnam(grp);
        if (!g) return failure("unknown group");
        gid = g->gr_gid;
    }
    return chown(lean_string_cstr(path), uid, gid) ? sys_error() : done();
}

Result lu_permission_bits(Arg path) {
    struct stat st;
    if (stat(lean_string_cstr(path), &st)) return sys_error();
    return lean_io_result_mk_ok(lean_box_uint32(st.st_mode & 07777));
}

Result lu_current_umask(void) {
    mode_t mask = umask(0777);
    umask(mask);
    return lean_io_result_mk_ok(lean_box_uint32(mask));
}

Result lu_chmod(Arg path, uint32_t mode) {
    return chmod(lean_string_cstr(path), mode) ? sys_error() : done();
}

Result lu_fifo(Arg path) {
    return mkfifo(lean_string_cstr(path), 0666) ? sys_error() : done();
}

// The applet creates directories serially. Apply -m at creation so a private
// directory is never exposed and no later chmod can follow a swapped path.
Result lu_mkdir_mode(Arg path, uint32_t mode, uint8_t parents) {
    const char *name = lean_string_cstr(path);
    mode_t saved = umask(0);
    int rc = mkdir(name, mode);
    int err = errno;
    umask(saved);
    if (rc == 0) return done();
    if (parents && err == EEXIST) {
        struct stat st;
        if (stat(name, &st) == 0 && S_ISDIR(st.st_mode)) return done();
    }
    return failure(strerror(err));
}

// Linux reports st_blocks in 512-byte units, including for symlinks.
Result lu_du_blocks(Arg path) {
    struct stat s;
    if (lstat(lean_string_cstr(path), &s)) return sys_error();
    return lean_io_result_mk_ok(lean_box_uint64((uint64_t)s.st_blocks));
}

// None means stdin. Lean's IO.FS.Handle wraps a borrowed FILE *.
Result lu_cat_check_input(Arg handle) {
    int fd = STDIN_FILENO;
    if (!lean_is_scalar(handle)) fd = handle_fd(lean_ctor_get(handle, 0));
    struct stat in, out;
    if (fd < 0 || fstat(fd, &in) || fstat(STDOUT_FILENO, &out)) return sys_error();
    if (S_ISDIR(in.st_mode)) return failure(strerror(EISDIR));
    // An empty file or an input already at EOF cannot feed its own output.
    if (S_ISREG(out.st_mode) && in.st_dev == out.st_dev && in.st_ino == out.st_ino
        && lseek(fd, 0, SEEK_CUR) < in.st_size)
        return failure("input file is output file");
    return done();
}

// Create the private index without ever granting group or other access.
// A restrictive umask can remove owner bits. Restore them only via the fd.
Result lu_updatedb_write(Arg path, Arg entries) {
    int flags = O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC;
    int fd = open(lean_string_cstr(path), flags, 0600);
    if (fd < 0) return sys_error();
    struct stat st;
    if (fstat(fd, &st) || ((st.st_mode & 0777) != 0600 && fchmod(fd, 0600)))
        goto error;

    const uint8_t *bytes = lean_sarray_cptr(entries);
    size_t left = lean_sarray_size(entries);
    while (left) {
        ssize_t n = write(fd, bytes, left);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) {
            if (!n) errno = EIO;
            goto error;
        }
        bytes += n;
        left -= n;
    }
    return close(fd) ? sys_error() : done();
error:;
    Result error = sys_error();
    close(fd);
    return error;
}

Result lu_statvfs(Arg path) {
    struct statvfs s;
    if (statvfs(lean_string_cstr(path), &s)) return sys_error();
    char buf[128];
    snprintf(buf, sizeof buf, "%llu %llu %llu %llu", (unsigned long long)s.f_frsize,
        (unsigned long long)s.f_blocks, (unsigned long long)s.f_bfree,
        (unsigned long long)s.f_bavail);
    return text(buf);
}

// Compare identities because a bind mount of / has its own canonical path.
Result lu_rm_check_directory(Arg path) {
    struct stat dir, root;
    if (stat("/", &root) || lstat(lean_string_cstr(path), &dir)) return sys_error();
    if (!S_ISDIR(dir.st_mode)) return failure("Not a directory");
    if (dir.st_dev == root.st_dev && dir.st_ino == root.st_ino)
        return failure("refusing to remove the root directory");
    return done();
}

Result lu_truncate(Arg path, uint64_t size, uint8_t no_create) {
    const char *name = lean_string_cstr(path);
    off_t length = (off_t)size;
    if (length < 0 || (uint64_t)length != size) return failure("byte count out of range");

    // Avoid opening known special files. Recheck the actual descriptor before resizing.
    struct stat before, st;
    int flags = O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY | O_CLOEXEC;
    if (lstat(name, &before)) {
        if (errno != ENOENT) return sys_error();
        if (no_create) return done();
        flags |= O_CREAT | O_EXCL;
    } else if (!S_ISREG(before.st_mode) || before.st_nlink != 1) {
        return failure("requires a regular file with one link");
    }

    int fd = open(name, flags, 0666);
    if (fd < 0) return no_create && errno == ENOENT ? done() : sys_error();
    Result error;
    if (fstat(fd, &st)) error = sys_error();
    else if (!S_ISREG(st.st_mode) || st.st_nlink != 1)
        error = failure("requires a regular file with one link");
    else if (!(flags & O_CREAT) && (st.st_dev != before.st_dev || st.st_ino != before.st_ino))
        error = failure("file changed while opening");
    else if (ftruncate(fd, length)) error = sys_error();
    else return close(fd) ? sys_error() : done();
    close(fd);
    return error;
}

Result lu_sync_all(void) {
    sync();
    return done();
}

Result lu_mktemp_exclusive(Arg path, uint8_t directory) {
    const char *name = lean_string_cstr(path);
    if (directory) {
        if (mkdir(name, 0700) == 0) return lean_io_result_mk_ok(lean_box(1));
    } else {
        int fd = open(name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
        if (fd >= 0) {
            if (close(fd)) return sys_error();
            return lean_io_result_mk_ok(lean_box(1));
        }
    }
    return errno == EEXIST ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
}

static Result sync_path(Arg path, int (*flush)(int)) {
    int fd = open(lean_string_cstr(path), O_RDONLY | O_NONBLOCK);
    if (fd < 0) return sys_error();
    // Distinguish flush failures from open failures and preserve errno across close.
    int err = flush(fd) ? errno : 0;
    close(fd);
    if (err)
        return lean_io_result_mk_error(
            lean_mk_io_error_other_error(err, lean_mk_string(strerror(err))));
    return done();
}

Result lu_fdatasync(Arg path) {
#ifdef __APPLE__
    // Darwin provides the stronger fsync operation for data-only requests.
    return sync_path(path, fsync);
#else
    return sync_path(path, fdatasync);
#endif
}

Result lu_fsync(Arg path) {
    return sync_path(path, fsync);
}
