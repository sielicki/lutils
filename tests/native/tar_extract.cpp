// SPDX-License-Identifier: Apache-2.0
#include "native/tar_extract.hpp"
#include <array>
#include <cassert>

using namespace lutils::tar;

int main() {
    static_assert(permissions({06755}, 0027) == 0750);
    char path[] = "/tmp/lutils-test-XXXXXX";
    assert(mkdtemp(path));
    assert(chdir(path) == 0);
    umask(0027);

    constexpr std::array<std::uint8_t, 4> data{0, 1, 2, 255};
    auto file = [&](const char *name) {
        return extract(Operation::file, name, "", data, {06755}, {42});
    };
    assert(!file("/outside"));
    assert(!file("../outside"));
    assert(!file("./inside"));
    assert(!extract(static_cast<Operation>(255), "bad/path", "", {}, {}, {}));
    assert(access("bad", F_OK) < 0 && errno == ENOENT);
    assert(!extract(Operation::file, "overflow", "", {}, {}, {UINT64_MAX}));
    assert(access("overflow", F_OK) < 0 && errno == ENOENT);
    assert(!extract(Operation::finish_directory, "absent/dir", "", {}, {}, {}));
    assert(access("absent", F_OK) < 0 && errno == ENOENT);

    auto dir = extract(Operation::directory, "dir", "", {}, {}, {});
    assert(dir && *dir);
    auto again = extract(Operation::directory, "dir", "", {}, {}, {});
    assert(again && !*again);
    assert(file("dir/file"));
    auto duplicate = file("dir/file");
    assert(!duplicate && duplicate.error().code == EEXIST);
    struct stat st {};
    assert(stat("dir/file", &st) == 0 && st.st_size == 4 && st.st_mtime == 42);
    assert((st.st_mode & 07777) == 0750);
    assert(extract(Operation::symlink, "alias", "dir", {}, {}, {}));
    assert(!file("alias/escape"));
    assert(access("dir/escape", F_OK) < 0 && errno == ENOENT);
    assert(!extract(Operation::hard_link, "bad", "alias", {}, {}, {}));
    assert(!extract(Operation::hard_link, "bad", "alias/file", {}, {}, {}));
    assert(extract(Operation::hard_link, "link", "dir/file", {}, {}, {}));
    assert(stat("link", &st) == 0 && st.st_nlink == 2);
    assert(extract(Operation::finish_directory, "dir", "", {}, {0777}, {43}));
    assert(stat("dir", &st) == 0 && st.st_mtime == 43 && (st.st_mode & 07777) == 0750);
    assert(unlink("alias") == 0 && unlink("link") == 0 && unlink("dir/file") == 0);
    assert(rmdir("dir") == 0 && chdir("/") == 0 && rmdir(path) == 0);
}
