// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#ifdef __linux__
#include <fcntl.h>
#include <linux/fs.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#endif

extern "C" lean_obj_res lu_inode_flags(b_lean_obj_arg path) noexcept {
    using namespace lutils;
#ifdef __linux__
    auto file = OwnedFd::adopt(::open(lean_string_cstr(path),
        O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOCTTY | O_NOFOLLOW));
    if (!file) return io_error(file.error().code);
    auto fd = file->borrow();
    struct stat info {};
    if (::fstat(fd.value, &info)) return io_error();
    if (!S_ISREG(info.st_mode) && !S_ISDIR(info.st_mode)) return io_error(EINVAL);
    int flags = 0;
    if (::ioctl(fd.value, FS_IOC_GETFLAGS, &flags) < 0) return io_error();
    return lean_io_result_mk_ok(lean_box_uint32(static_cast<uint32_t>(flags)));
#else
    return io_error(ENOTSUP);
#endif
}
