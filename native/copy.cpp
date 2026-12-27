// SPDX-License-Identifier: Apache-2.0
#include "posix.hpp"
#include "fd.hpp"
#ifdef __linux__
#include <linux/fs.h>
#include <sys/ioctl.h>
#endif

// cp passes raw readlink bytes with a trailing NUL, including non-UTF-8 targets.
extern "C" Result lu_cp_symlink(Arg target, Arg path) noexcept {
    auto len = lean_sarray_size(target);
    auto bytes = reinterpret_cast<const char*>(lean_sarray_cptr(target));
    if (!len || bytes[len - 1]) return failure("unterminated link target");
    if (!symlink(bytes, lean_string_cstr(path))) return lean_io_result_mk_ok(lean_box(1));
    return errno == EEXIST ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
}

// A dangling or looping source symlink can still be moved.
extern "C" Result lu_mv_same_file(Arg src, Arg dst, uint8_t follow) noexcept {
    struct stat from, to;
    auto name = lean_string_cstr(src);
    if (follow ? stat(name, &from) : lstat(name, &from)) {
        if (follow && (errno == ENOENT || errno == ENOTDIR || errno == ELOOP))
            return lean_io_result_mk_ok(lean_box(0));
        return sys_error();
    }
    if (lstat(lean_string_cstr(dst), &to)) return sys_error();
    return lean_io_result_mk_ok(lean_box(from.st_dev == to.st_dev && from.st_ino == to.st_ino));
}

static Result opened(int fd) noexcept {
    return fd < 0 ? sys_error() : lean_io_result_mk_ok(lean_box_uint32(fd));
}

extern "C" Result lu_cp_input(Arg path, uint8_t nonblock) noexcept {
    int flags = O_RDONLY | O_CLOEXEC;
    if (nonblock) flags |= O_NONBLOCK | O_NOCTTY;
    return opened(open(lean_string_cstr(path), flags));
}

extern "C" Result lu_cp_directory(Arg path, uint8_t follow) noexcept {
    int flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC;
    if (!follow) flags |= O_NOFOLLOW;
    return opened(open(lean_string_cstr(path), flags));
}

// Never create a dangling link's referent or truncate before comparing open files.
extern "C" Result lu_cp_existing(Arg path) noexcept {
    return opened(open(lean_string_cstr(path), O_WRONLY | O_APPEND | O_CLOEXEC));
}

extern "C" Result lu_cp_create(Arg path) noexcept {
    int fd = open(lean_string_cstr(path), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (fd < 0) return errno == EEXIST ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
    auto some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, lean_box_uint32(fd));
    return lean_io_result_mk_ok(some);
}

extern "C" Result lu_cp_truncate(uint32_t fd) noexcept {
    return ftruncate(fd, 0) ? sys_error() : done();
}

extern "C" Result lu_cp_read(uint32_t fd) noexcept {
    constexpr size_t capacity = 65536;
    auto chunk = lean_alloc_sarray(1, 0, capacity);
    ssize_t n;
    do {
        n = read(fd, lean_sarray_cptr(chunk), capacity);
    } while (n < 0 && errno == EINTR);
    if (n < 0) {
        auto error = sys_error();
        lean_dec(chunk);
        return error;
    }
    lean_sarray_set_size(chunk, static_cast<size_t>(n));
    return lean_io_result_mk_ok(chunk);
}

extern "C" Result lu_cp_write(uint32_t fd, Arg bytes) noexcept {
    auto status = lutils::write_all({static_cast<int>(fd)},
        {lean_sarray_cptr(bytes), lean_sarray_size(bytes)});
    return status ? done() : failure(strerror(status.error().code));
}

extern "C" Result lu_cp_clone(uint32_t input, uint32_t output) noexcept {
#ifdef FICLONE
    if (!ioctl(output, FICLONE, static_cast<int>(input)))
        return lean_io_result_mk_ok(lean_box(1));
#else
    (void)input;
    (void)output;
#endif
    return lean_io_result_mk_ok(lean_box(0));
}

extern "C" Result lu_cp_mode(uint32_t fd, uint32_t mode) noexcept {
    return fchmod(fd, mode) ? sys_error() : done();
}

// Metadata targets are UInt32 ⊕ String: an open fd or a symlink itself.
extern "C" Result lu_cp_owner(Arg target, uint32_t uid, uint32_t gid) noexcept {
    auto arg = lean_ctor_get(target, 0);
    int rc = lean_obj_tag(target) ? lchown(lean_string_cstr(arg), uid, gid)
                                  : fchown(lean_unbox_uint32(arg), uid, gid);
    return rc && errno != EPERM ? sys_error() : done();
}

extern "C" Result lu_cp_times(Arg target, uint64_t at, uint32_t an, uint64_t mt, uint32_t mn) noexcept {
    timespec times[2] = {{static_cast<time_t>(at), static_cast<long>(an)},
                         {static_cast<time_t>(mt), static_cast<long>(mn)}};
    auto arg = lean_ctor_get(target, 0);
    int rc = lean_obj_tag(target) ? utimensat(AT_FDCWD, lean_string_cstr(arg), times, AT_SYMLINK_NOFOLLOW)
                                  : futimens(lean_unbox_uint32(arg), times);
    return rc ? sys_error() : done();
}
