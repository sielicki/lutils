// SPDX-License-Identifier: Apache-2.0
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "../ffi.hpp"
#include <fcntl.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/stat.h>

// Std.Async.UDP creates its own sockets. An inetd service must consume a
// datagram from an already bound descriptor. Leave the wire bytes intact.
extern "C" lean_obj_res lu_tftpd_receive() noexcept {
    sockaddr_storage peer {};
    socklen_t length = sizeof(peer);
    constexpr std::size_t datagramCapacity = 1u << 16;
    auto bytes = lean_alloc_sarray(1, 0, datagramCapacity);
    ssize_t n;
    do {
        n = ::recvfrom(STDIN_FILENO, lean_sarray_cptr(bytes), datagramCapacity, 0,
                       reinterpret_cast<sockaddr*>(&peer), &length);
    } while (n < 0 && errno == EINTR);
    if (n < 0) {
        const auto code = errno;
        lean_dec(bytes);
        return lutils::io_error(code);
    }
    lean_sarray_set_size(bytes, static_cast<std::size_t>(n));
    auto datagram = [bytes](const auto& addr, std::uint16_t port) {
        auto ip = lean_alloc_sarray(1, sizeof(addr), sizeof(addr));
        std::memcpy(lean_sarray_cptr(ip), &addr, sizeof(addr));
        auto result = lean_alloc_ctor(0, 3, 0);
        lean_ctor_set(result, 0, bytes);
        lean_ctor_set(result, 1, ip);
        lean_ctor_set(result, 2, lean_unsigned_to_nat(ntohs(port)));
        return lean_io_result_mk_ok(result);
    };
    if (peer.ss_family == AF_INET && length >= sizeof(sockaddr_in)) {
        sockaddr_in addr {};
        std::memcpy(&addr, &peer, sizeof(addr));
        return datagram(addr.sin_addr, addr.sin_port);
    }
    if (peer.ss_family == AF_INET6 && length >= sizeof(sockaddr_in6)) {
        sockaddr_in6 addr {};
        std::memcpy(&addr, &peer, sizeof(addr));
        return datagram(addr.sin6_addr, addr.sin6_port);
    }
    lean_dec(bytes);
    return lutils::io_error(EAFNOSUPPORT);
}

// Walk only one validated component per call. O_NOFOLLOW applies at each
// step. The Lean caller brackets every descriptor, including failed walks.
extern "C" lean_obj_res lu_tftpd_openat(std::uint32_t parent, b_lean_obj_arg name,
                                      std::uint8_t directory, std::uint8_t create) noexcept {
    int flags = O_CLOEXEC | O_NOFOLLOW;
    if (directory) flags |= O_RDONLY | O_DIRECTORY;
    else if (create) flags |= O_WRONLY | O_CREAT | O_EXCL;
    else flags |= O_RDONLY | O_NONBLOCK | O_NOCTTY;
    constexpr mode_t ownerReadWrite = S_IRUSR | S_IWUSR;
    const int fd = ::openat(static_cast<int>(parent), lean_string_cstr(name), flags, ownerReadWrite);
    if (fd < 0) {
        const int code = errno;
        auto error = lean_alloc_ctor(0, 1, 0); // Except.error OpenFailure
        lean_ctor_set(error, 0, lean_box(code == ENOENT ? 0 : code == EEXIST ? 1 : 2));
        return lean_io_result_mk_ok(error);
    }
    auto result = lean_alloc_ctor(1, 1, 0); // Except.ok UInt32
    lean_ctor_set(result, 0, lean_box_uint32(static_cast<std::uint32_t>(fd)));
    return lean_io_result_mk_ok(result);
}
