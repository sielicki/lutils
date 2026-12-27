// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#ifdef __linux__
#include <fcntl.h>
#include <linux/kd.h>
#include <sys/ioctl.h>

extern "C" lean_obj_res lu_keyboard_error(lean_obj_arg, uint8_t, lean_obj_arg) noexcept;
#endif

extern "C" lean_obj_res lu_keyboard_mode(b_lean_obj_arg tty) noexcept {
#ifdef __linux__
    auto path = lean_string_cstr(tty);
    auto file = lutils::OwnedFd::adopt(::open(path, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC));
    int mode = 0;
    if (file && ::ioctl(file->borrow().value, KDGKBMODE, &mode) >= 0)
        return lean_io_result_mk_ok(lean_box_uint32(static_cast<uint32_t>(mode)));

    auto reason = lean_mk_string(std::strerror(file ? errno : file.error().code));
    lean_inc(tty); // The exported Lean function consumes both strings.
    auto message = lu_keyboard_error(tty, file.has_value(), reason);
    return lean_io_result_mk_error(lean_mk_io_user_error(message));
#else
    return lutils::io_error(ENOTSUP);
#endif
}
