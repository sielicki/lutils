// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#ifdef __linux__
#include <sys/xattr.h>
#endif

extern "C" lean_obj_res lu_getfattr(
    b_lean_obj_arg path, b_lean_obj_arg name, uint8_t no_follow) noexcept {
    using namespace lutils;
#ifdef __linux__
    // Linux limits both a value and the complete list of names to 64 KiB.
    constexpr size_t capacity = 64 * 1024;
    auto bytes = lean_alloc_sarray(1, 0, capacity);
    auto data = reinterpret_cast<char*>(lean_sarray_cptr(bytes));
    auto file = lean_string_cstr(path);
    ssize_t size;
    if (lean_is_scalar(name)) {
        size = no_follow ? ::llistxattr(file, data, capacity) : ::listxattr(file, data, capacity);
    } else {
        auto key = lean_string_cstr(lean_ctor_get(name, 0));
        size = no_follow ? ::lgetxattr(file, key, data, capacity) : ::getxattr(file, key, data, capacity);
    }
    if (size < 0) {
        int code = errno;
        lean_dec(bytes);
        return io_error(code);
    }
    lean_sarray_set_size(bytes, static_cast<size_t>(size));
    return lean_io_result_mk_ok(bytes);
#else
    return io_error(ENOTSUP);
#endif
}
