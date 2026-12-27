// SPDX-License-Identifier: Apache-2.0
#include "ffi.hpp"
#ifdef __linux__
#include <fcntl.h>
#include <sys/xattr.h>
#endif

using namespace lutils;

extern "C" lean_obj_res lu_acl_pin(b_lean_obj_arg path) noexcept {
#ifdef __linux__
    int fd = ::open(lean_string_cstr(path), O_PATH | O_CLOEXEC);
    if (fd < 0) return io_error();
    return lean_io_result_mk_ok(lean_box_uint32(fd));
#else
    return io_error(ENOTSUP);
#endif
}

static lean_obj_res unavailable(int code) noexcept {
    auto missing = lean_alloc_ctor(0, 1, 0); // Except.error
    lean_ctor_set(missing, 0, lean_mk_string(std::strerror(code)));
    return lean_io_result_mk_ok(missing);
}

#ifdef __linux__
template<class Read>
static lean_obj_res read_attribute(Read read) noexcept {
    // Linux limits both a value and the complete list of names to 64 KiB.
    constexpr size_t capacity = 64 * 1024;
    auto bytes = lean_alloc_sarray(1, 0, capacity);
    auto data = reinterpret_cast<char*>(lean_sarray_cptr(bytes));
    auto size = read(data, capacity);
    if (size < 0) {
        int code = errno;
        lean_dec(bytes);
        return code == ENODATA || code == ENOTSUP ? unavailable(code) : io_error(code);
    }
    lean_sarray_set_size(bytes, static_cast<size_t>(size));
    auto value = lean_alloc_ctor(1, 1, 0); // Except.ok
    lean_ctor_set(value, 0, bytes);
    return lean_io_result_mk_ok(value);
}

// Attribute names from flistxattr need not be UTF-8.
static const char* raw_key(b_lean_obj_arg name) noexcept {
    auto size = lean_sarray_size(name);
    auto key = reinterpret_cast<const char*>(lean_sarray_cptr(name));
    return size && std::memchr(key, 0, size) == key + size - 1 ? key : nullptr;
}
#endif

extern "C" lean_obj_res lu_xattr_read(
    b_lean_obj_arg path, b_lean_obj_arg name, uint8_t no_follow) noexcept {
#ifdef __linux__
    auto file = lean_string_cstr(path);
    return read_attribute([=](char* data, size_t size) {
        if (lean_is_scalar(name))
            return no_follow ? ::llistxattr(file, data, size) : ::listxattr(file, data, size);
        auto key = lean_string_cstr(lean_ctor_get(name, 0));
        return no_follow ? ::lgetxattr(file, key, data, size) : ::getxattr(file, key, data, size);
    });
#else
    return io_error(ENOTSUP);
#endif
}

extern "C" lean_obj_res lu_xattr_read_fd(uint32_t fd, b_lean_obj_arg name) noexcept {
#ifdef __linux__
    if (lean_is_scalar(name))
        return read_attribute([=](char* buf, size_t n) { return ::flistxattr(fd, buf, n); });
    auto key = raw_key(lean_ctor_get(name, 0));
    if (!key) return io_error(EINVAL);
    return read_attribute([=](char* buf, size_t n) { return ::fgetxattr(fd, key, buf, n); });
#else
    return unavailable(ENOTSUP);
#endif
}

extern "C" lean_obj_res lu_xattr_write_fd(
    uint32_t fd, b_lean_obj_arg name, b_lean_obj_arg value) noexcept {
#ifdef __linux__
    auto key = raw_key(name);
    if (!key) return io_error(EINVAL);
    if (lean_is_scalar(value)) {
        if (::fremovexattr(fd, key) && errno != ENODATA)
            return errno == ENOTSUP ? unavailable(errno) : io_error();
    } else {
        auto bytes = lean_ctor_get(value, 0);
        if (::fsetxattr(fd, key, lean_sarray_cptr(bytes), lean_sarray_size(bytes), 0))
            return errno == ENOTSUP ? unavailable(errno) : io_error();
    }
    auto ok = lean_alloc_ctor(1, 1, 0); // Except.ok ()
    lean_ctor_set(ok, 0, lean_box(0));
    return lean_io_result_mk_ok(ok);
#else
    return unavailable(ENOTSUP);
#endif
}

extern "C" lean_obj_res lu_xattr_write(
    b_lean_obj_arg path, b_lean_obj_arg name, b_lean_obj_arg value, uint8_t no_follow) noexcept {
#ifdef __linux__
    auto file = lean_string_cstr(path);
    auto key = lean_string_cstr(name);
    int status;
    if (lean_is_scalar(value)) {
        status = no_follow ? ::lremovexattr(file, key) : ::removexattr(file, key);
    } else {
        auto bytes = lean_ctor_get(value, 0);
        auto data = lean_sarray_cptr(bytes);
        auto size = lean_sarray_size(bytes);
        status = no_follow ? ::lsetxattr(file, key, data, size, 0) : ::setxattr(file, key, data, size, 0);
    }
    if (status) return io_error();
    return io_done();
#else
    return io_error(ENOTSUP);
#endif
}
