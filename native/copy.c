// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

// cp passes the raw readlink bytes with one trailing NUL. A collision
// leaves the existing entry intact so cp can apply its overwrite policy.
Result lu_cp_symlink(Arg target, Arg path) {
    size_t len = lean_sarray_size(target);
    const char *bytes = (const char *)lean_sarray_cptr(target);
    if (!len || bytes[len - 1]) return failure("unterminated link target");
    if (!symlink(bytes, lean_string_cstr(path))) return lean_io_result_mk_ok(lean_box(1));
    if (errno == EEXIST) return lean_io_result_mk_ok(lean_box(0));
    return sys_error();
}

// Lean's IO.FS.Handle wraps a FILE *. Match the CopyTarget constructors in
// Lutils.Shared.Copy and compare the open files, not their path spellings.
Result lu_copy_target(Arg input, Arg output, uint8_t update) {
    enum { SAME_FILE, CURRENT, REGULAR, OTHER };
    struct stat src, dst;
    if (fstat(handle_fd(input), &src) || fstat(handle_fd(output), &dst)) return sys_error();
    if (src.st_dev == dst.st_dev && src.st_ino == dst.st_ino)
        return lean_io_result_mk_ok(lean_box(SAME_FILE));
    if (update) {
#ifdef __APPLE__
        struct timespec a = src.st_mtimespec, b = dst.st_mtimespec;
#else
        struct timespec a = src.st_mtim, b = dst.st_mtim;
#endif
        if (a.tv_sec < b.tv_sec || (a.tv_sec == b.tv_sec && a.tv_nsec <= b.tv_nsec))
            return lean_io_result_mk_ok(lean_box(CURRENT));
    }
    return lean_io_result_mk_ok(lean_box(S_ISREG(dst.st_mode) ? REGULAR : OTHER));
}

// Compare rename operands without opening them or following the destination.
Result lu_mv_same_file(Arg src, Arg dst, uint8_t follow_source) {
    struct stat from, to;
    const char *name = lean_string_cstr(src);
    if (follow_source ? stat(name, &from) : lstat(name, &from)) {
        // A dangling or looping source symlink can still be moved.
        if (follow_source && (errno == ENOENT || errno == ENOTDIR || errno == ELOOP))
            return lean_io_result_mk_ok(lean_box(0));
        return sys_error();
    }
    if (lstat(lean_string_cstr(dst), &to)) return sys_error();
    return lean_io_result_mk_ok(lean_box(from.st_dev == to.st_dev && from.st_ino == to.st_ino));
}

// Preserve the pre-read stat snapshot, including nanoseconds and access time.
static void cp_stat_foreach(void *data, Arg visit) {} // No Lean references.
static lean_external_class cp_stat_class = {free, cp_stat_foreach};

static Result cp_stat_result(struct stat *st) {
    struct stat *snapshot = malloc(sizeof *snapshot);
    if (!snapshot) return failure("out of memory");
    *snapshot = *st;
    return lean_io_result_mk_ok(lean_alloc_external(&cp_stat_class, snapshot));
}

Result lu_cp_stat_path(Arg path, uint8_t follow) {
    struct stat st;
    const char *name = lean_string_cstr(path);
    if (follow ? stat(name, &st) : lstat(name, &st)) return sys_error();
    return cp_stat_result(&st);
}

Result lu_cp_stat_handle(Arg input) {
    struct stat st;
    if (fstat(handle_fd(input), &st)) return sys_error();
    return cp_stat_result(&st);
}

Result lu_cp_key(Arg source) {
    const struct stat *st = lean_get_external_data(source);
    if (st->st_nlink < 2) return text("");
    char key[48];
    snprintf(key, sizeof key, "%ju:%ju", (uintmax_t)st->st_dev, (uintmax_t)st->st_ino);
    return text(key);
}

// IO.FS.Handle wraps a FILE *. Reuse the input handle's runtime class so
// the output gets the same finalizer. Keep incomplete files private.
Result lu_cp_create(Arg input, Arg path) {
    int fd = open(lean_string_cstr(path), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (fd < 0)
        return errno == EEXIST ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
    FILE *output = fdopen(fd, "wb");
    if (!output) {
        Result error = sys_error();
        close(fd);
        return error;
    }
    lean_object *some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, lean_alloc_external(lean_get_external_class(input), output));
    return lean_io_result_mk_ok(some);
}

static void cp_times(const struct stat *st, struct timespec times[2]) {
#ifdef __APPLE__
    times[0] = st->st_atimespec;
    times[1] = st->st_mtimespec;
#else
    times[0] = st->st_atim;
    times[1] = st->st_mtim;
#endif
}

// Match CopyMode in Lutils.Shared.Copy.
enum cp_mode { CP_MASKED, CP_PRESERVE, CP_DEFAULTS };

