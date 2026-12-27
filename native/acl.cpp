// SPDX-License-Identifier: Apache-2.0
#include "ffi.hpp"

#include <fcntl.h>
#include <grp.h>
#include <pwd.h>
#include <sys/stat.h>
#ifdef __linux__
#include <sys/xattr.h>
#endif

using namespace lutils;

// The three scalar fields match Acl.FileInfo.
extern "C" lean_obj_res lu_acl_stat(b_lean_obj_arg path) noexcept {
    struct stat st;
    if (::stat(lean_string_cstr(path), &st)) return io_error();
    auto info = lean_alloc_ctor(0, 0, 12);
    lean_ctor_set_uint32(info, 0, st.st_mode);
    lean_ctor_set_uint32(info, 4, st.st_uid);
    lean_ctor_set_uint32(info, 8, st.st_gid);
    return lean_io_result_mk_ok(info);
}

extern "C" lean_obj_res lu_acl_name(uint8_t group, uint32_t id) noexcept {
    const char* name = nullptr;
    if (group) {
        if (auto g = ::getgrgid(id)) name = g->gr_name;
    } else {
        if (auto u = ::getpwuid(id)) name = u->pw_name;
    }
    return lean_io_result_mk_ok(lean_mk_string(name ? name : ""));
}

extern "C" lean_obj_res lu_acl_id(uint8_t group, b_lean_obj_arg name) noexcept {
    auto key = lean_string_cstr(name);
    if (group) {
        if (auto g = ::getgrnam(key)) return lean_io_result_mk_ok(lean_box_uint32(g->gr_gid));
    } else {
        if (auto u = ::getpwnam(key)) return lean_io_result_mk_ok(lean_box_uint32(u->pw_uid));
    }
    return io_error(EINVAL);
}

extern "C" lean_obj_res lu_acl_pin(b_lean_obj_arg path) noexcept {
#ifdef __linux__
    int fd = ::open(lean_string_cstr(path), O_PATH | O_CLOEXEC);
    if (fd < 0) return io_error();
    return lean_io_result_mk_ok(lean_box_uint32(fd));
#else
    return io_error(ENOTSUP);
#endif
}

extern "C" lean_obj_res lu_acl_unpin(uint32_t fd) noexcept {
    ::close(fd);
    return io_done();
}

extern "C" lean_obj_res lu_acl_getxattr(b_lean_obj_arg path, b_lean_obj_arg key) noexcept {
#ifdef __linux__
    constexpr size_t capacity = 64 * 1024; // Linux XATTR_SIZE_MAX
    auto bytes = lean_alloc_sarray(1, 0, capacity);
    auto n = ::getxattr(lean_string_cstr(path), lean_string_cstr(key),
                        lean_sarray_cptr(bytes), capacity);
    if (n < 0) {
        int code = errno;
        lean_dec(bytes);
        if (code == ENODATA || code == ENOTSUP) return lean_io_result_mk_ok(lean_box(0));
        return io_error(code);
    }
    lean_sarray_set_size(bytes, static_cast<size_t>(n));
    auto some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, bytes);
    return lean_io_result_mk_ok(some);
#else
    return io_error(ENOTSUP);
#endif
}

extern "C" lean_obj_res lu_acl_setxattr(
    b_lean_obj_arg path, b_lean_obj_arg key, b_lean_obj_arg bytes) noexcept {
#ifdef __linux__
    if (::setxattr(lean_string_cstr(path), lean_string_cstr(key),
                   lean_sarray_cptr(bytes), lean_sarray_size(bytes), 0)) return io_error();
    return io_done();
#else
    return io_error(ENOTSUP);
#endif
}
