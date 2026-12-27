// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#ifdef __linux__
#include <sys/xattr.h>
#endif

extern "C" lean_obj_res lu_setfattr(
    b_lean_obj_arg path, b_lean_obj_arg name, b_lean_obj_arg value, uint8_t no_follow) noexcept {
    using namespace lutils;
#ifdef __linux__
    auto file = lean_string_cstr(path);
    auto key = lean_string_cstr(name);
    int status;
    if (lean_is_scalar(value)) {
        status = no_follow ? ::lremovexattr(file, key) : ::removexattr(file, key);
    } else {
        auto text = lean_ctor_get(value, 0);
        auto data = lean_string_cstr(text);
        size_t size = lean_string_size(text) - 1;
        status = no_follow ? ::lsetxattr(file, key, data, size, 0) : ::setxattr(file, key, data, size, 0);
    }
    if (status) return io_error();
    return io_done();
#else
    return io_error(ENOTSUP);
#endif
}
