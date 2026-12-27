// SPDX-License-Identifier: Apache-2.0
#include "native/tar_extract.hpp"
#include <array>
#include <cassert>
#include <cstdlib>
#include <initializer_list>

using namespace lutils::tar;
using namespace std::string_view_literals;

using Parts = std::initializer_list<std::string_view>;

static auto member(Operation op, Parts name, Parts source = {}, std::string_view target = "",
                   std::span<const std::uint8_t> data = {}, FileMode mode = {}, Modified stamp = {}) {
    using Path = std::span<const std::string_view>;
    return extract(op, Path(name), Path(source), target, data, mode, stamp);
}

int main() {
    char path[] = "/tmp/lutils-test-XXXXXX";
    assert(mkdtemp(path));
    assert(chdir(path) == 0);
    umask(0027);

    constexpr std::array<std::uint8_t, 4> data{0, 1, 2, 255};
    auto file = [&](Parts name) {
        return member(Operation::file, name, {}, "", data, {0750}, {42});
    };
    assert(!file({}));
    assert(!file({""}));
    assert(!file({"/outside"}));
    assert(!file({"..", "outside"}));
    assert(!file({".", "inside"}));
    assert(!file({"nested/file"}));
    assert(!file({"short\0suffix"sv}));
    assert(!member(static_cast<Operation>(255), {"bad", "path"}));
    for (auto mode : {01000u, 02755u, 04755u, 06755u}) {
        auto invalid = member(Operation::file, {"bad", "mode"}, {}, "", data, {mode}, {42});
        assert(!invalid && invalid.error().code == EINVAL);
    }
    assert(access("bad", F_OK) < 0 && errno == ENOENT);
    assert(!member(Operation::file, {"overflow"}, {}, "", {}, {}, {UINT64_MAX}));
    assert(access("overflow", F_OK) < 0 && errno == ENOENT);
    assert(!member(Operation::finish_directory, {"absent", "dir"}));
    assert(access("absent", F_OK) < 0 && errno == ENOENT);

    umask(0777);
    auto dir = member(Operation::directory, {"dir"});
    assert(dir && *dir);
    auto again = member(Operation::directory, {"dir"});
    assert(again && !*again);
    assert(umask(0027) == 0777);
    struct stat st {};
    assert(stat("dir", &st) == 0 && (st.st_mode & 07777) == 0700);
    assert(file({"dir", "file"}));
    auto duplicate = file({"dir", "file"});
    assert(!duplicate && duplicate.error().code == EEXIST);
    assert(stat("dir/file", &st) == 0 && st.st_size == 4 && st.st_mtime == 42);
    assert((st.st_mode & 07777) == 0750);
    assert(!member(Operation::symlink, {"alias"}, {}, "dir\0suffix"sv));
    assert(member(Operation::symlink, {"alias"}, {}, "dir"));
    assert(!file({"alias", "escape"}));
    assert(access("dir/escape", F_OK) < 0 && errno == ENOENT);
    assert(!member(Operation::hard_link, {"bad"}, {"alias"}));
    assert(!member(Operation::hard_link, {"bad"}, {"alias", "file"}));
    assert(member(Operation::hard_link, {"link"}, {"dir", "file"}));
    assert(stat("link", &st) == 0 && st.st_nlink == 2);
    assert(member(Operation::finish_directory, {"dir"}, {}, "", {}, {0750}, {43}));
    assert(stat("dir", &st) == 0 && st.st_mtime == 43 && (st.st_mode & 07777) == 0750);

    // A final mode is never masked a second time. Disabling timestamp
    // restoration leaves the current mtime intact for files and directories.
    assert(member(Operation::finish_directory, {"dir"}, {}, "", {}, {0777}, {99, false}));
    assert(stat("dir", &st) == 0 && st.st_mtime == 43 && (st.st_mode & 07777) == 0777);
    assert(member(Operation::file, {"fresh"}, {}, "", data, {0666}, {99, false}));
    assert(stat("fresh", &st) == 0 && st.st_mtime != 99 && (st.st_mode & 07777) == 0666);
    assert(unlink("fresh") == 0);
    assert(unlink("alias") == 0 && unlink("link") == 0 && unlink("dir/file") == 0);
    assert(rmdir("dir") == 0 && chdir("/") == 0 && rmdir(path) == 0);
}
