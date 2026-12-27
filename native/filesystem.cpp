// SPDX-License-Identifier: Apache-2.0
#include "posix.h"
#include "ffi.hpp"

using lutils::OwnedFd;
using lutils::io_done;
using lutils::io_error;

extern "C" Result lu_close(uint32_t fd) noexcept {
    return ::close(fd) ? sys_error() : done();
}

static Result io_bool(bool value) {
    return lean_io_result_mk_ok(lean_box(value));
}

static auto write_bytes(lutils::BorrowedFd fd, Arg bytes) {
    return lutils::write_all(fd, {lean_sarray_cptr(bytes), lean_sarray_size(bytes)});
}

extern "C" Result lu_readlink(Arg path, uint32_t capacity) {
    auto bytes = lean_alloc_sarray(1, 0, capacity);
    auto data = reinterpret_cast<char *>(lean_sarray_cptr(bytes));
    auto n = readlink(lean_string_cstr(path), data, capacity);
    if (n < 0) {
        auto error = errno;
        lean_dec(bytes);
        return io_error(error);
    }
    lean_sarray_set_size(bytes, static_cast<size_t>(n));
    return lean_io_result_mk_ok(bytes);
}

struct PendingEdit {
    const char *path = nullptr;
    ~PendingEdit() {
        if (path) unlink(path);
    }
};

// Keep exclusive creation, descriptor checks, write-back and rename together.
// Never truncate the source or reinstall set-ID bits on modified content.
extern "C" Result lu_sed_replace_file(Arg input, Arg name, Arg backup, Arg pattern, Arg contents) {
    const char *path = lean_string_cstr(name), *saved = lean_string_cstr(backup);
    struct stat source;
    if (fstat(handle_fd(input), &source)) return sys_error();
    if (!S_ISREG(source.st_mode)) return failure("expected a regular input file");

    std::unique_ptr<char, decltype(&std::free)> tmp(strdup(lean_string_cstr(pattern)), &std::free);
    if (!tmp) return sys_error();
    PendingEdit pending;
    auto fd = OwnedFd::adopt(mkstemp(tmp.get()));
    if (!fd) return io_error(fd.error().code);
    pending.path = tmp.get();

    auto output = fd->borrow();
    if (auto status = write_bytes(output, contents); !status) return io_done(status);
    if (fchown(output.value, source.st_uid, source.st_gid) && errno != EPERM) return sys_error();
    if (fchmod(output.value, source.st_mode & 0777)) return sys_error();
    if (auto status = fd->close(); !status) return io_done(status);
    if (*saved && rename(path, saved)) return sys_error();
    if (rename(tmp.get(), path)) {
        int err = errno;
        if (*saved && rename(saved, path)) return sys_error();
        return io_error(err);
    }
    pending.path = nullptr;
    return done();
}

extern "C" Result lu_symlink(Arg target, Arg path) {
    return symlink(lean_string_cstr(target), lean_string_cstr(path)) ? sys_error() : done();
}

extern "C" Result lu_chown(Arg path, uint32_t uid, uint32_t gid) {
    return chown(lean_string_cstr(path), uid, gid) ? sys_error() : done();
}

extern "C" Result lu_stat_mode(Arg path) {
    struct stat st;
    if (stat(lean_string_cstr(path), &st)) return sys_error();
    return lean_io_result_mk_ok(lean_box_uint32(st.st_mode));
}

extern "C" Result lu_current_umask() {
    mode_t mask = umask(0777);
    umask(mask);
    return lean_io_result_mk_ok(lean_box_uint32(mask));
}

extern "C" Result lu_chmod(Arg path, uint32_t mode) {
    return chmod(lean_string_cstr(path), mode) ? sys_error() : done();
}

extern "C" Result lu_fifo(Arg path) {
    return mkfifo(lean_string_cstr(path), 0666) ? sys_error() : done();
}

// Apply the exact mode at creation. Never chmod through a path that could
// have been swapped, and restore the process mask before any Lean allocation.
extern "C" Result lu_mkdir_mode(Arg path, uint32_t mode) {
    const char *name = lean_string_cstr(path);
    mode_t saved = umask(0);
    int rc = mkdir(name, mode);
    int err = errno;
    umask(saved);
    if (rc == 0) return lean_io_result_mk_ok(lean_box(0));
    if (err != EEXIST) return io_error(err);
    auto some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, lean_mk_string(strerror(err)));
    return lean_io_result_mk_ok(some);
}

extern "C" Result lu_du_blocks(Arg path) {
    struct stat s;
    if (lstat(lean_string_cstr(path), &s)) return sys_error();
    return lean_io_result_mk_ok(lean_box_uint64(s.st_blocks));
}

