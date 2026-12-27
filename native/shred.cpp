// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

static bool single_file(const struct stat &st) noexcept {
    return S_ISREG(st.st_mode) && st.st_nlink == 1;
}

// Reject special files before opening and verify the descriptor before handing it to Lean.
extern "C" Result lu_shred_open(Arg path) noexcept {
    const char *name = lean_string_cstr(path);
    struct stat before, st;
    if (lstat(name, &before)) return sys_error();
    if (!single_file(before)) return failure("requires a regular file with one link");
    int fd = open(name, O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY | O_CLOEXEC);
    if (fd < 0) return sys_error();
    Result error;
    if (fstat(fd, &st)) error = sys_error();
    else if (!single_file(st) || st.st_dev != before.st_dev || st.st_ino != before.st_ino ||
             st.st_size != before.st_size || st.st_size < 0)
        error = failure("file changed while opening");
    else {
        auto sizes = lean_alloc_ctor(0, 2, 0);
        lean_ctor_set(sizes, 0, lean_uint64_to_nat(st.st_size));
        lean_ctor_set(sizes, 1, lean_int64_to_int(st.st_blksize));
        auto pair = lean_alloc_ctor(0, 2, 0);
        lean_ctor_set(pair, 0, lean_box_uint32(fd));
        lean_ctor_set(pair, 1, sizes);
        return lean_io_result_mk_ok(pair);
    }
    close(fd);
    return error;
}

// Recheck immediately before every write, including interrupted attempts.
extern "C" Result lu_shred_write(uint32_t fd, uint64_t expected, uint64_t position,
                                 Arg bytes, size_t skip) noexcept {
    const size_t len = lean_sarray_size(bytes);
    if (skip >= len) return failure("short write");
    for (;;) {
        struct stat st;
        if (fstat(fd, &st)) return sys_error();
        if (st.st_nlink != 1 || static_cast<uint64_t>(st.st_size) != expected)
            return failure("file changed during overwrite");
        auto n = pwrite(fd, lean_sarray_cptr(bytes) + skip, len - skip, position);
        if (n >= 0) return lean_io_result_mk_ok(lean_uint64_to_nat(n));
        if (errno != EINTR) return sys_error();
    }
}

extern "C" Result lu_shred_sync(uint32_t fd) noexcept { return fsync(fd) ? sys_error() : done(); }
extern "C" Result lu_shred_close(uint32_t fd) noexcept { return close(fd) ? sys_error() : done(); }