static Result cp_finish_fd(int fd, const struct stat *src, uint8_t created,
                           uint8_t mode, uint8_t owner, uint8_t timestamps) {
    struct stat dst;
    if (fstat(fd, &dst)) return sys_error();
    if (!S_ISREG(dst.st_mode) && !S_ISDIR(dst.st_mode)) return done();
    if (owner && (src->st_uid != dst.st_uid || src->st_gid != dst.st_gid)) {
        if (fchown(fd, src->st_uid, src->st_gid) && errno != EPERM) return sys_error();
        if (fstat(fd, &dst)) return sys_error();
    }
    if (mode == CP_PRESERVE || created) {
        mode_t permissions = src->st_mode & 07777;
        if (mode == CP_DEFAULTS) permissions = S_ISDIR(dst.st_mode) ? 0777 : 0666;
        if (mode != CP_PRESERVE) {
            mode_t mask = umask(0777);
            umask(mask);
            permissions &= 0777 & ~mask;
        }
        // Never restore set-ID bits for a different owning user or group.
        if (src->st_uid != dst.st_uid || src->st_gid != dst.st_gid)
            permissions &= ~(S_ISUID | S_ISGID);
        if (fchmod(fd, permissions)) return sys_error();
    }
    if (timestamps) {
        struct timespec times[2];
        cp_times(src, times);
        if (futimens(fd, times)) return sys_error();
    }
    return done();
}

Result lu_cp_finish_file(Arg source, Arg output, uint8_t created,
                         uint8_t mode, uint8_t owner, uint8_t timestamps) {
    return cp_finish_fd(handle_fd(output), lean_get_external_data(source),
                        created, mode, owner, timestamps);
}

Result lu_cp_finish_dir(Arg source, Arg path, uint8_t created,
                        uint8_t mode, uint8_t owner, uint8_t timestamps) {
    if (!created && mode != CP_PRESERVE && !owner && !timestamps) return done();
    int fd = open(lean_string_cstr(path), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return sys_error();
    Result result = cp_finish_fd(fd, lean_get_external_data(source),
                                 created, mode, owner, timestamps);
    close(fd);
    return result;
}

Result lu_cp_finish_link(Arg source, Arg path, uint8_t owner, uint8_t timestamps) {
    const struct stat *src = lean_get_external_data(source);
    const char *name = lean_string_cstr(path);
    if (owner && lchown(name, src->st_uid, src->st_gid) && errno != EPERM) return sys_error();
    if (timestamps) {
        struct timespec times[2];
        cp_times(src, times);
        if (utimensat(AT_FDCWD, name, times, AT_SYMLINK_NOFOLLOW)) return sys_error();
    }
    return done();
}

#ifdef __linux__
#include <linux/fs.h>
#include <sys/ioctl.h>
#endif

Result lu_cp_clone(Arg input, Arg output) {
#ifdef FICLONE
    if (!ioctl(handle_fd(output), FICLONE, handle_fd(input)))
        return lean_io_result_mk_ok(lean_box(1));
#endif
    return lean_io_result_mk_ok(lean_box(0));
}

// Keep partial copies private. Never resolve the destination path again after
// exclusive creation, even for chmod or cleanup after a failed copy.
Result lu_install_new(Arg src, Arg dest, uint32_t mode, Arg timestamps_from) {
    int input = open(lean_string_cstr(src), O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC);
    if (input < 0) return sys_error();
    int output = -1;
    struct stat st;
    if (fstat(input, &st)) goto error;
    if (!S_ISREG(st.st_mode)) {
        close(input);
        return failure("expected a regular file");
    }
    const char *times_from = lean_string_cstr(timestamps_from);
    if (*times_from && strcmp(times_from, lean_string_cstr(src)) && stat(times_from, &st))
        goto error;
    output = open(lean_string_cstr(dest), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (output < 0) goto error;

    char buf[65536];
    for (;;) {
        ssize_t n = read(input, buf, sizeof buf);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) goto error;
        if (!n) break;
        for (ssize_t pos = 0; pos < n; ) {
            ssize_t written = write(output, buf + pos, n - pos);
            if (written < 0 && errno == EINTR) continue;
            if (!written) errno = EIO;
            if (written <= 0) goto error;
            pos += written;
        }
    }
    if (*times_from) {
#ifdef __APPLE__
        struct timespec times[2] = {st.st_atimespec, st.st_mtimespec};
#else
        struct timespec times[2] = {st.st_atim, st.st_mtim};
#endif
        if (futimens(output, times)) goto error;
    }
    if (fchmod(output, mode)) goto error;
    close(input);
    return close(output) ? sys_error() : done();
error:;
    Result result = sys_error();
    close(input);
    if (output >= 0) close(output);
    return result;
}
