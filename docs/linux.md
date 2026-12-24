# Linux applets

These initial implementations read Linux kernel data. They require the relevant
procfs or sysfs mounts and access to the requested files. Unsupported options
return an error. The smoke checks in `tests/applets/check_linux.py` exercise a
subset of the supported behavior on the GitHub Linux runner.

## Kernel identity

- `arch` and `uname -m` use the native Lean target architecture. Running a binary under emulation may give a different answer from the host kernel.
- `uname` supports combined `-asnrvm` flags and their long forms. The all-fields output assumes GNU/Linux.
- `hostname` displays the kernel hostname. `-s` and `-d` split that name at the first dot without DNS lookups.
- `sysctl [-n] KEY...` reads dotted or slash-separated keys in `/proc/sys`. It does not write settings.

## CPUs

- `nproc` counts the process affinity set. `--all` counts present CPUs and `--ignore=N` subtracts from either count. It does not inspect cgroup quotas or OpenMP settings.
- `lscpu` shows selected CPU fields or lists online CPUs with `--parse=CPU`.
- `chcpu --list` is a read-only status extension. CPU hotplug and configuration changes are unsupported.
