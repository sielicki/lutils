// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

// Reject special files before opening, then verify the opened inode before
// returning (fd, size, block size). No later operation looks the pathname up again.
Result lu_shred_open(Arg path) {
    const char *name = lean_string_cstr(path);
    struct stat before, st;
    if (lstat(name, &before)) return sys_error();
    if (!S_ISREG(before.st_mode) || before.st_nlink != 1)
        return failure("requires a regular file with one link");
    int fd = open(name, O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY | O_CLOEXEC);
    if (fd < 0) return sys_error();
    if (fstat(fd, &st)) {
        Result error = sys_error();
        close(fd);
        return error;
    }
    if (!S_ISREG(st.st_mode) || st.st_nlink != 1 || st.st_dev != before.st_dev ||
        st.st_ino != before.st_ino || st.st_size != before.st_size || st.st_size < 0) {
        close(fd);
        return failure("file changed while opening");
    }
    lean_object *sizes = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(sizes, 0, lean_box_uint64(st.st_size));
    lean_ctor_set(sizes, 1, lean_box_uint64(st.st_blksize > 0 ? st.st_blksize : 512));
    lean_object *pair = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(pair, 0, lean_box_uint32(fd));
    lean_ctor_set(pair, 1, sizes);
    return lean_io_result_mk_ok(pair);
}

Result lu_shred_write(uint32_t fd, uint64_t initial_size, uint64_t offset, Arg bytes) {
    size_t len = lean_sarray_size(bytes);
    for (size_t i = 0; i < len;) {
        struct stat st;
        if (fstat(fd, &st)) return sys_error();
        // Only allow growth from bytes already written in this pass, including short writes.
        uint64_t position = offset + i;
        uint64_t expected = position > initial_size ? position : initial_size;
        if (st.st_nlink != 1 || (uint64_t)st.st_size != expected)
            return failure("file changed during overwrite");
        ssize_t n = pwrite(fd, lean_sarray_cptr(bytes) + i, len - i, position);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) return sys_error();
        if (!n) return failure("short write");
        i += n;
    }
    return done();
}

Result lu_shred_sync(uint32_t fd) { return fsync(fd) ? sys_error() : done(); }
Result lu_shred_close(uint32_t fd) { return close(fd) ? sys_error() : done(); }
