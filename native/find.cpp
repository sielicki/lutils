// SPDX-License-Identifier: Apache-2.0
#include "posix.hpp"
#ifdef __linux__
#include <sys/sysmacros.h>
#endif

extern "C" Result lu_find_access(Arg path, uint8_t mode) noexcept {
    return lean_io_result_mk_ok(lean_box(access(lean_string_cstr(path), mode) == 0));
}

// FileStat.Snapshot contains the ten boxed FileStat fields as its first
// member, followed by three boxed timestamp components from the same call.
static Result snapshot(const struct stat& st) noexcept {
#ifdef __APPLE__
    const auto at = st.st_atimespec, mt = st.st_mtimespec;
#else
    const auto at = st.st_atim, mt = st.st_mtim;
#endif
    auto fields = lean_alloc_ctor(0, 10, 0);
    lean_ctor_set(fields, 0, lean_uint64_to_nat(st.st_dev));
    lean_ctor_set(fields, 1, lean_uint64_to_nat(st.st_ino));
    lean_ctor_set(fields, 2, lean_uint64_to_nat(st.st_mode));
    lean_ctor_set(fields, 3, lean_uint64_to_nat(st.st_nlink));
    lean_ctor_set(fields, 4, lean_uint64_to_nat(st.st_uid));
    lean_ctor_set(fields, 5, lean_uint64_to_nat(st.st_gid));
    lean_ctor_set(fields, 6, lean_int64_to_int(st.st_size));
    lean_ctor_set(fields, 7, lean_uint64_to_nat(st.st_blocks));
    lean_ctor_set(fields, 8, lean_int64_to_int(mt.tv_sec));
#ifdef __linux__
    auto pair = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(pair, 0, lean_uint64_to_nat(major(st.st_rdev)));
    lean_ctor_set(pair, 1, lean_uint64_to_nat(minor(st.st_rdev)));
    auto some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, pair);
    lean_ctor_set(fields, 9, some);
#else
    lean_ctor_set(fields, 9, lean_box(0));
#endif
    auto result = lean_alloc_ctor(0, 4, 0);
    lean_ctor_set(result, 0, fields);
    lean_ctor_set(result, 1, lean_int64_to_int(at.tv_sec));
    lean_ctor_set(result, 2, lean_uint64_to_nat(at.tv_nsec));
    lean_ctor_set(result, 3, lean_uint64_to_nat(mt.tv_nsec));
    return lean_io_result_mk_ok(result);
}

extern "C" Result lu_file_stat(Arg path, uint8_t follow) noexcept {
    struct stat st;
    const char *name = lean_string_cstr(path);
    if (follow ? stat(name, &st) : lstat(name, &st)) return sys_error();
    return snapshot(st);
}

extern "C" Result lu_file_fstat(uint32_t fd) noexcept {
    struct stat st;
    return fstat(fd, &st) ? sys_error() : snapshot(st);
}
