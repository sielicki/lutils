# File and process applets

These applets implement a subset of their usual Unix interfaces.
The smoke checks in `tests/applets/check_files.py` cover these forms.

- `dir` and `vdir` use the current `ls` engine. Use `-1` for short listings. Long format is unavailable.
- `ln TARGET [LINK_NAME]` makes a hard link. Existing names are preserved. Symbolic link creation is unsupported.
- `readlink` supports canonicalization modes `-f`, `-e`, `-m` and NUL output. Raw symlink contents are unavailable.
