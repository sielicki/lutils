// SPDX-License-Identifier: Apache-2.0
#pragma once

#include "fd.hpp"
#include <fcntl.h>
#include <limits>
#include <string_view>
#include <sys/stat.h>

namespace lutils::tar {

enum class Operation : std::uint8_t { file, hard_link, symlink, directory, finish_directory };
struct FileMode { std::uint32_t bits; };
struct Modified { std::uint64_t seconds; bool restore = true; };

struct Parent {
    OwnedFd directory;
    const char *leaf;
};

// Borrow NUL-terminated components for this call. O_NOFOLLOW at the leaf
// alone would still allow a symlink in a parent to redirect extraction.
[[nodiscard]] inline Result<Parent> parent_of(const auto &parts, bool create) noexcept {
    constexpr int flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC;
    auto dir = OwnedFd::adopt(::open(".", flags));
    if (!dir) return failure(dir.error().code);
    for (std::size_t i = 0; i < parts.size(); ++i) {
        std::string_view part = parts[i];
        // Fail closed if a caller violates the single-component contract.
        if (part.empty() || part == "." || part == ".." || part.contains('/') || part.contains('\0'))
            return failure(EINVAL);
        if (i + 1 == parts.size()) return Parent{std::move(*dir), part.data()};
        auto fd = dir->borrow().value;
        if (create && ::mkdirat(fd, part.data(), 0777) && errno != EEXIST) return failure();
        dir = OwnedFd::adopt(::openat(fd, part.data(), flags));
        if (!dir) return failure(dir.error().code);
    }
    return failure(EINVAL);
}

[[nodiscard]] inline Result<bool> hard_link(const auto &target, BorrowedFd dir,
                                            const char *leaf) noexcept {
    auto from = parent_of(target, false);
    if (!from) return failure(from.error().code);
    auto source = from->directory.borrow().value;
    struct stat st {};
    if (::fstatat(source, from->leaf, &st, AT_SYMLINK_NOFOLLOW)) return failure();
    if (!S_ISREG(st.st_mode)) return failure(EINVAL);
    if (::linkat(source, from->leaf, dir.value, leaf, 0)) return failure();
    return false;
}

// Only a newly created directory must be finalized after its children.
// Lean validates link targets against the set of extracted archive members.
[[nodiscard]] inline Result<bool> extract(Operation op, const auto &name, const auto &source,
                                          std::string_view target,
                                          std::span<const std::uint8_t> data,
                                          FileMode mode, Modified stamp) noexcept {
    // Lean supplies the final permissions. Reject malformed native calls
    // before creating any parent directory or file.
    if (op > Operation::finish_directory || mode.bits > 0777) return failure(EINVAL);
    if (stamp.seconds > static_cast<std::uint64_t>(std::numeric_limits<time_t>::max()))
        return failure(EOVERFLOW);
    auto parent = parent_of(name, op != Operation::finish_directory);
    if (!parent) return failure(parent.error().code);
    auto dir = parent->directory.borrow();
    auto leaf = parent->leaf;
    int flags = O_NOFOLLOW | O_CLOEXEC;
    switch (op) {
    case Operation::hard_link:
        return hard_link(source, dir, leaf);
    case Operation::symlink:
        if (target.contains('\0')) return failure(EINVAL);
        if (::symlinkat(target.data(), dir.value, leaf)) return failure();
        return false;
    case Operation::directory: {
        // Even a mask denying owner access must allow private construction
        // and descriptor-based finalization. Restore it before any other work.
        mode_t saved = ::umask(0077);
        int rc = ::mkdirat(dir.value, leaf, 0700);
        int err = errno;
        ::umask(saved);
        if (!rc) return true;
        if (err != EEXIST) return failure(err);
    }
        [[fallthrough]];
    case Operation::finish_directory:
        flags |= O_DIRECTORY | O_RDONLY;
        break;
    case Operation::file:
        flags |= O_WRONLY | O_CREAT | O_EXCL;
        break;
    }
    auto member = OwnedFd::adopt(::openat(dir.value, leaf, flags, 0000));
    if (!member) return failure(member.error().code);
    auto fd = member->borrow();
    if (op == Operation::file) {
        auto written = write_all(fd, data);
        if (!written) return failure(written.error().code);
    }
    if (op != Operation::directory) {
        if (stamp.restore) {
            timespec times[2] = {{0, UTIME_OMIT}, {static_cast<time_t>(stamp.seconds), 0}};
            if (::futimens(fd.value, times)) return failure();
        }
        if (::fchmod(fd.value, static_cast<mode_t>(mode.bits))) return failure();
    }
    auto closed = member->close();
    if (!closed) return failure(closed.error().code);
    return false;
}

} // namespace lutils::tar
