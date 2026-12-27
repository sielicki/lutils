// SPDX-License-Identifier: Apache-2.0
#pragma once

#include <cerrno>
#include <cstdint>
#include <expected>
#include <span>
#include <unistd.h>
#include <utility>

namespace lutils {

struct Error {
    int code;
};

template<class T>
using Result = std::expected<T, Error>;

inline auto failure(int code = errno) noexcept {
    return std::unexpected(Error{code});
}

// A borrow is valid only while the descriptor's owner remains alive.
struct BorrowedFd {
    int value;
};

class OwnedFd {
    int fd;
    explicit OwnedFd(int value) noexcept : fd(value) {}

    void discard() noexcept {
        int saved = errno;
        if (fd >= 0) ::close(fd);
        errno = saved;
    }

public:
    // Consume the return value of a descriptor-producing syscall immediately.
    [[nodiscard]] static Result<OwnedFd> adopt(int value) noexcept {
        if (value < 0) return failure();
        return OwnedFd(value);
    }

    OwnedFd(const OwnedFd&) = delete;
    OwnedFd& operator=(const OwnedFd&) = delete;
    OwnedFd(OwnedFd&& other) noexcept : fd(std::exchange(other.fd, -1)) {}
    OwnedFd& operator=(OwnedFd&& other) noexcept {
        if (this != &other) {
            discard();
            fd = std::exchange(other.fd, -1);
        }
        return *this;
    }
    ~OwnedFd() { discard(); }

    [[nodiscard]] BorrowedFd borrow() const & noexcept { return {fd}; }
    BorrowedFd borrow() const && = delete;

    // Surface write-back failures, including on the final close. Never retry
    // close on an fd number that the kernel may already have reassigned.
    [[nodiscard]] Result<void> close() noexcept {
        if (fd < 0) return failure(EBADF);
        if (::close(std::exchange(fd, -1)) < 0) return failure();
        return {};
    }
};

[[nodiscard]] inline Result<void> write_all(
    BorrowedFd output, std::span<const std::uint8_t> bytes) noexcept {
    while (!bytes.empty()) {
        auto n = ::write(output.value, bytes.data(), bytes.size());
        if (n < 0) {
            if (errno == EINTR) continue;
            return failure();
        }
        if (!n) return failure(EIO);
        bytes = bytes.subspan(static_cast<std::size_t>(n));
    }
    return {};
}

} // namespace lutils