// None means stdin. Lean's IO.FS.Handle wraps a borrowed FILE *.
extern "C" Result lu_cat_feeds_output(Arg handle) {
    int fd = lean_is_scalar(handle) ? STDIN_FILENO : handle_fd(lean_ctor_get(handle, 0));
    struct stat in, out;
    if (fd < 0 || fstat(fd, &in) || fstat(STDOUT_FILENO, &out)) return sys_error();
    if (S_ISDIR(in.st_mode)) return failure(strerror(EISDIR));
    // An empty file or an input already at EOF cannot feed its own output.
    return io_bool(S_ISREG(out.st_mode) && in.st_dev == out.st_dev && in.st_ino == out.st_ino
                   && lseek(fd, 0, SEEK_CUR) < in.st_size);
}

// A restrictive umask can remove owner bits. Restore them only via the fd.
extern "C" Result lu_updatedb_write(Arg path, Arg entries) {
    auto fd = OwnedFd::adopt(open(lean_string_cstr(path), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC,
                                  0600));
    if (!fd) return io_error(fd.error().code);
    auto output = fd->borrow();
    struct stat st;
    if (fstat(output.value, &st) || ((st.st_mode & 0777) != 0600 && fchmod(output.value, 0600)))
        return sys_error();
    if (auto status = write_bytes(output, entries); !status) return io_done(status);
    return io_done(fd->close());
}

// Match Df.Stats' four boxed Nat fields in declaration order.
extern "C" Result lu_statvfs(Arg path) {
    struct statvfs s;
    if (statvfs(lean_string_cstr(path), &s)) return sys_error();
    auto stats = lean_alloc_ctor(0, 4, 0);
    lean_ctor_set(stats, 0, lean_uint64_to_nat(s.f_frsize));
    lean_ctor_set(stats, 1, lean_uint64_to_nat(s.f_blocks));
    lean_ctor_set(stats, 2, lean_uint64_to_nat(s.f_bfree));
    lean_ctor_set(stats, 3, lean_uint64_to_nat(s.f_bavail));
    return lean_io_result_mk_ok(stats);
}

// Compare identities because a bind mount of / has its own canonical path.
extern "C" Result lu_is_root_directory(Arg path) {
    struct stat dir, root;
    if (stat("/", &root) || lstat(lean_string_cstr(path), &dir)) return sys_error();
    if (!S_ISDIR(dir.st_mode)) return failure("Not a directory");
    return io_bool(dir.st_dev == root.st_dev && dir.st_ino == root.st_ino);
}

extern "C" Result lu_truncate(Arg path, uint64_t size, uint8_t no_create) {
    const char *name = lean_string_cstr(path);
    auto length = static_cast<off_t>(size);
    if (length < 0 || static_cast<uint64_t>(length) != size)
        return failure("byte count out of range");

    // Avoid known special files and recheck the opened descriptor before resizing.
    struct stat before, st;
    int flags = O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY | O_CLOEXEC;
    if (lstat(name, &before)) {
        if (errno != ENOENT) return sys_error();
        if (no_create) return done();
        flags |= O_CREAT | O_EXCL;
    } else if (!S_ISREG(before.st_mode) || before.st_nlink != 1) {
        return failure("requires a regular file with one link");
    }

    auto fd = OwnedFd::adopt(open(name, flags, 0666));
    if (!fd) {
        int err = fd.error().code;
        return no_create && err == ENOENT ? done() : io_error(err);
    }
    auto output = fd->borrow();
    if (fstat(output.value, &st)) return sys_error();
    if (!S_ISREG(st.st_mode) || st.st_nlink != 1)
        return failure("requires a regular file with one link");
    if (!(flags & O_CREAT) && (st.st_dev != before.st_dev || st.st_ino != before.st_ino))
        return failure("file changed while opening");
    if (ftruncate(output.value, length)) return sys_error();
    return io_done(fd->close());
}

extern "C" Result lu_sync_all() {
    sync();
    return done();
}

extern "C" Result lu_mktemp_exclusive(Arg path, uint8_t directory) {
    const char *name = lean_string_cstr(path);
    if (directory) {
        if (mkdir(name, 0700) == 0) return io_bool(true);
        return errno == EEXIST ? io_bool(false) : sys_error();
    }
    auto fd = OwnedFd::adopt(open(name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600));
    if (!fd) {
        int err = fd.error().code;
        return err == EEXIST ? io_bool(false) : io_error(err);
    }
    if (auto status = fd->close(); !status) return io_done(status);
    return io_bool(true);
}

static Result sync_path(Arg path, int (*flush)(int)) {
    auto fd = OwnedFd::adopt(open(lean_string_cstr(path), O_RDONLY | O_NONBLOCK));
    if (!fd) return io_error(fd.error().code);
    // Preserve the distinction between errors from open and from flush.
    if (flush(fd->borrow().value)) {
        int err = errno;
        return lean_io_result_mk_error(
            lean_mk_io_error_other_error(err, lean_mk_string(strerror(err))));
    }
    return done();
}

extern "C" Result lu_fdatasync(Arg path) {
#ifdef __APPLE__
    // Darwin provides the stronger fsync operation for data-only requests.
    return sync_path(path, fsync);
#else
    return sync_path(path, fdatasync);
#endif
}

extern "C" Result lu_fsync(Arg path) {
    return sync_path(path, fsync);
}
