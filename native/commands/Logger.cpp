// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#include <sys/socket.h>
#include <sys/un.h>

extern "C" lean_obj_res lu_log_datagram(b_lean_obj_arg path, b_lean_obj_arg data) noexcept {
    sockaddr_un address{};
    address.sun_family = AF_UNIX;
    const char* name = lean_string_cstr(path);
    const auto len = std::strlen(name);
    if (!len) return lutils::io_error(EINVAL);
    if (len >= sizeof(address.sun_path)) return lutils::io_error(ENAMETOOLONG);
    std::memcpy(address.sun_path, name, len + 1);
    auto socket = lutils::OwnedFd::adopt(::socket(AF_UNIX, SOCK_DGRAM, 0));
    if (!socket) return lutils::io_error(socket.error().code);
    const auto size = lean_sarray_size(data);
    ssize_t sent;
    do {
        sent = ::sendto(socket->borrow().value, lean_sarray_cptr(data), size, MSG_DONTWAIT,
                        reinterpret_cast<const sockaddr*>(&address), sizeof(address));
    } while (sent < 0 && errno == EINTR);
    if (sent < 0) return lutils::io_error();
    if (static_cast<std::size_t>(sent) != size) return lutils::io_error(EIO);
    return lutils::io_done();
}
