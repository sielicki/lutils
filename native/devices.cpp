// SPDX-License-Identifier: Apache-2.0
#include "posix.hpp"
#include "fd.hpp"
#include <iterator>
#include <sys/ioctl.h>
#include <termios.h>

#ifdef __linux__
#include <linux/fs.h>
#include <sys/mount.h>

// Distinguish ioctl errors from open errors without embedding command text.
static Result ioctl_error(int code = errno) noexcept {
    return lean_io_result_mk_error(
        lean_mk_io_error_other_error(code, lean_mk_string(strerror(code))));
}
#endif

extern "C" Result lu_blockdev(uint8_t request, uint8_t allow_image, Arg path) noexcept {
#ifdef __linux__
    auto file = lutils::OwnedFd::adopt(open(lean_string_cstr(path), O_RDONLY | O_NONBLOCK));
    if (!file) return failure(strerror(file.error().code));
    int fd = file->borrow().value;
    // Constructor order of Blockdev.Ioctl. Only read-only ioctls are exposed.
    enum { byteCount, sectorSize, readOnly };
    if (request == byteCount) {
        unsigned long long bytes = 0;
        if (ioctl(fd, BLKGETSIZE64, &bytes)) {
            int code = errno;
            struct stat st {};
            if (!allow_image || fstat(fd, &st) || !S_ISREG(st.st_mode))
                return ioctl_error(code);
            bytes = st.st_size;
        }
        return lean_io_result_mk_ok(lean_box_uint64(bytes));
    }
    if (request != sectorSize && request != readOnly) return ioctl_error(EINVAL);
    int value = 0;
    if (ioctl(fd, request == readOnly ? BLKROGET : BLKSSZGET, &value)) return ioctl_error();
    return lean_io_result_mk_ok(lean_box_uint64(value));
#else
    return failure(strerror(ENOTSUP));
#endif
}

extern "C" Result lu_fsfreeze(Arg path, uint8_t freeze) noexcept {
#ifdef __linux__
    auto dir = lutils::OwnedFd::adopt(open(lean_string_cstr(path), O_RDONLY | O_DIRECTORY | O_NOFOLLOW));
    if (!dir) return failure(strerror(dir.error().code));
    if (ioctl(dir->borrow().value, freeze ? FIFREEZE : FITHAW, 0)) return ioctl_error();
    return done();
#else
    return failure(strerror(ENOTSUP));
#endif
}

extern "C" Result lu_umount(Arg path) noexcept {
#ifdef __linux__
    return umount(lean_string_cstr(path)) ? sys_error() : done();
#else
    return failure(strerror(ENOTSUP));
#endif
}

// Mesg.Stream tags are the POSIX standard descriptors.
extern "C" Result lu_tty_mode(uint8_t fd) noexcept {
    if (!isatty(fd)) return lean_io_result_mk_ok(lean_box(0));
    struct stat st {};
    if (fstat(fd, &st)) return sys_error();
    auto some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, lean_uint64_to_nat(st.st_mode));
    return lean_io_result_mk_ok(some);
}

extern "C" Result lu_tty_chmod(uint8_t fd, uint32_t mode) noexcept {
    return fchmod(fd, mode) ? sys_error() : done();
}

extern "C" Result lu_tty_size() noexcept {
    struct winsize ws {};
    if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws)) return sys_error();
    auto pair = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(pair, 0, lean_uint64_to_nat(ws.ws_row));
    lean_ctor_set(pair, 1, lean_uint64_to_nat(ws.ws_col));
    return lean_io_result_mk_ok(pair);
}

// Translate Terminal.Flag tags to the host's termios fields and masks.
struct Flag {
    tcflag_t termios::*field;
    tcflag_t mask;
};
static constexpr Flag flags[] = {
    {&termios::c_lflag, ECHO},   {&termios::c_lflag, ECHOE},  {&termios::c_lflag, ECHOK},
    {&termios::c_lflag, ICANON}, {&termios::c_lflag, IEXTEN}, {&termios::c_lflag, ISIG},
    {&termios::c_lflag, ECHONL}, {&termios::c_lflag, NOFLSH}, {&termios::c_lflag, TOSTOP},
    {&termios::c_iflag, IGNBRK}, {&termios::c_iflag, IGNCR},  {&termios::c_iflag, INLCR},
    {&termios::c_iflag, ISTRIP}, {&termios::c_iflag, IXOFF},  {&termios::c_iflag, PARMRK},
    {&termios::c_iflag, BRKINT}, {&termios::c_iflag, ICRNL},  {&termios::c_iflag, IXON},
    {&termios::c_oflag, OPOST},  {&termios::c_oflag, ONLCR},
};

extern "C" Result lu_tty_flags() noexcept {
    termios t {};
    if (tcgetattr(STDIN_FILENO, &t)) return sys_error();
    auto enabled = lean_mk_empty_array();
    for (size_t i = 0; i < std::size(flags); ++i)
        if ((t.*flags[i].field) & flags[i].mask)
            enabled = lean_array_push(enabled, lean_box(i));
    return lean_io_result_mk_ok(enabled);
}

extern "C" Result lu_tty_set(Arg enable, Arg disable) noexcept {
    termios t {};
    if (tcgetattr(STDIN_FILENO, &t)) return sys_error();
    for (bool set : {true, false}) {
        Arg changes = set ? enable : disable;
        for (size_t i = 0; i < lean_array_size(changes); ++i) {
            auto index = lean_unbox(lean_array_get_core(changes, i));
            if (index >= std::size(flags)) return failure(strerror(EINVAL));
            auto [field, mask] = flags[index];
            if (set) t.*field |= mask;
            else t.*field &= ~mask;
        }
    }
    return tcsetattr(STDIN_FILENO, TCSANOW, &t) ? sys_error() : done();
}
