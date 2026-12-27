# SPDX-License-Identifier: Apache-2.0
"""Index imports and AppletTag declarations using the repository's Lean conventions."""

def _sources(root, local):
    # Walk module directories breadth first. Starlark has no recursion.
    files = {}
    if not local:
        files[root.basename] = root.dirname.get_child(root.basename + ".lean")
    dirs = {root.basename: root}
    for _ in range(64):
        if not dirs:
            return files
        children = {}
        for prefix, directory in dirs.items():
            for path in directory.readdir(watch = "no"):
                name = prefix + "." + path.basename
                if path.is_dir:
                    children[name] = path
                elif name.endswith(".lean"):
                    files[name.removesuffix(".lean")] = path
        dirs = children
    fail("Unexpected directory depth under " + str(root))

def _header_line(line, depth):
    """Replace nested block comments with whitespace while reading Lean imports."""
    if not depth and "/-" not in line:
        return line.partition("--")[0].strip(), 0
    chunks = []
    # Every continuing iteration consumes an opening or closing marker.
    for _ in range(1 + line.count("/-") + line.count("-/")):
        if depth:
            body, end, line = line.partition("-/")
            depth += body.count("/-")
            if not end:
                break
            depth -= 1
        else:
            before, start, line = line.partition("/-")
            code, comment, _ = before.partition("--")
            chunks.append(code)
            if comment or not start:
                break
            depth = 1
    return " ".join(chunks).strip(), depth

def _header(text):
    # One import per line, including public/meta imports and import all.
    imports = {}
    split = False
    depth = 0
    for raw in text.split("\n"):
        line, depth = _header_line(raw, depth)
        if not line or line == "prelude":
            continue
        if line == "module":
            split = True
            continue
        words = [word for word in line.replace("\t", " ").split(" ") if word]
        if "import" not in words:
            break
        names = words[words.index("import") + 1:]
        if names and names[0] == "all":
            names = names[1:]
        if len(names) != 1:
            fail("Unsupported Lean import: " + raw)
        if names[0].partition(".")[0] not in ("Init", "Lean", "Std"):
            imports[names[0]] = True
    return (sorted(imports), split, '@[extern "lu_' in text)

def write_index(ctx, roots, local = False, omit = []):
    """Keep graph.bzl byte-identical on edits that do not affect dependencies."""
    modules = {}
    applets = {}
    for root in roots:
        for name, path in sorted(_sources(root, local).items()):
            if name in omit:
                continue
            text = ctx.read(path, watch = "no")
            modules[name] = _header(text)
            if local and path.basename == "Main.lean":
                before, sep, after = text.partition(' := AppletTag "')
                decl = before.rpartition("\n")[2]
                tag = decl.removeprefix("abbrev ")
                command = after.partition('"')[0]
                if not sep or decl == tag or not tag.endswith("Applet") or command in applets:
                    fail("Missing or duplicate applet registration in " + name)
                # BusyBox also has compound names such as pipe_progress and run-parts.
                words = command.replace("-", "_").split("_")
                if command not in ("[", "[[") and not (command.islower() and all([w.isalnum() for w in words])):
                    fail("Invalid applet name in " + name)
                applets[command] = (name, tag)
    ctx.file("graph.bzl", "MODULES = {}\nAPPLETS = {}\n".format(
        repr(modules),
        repr(dict(sorted(applets.items()))),
    ))
