# SPDX-License-Identifier: Apache-2.0
"""Direct native dependencies of Lean modules, shared by link and source export."""

# Include transitive project headers for sandboxed compilation. Do not use
# glob("native/*.hpp") here. Editing one header should spare unrelated objects.
_POSIX = ["posix.hpp"]
_FD = ["fd.hpp"]
_FFI = _FD + ["ffi.hpp"]

# Each entry records the modules declaring the externs, not the applets that
# might import them. LeanInfo propagates that dependency through imports.
_BINDINGS = {
    "accounts": (_POSIX + _FFI, ["Shared.Accounts", "Shared.Sessions"]),
    "copy": (_POSIX + _FD, [
        "Fuser.Main",
        "Ln.Main",
        "Mv.Main",
        "Shared.Backup",
        "Shared.Copy",
        "Shared.CopyFile",
    ]),
    "devices": (_POSIX + _FD, [
        "Blockdev.Main",
        "Fsfreeze.Main",
        "Mesg.Main",
        "Shared.Terminal",
        "Umount.Main",
    ]),
    "filesystem": (_POSIX + _FFI, [
        "Cat.Main",
        "Df.Main",
        "Fsync.Main",
        "Ln.Main",
        "Mktemp.Main",
        "Shared.Descriptor",
        "Shared.Filesystem",
        "Shared.Owner",
        "Shared.Posix",
        "Sync.Main",
        "Truncate.Main",
    ]),
    "find": (_POSIX, ["Find.Predicates", "RunParts.Main", "Shared.FileStat", "Which.Main"]),
    "pipe_reader": (_FFI, ["Shared.PipeReader"]),
    "process": (_POSIX + _FFI, ["Shared.NamedSignal", "Shared.Posix"]),
    "shred": (_POSIX, ["Shred.Main"]),
    "tar_attributes": ([], ["Tar.Create"]),
    "tar_extract": (_FD + ["tar_extract.hpp"], ["Tar.Member"]),
    "timestamps": (_POSIX, ["Pr.Main", "Shared.LocalTime", "Touch.Main"]),
    "xattr": (_FFI, ["Shared.Acl", "Shared.Xattr"]),
}

def native_bindings(modules, native_object):
    """Declare one object per source and validate both sides of the mapping."""
    entries = dict(_BINDINGS)
    for src in native.glob(["native/commands/*.cpp"]):
        stem = src.removeprefix("native/").removesuffix(".cpp")
        entries[stem] = (_FFI, [stem.removeprefix("commands/") + ".Main"])

    bindings = {}
    for stem, (headers, consumers) in entries.items():
        target = "native_" + stem.replace("/", "_")
        native_object(
            name = target,
            src = "native/" + stem + ".cpp",
            headers = ["native/" + header for header in headers],
        )
        for consumer in consumers:
            module = "Lutils." + consumer
            if module not in modules or not modules[module][2]:
                fail("No matching Lean externs in {} for {}".format(module, stem))
            bindings.setdefault(module, []).append(":" + target)

    for module, (_, _, has_externs) in modules.items():
        if has_externs and module not in bindings:
            fail("Declare the native dependency of {} in bazel/native.bzl".format(module))
    return bindings
