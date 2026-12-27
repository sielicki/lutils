// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#ifdef __linux__
#include <cstdio>
#include <fcntl.h>
#include <limits.h>
#include <linux/kd.h>
#include <sys/ioctl.h>
#endif

extern "C" lean_obj_res lu_keyboard_mode(b_lean_obj_arg tty) noexcept {
#ifdef __linux__
    auto path = lean_string_cstr(tty);
    auto file = lutils::OwnedFd::adopt(::open(path, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC));
    if (!file) {
        char message[PATH_MAX + 256];
        std::snprintf(message, sizeof(message), "can't open '%s': %s",
                      path, std::strerror(file.error().code));
        return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
    }
    int mode = 0;
    if (::ioctl(file->borrow().value, KDGKBMODE, &mode) < 0) {
        char message[256];
        std::snprintf(message, sizeof(message), "KDGKBMODE: %s", std::strerror(errno));
        return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
    }
    return lean_io_result_mk_ok(lean_box_uint32(static_cast<uint32_t>(mode)));
#else
    return lutils::io_error(ENOTSUP);
#endif
}
