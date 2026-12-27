<!-- SPDX-License-Identifier: Apache-2.0 -->
# Utility test status

Generated 2026-12-27 22:03 UTC by [the full conformance report generator](report.py).

**6897/6936 checks pass.** 272/478 distinct utilities have tests. 272/272 implemented utilities have tests. The table includes all 612 project and utility rows tracked in the README.

The corpus runs 6891 checks across 5087 configurations when counting each locale separately and combining duplicate inputs across providers. The eight utilities with the most passing checks account for 1171/6897 passes (`grep` 202, `sort` 182, `cp` 148, `b2sum` 146, `ls` 126, `wc` 123, `basename` 122, `tail` 122).

Reference cases run in `C` and `C.UTF-8` unless a case restricts its locales. Literal expectations, imported uutils cases and GNU Perl suites run in `C`.

Corpus results by locale are `C` 3459/3481, `C.UTF-8` 3393/3410.

GNU and uutils agree on 1767/1784 shared corpus inputs. This comparison uses the two reference binaries directly.

The references differ on `mkdir/existing-without-parents` [C], `mkdir/existing-without-parents` [C.UTF-8], `mkdir/parent-is-file` [C], `mkdir/parent-is-file` [C.UTF-8], `nl/empty-separator` [C], `nl/empty-separator` [C.UTF-8], `nl/unnumbered-padding` [C], `nl/unnumbered-padding` [C.UTF-8], `split/empty-file-ignores-stdin` [C], `split/empty-file-ignores-stdin` [C.UTF-8], `stat/multiline-format` [C], `stat/multiline-format` [C.UTF-8], `uname/duplicate-fields` [C], `uname/duplicate-fields` [C.UTF-8], `wc/unicode-character-count` [C], `wc/unicode-display-width` [C], `wc/unicode-word-separator` [C].

The four GNU Perl suites executed 198 named subcases (`basename` 35, `dirname` 22, `head` 63, `seq` 78). They count as four suite checks in the headline.

The curated matrices and per-command modules define 2975 cases across 212 utilities before locale expansion. 55 utilities have only a baseline case in the corpus.

## Reference corpus depth

Across **478** tracked utilities, the corpus defines **2506** distinct reference inputs and **77** literal inputs.

- No corpus cases **206** — `acpid`, `add-shell`, `addgroup`, `adduser`, `arp`, `arping`, `ash`, `bash`, `bbconfig`, `beep`, `blkdiscard`, `bootchartd`, `brctl`, `busybox`, `chat`, `chattr`, `chcon`, `chpasswd`, `chvt`, `conspy`, `crond`, `crontab`, `cryptpw`, `cttyhack`, `deallocvt`, `delgroup`, `deluser`, `depmod`, `devfsd`, `devmem`, `dhcprelay`, `dnsd`, `dpkg`, `dumpkmap`, `eject`, `ether-wake`, `fakeidentd`, `fatattr`, `fbset`, `fbsplash`, `fdflush`, `fdformat`, `flash_eraseall`, `flash_lock`, `flash_unlock`, `flashcp`, `freeramdisk`, `fsck`, `fsck.minix`, `fstrim`, `ftpd`, `ftpget`, `ftpput`, `getty`, `halt`, `hdparm`, `hexedit`, `httpd`, `hush`, `i2cdetect`, `i2cdump`, `i2cget`, `i2cset`, `i2ctransfer`, `ifconfig`, `ifdown`, `ifenslave`, `ifplugd`, `ifup`, `inetd`, `init`, `inotifyd`, `insmod`, `ip`, `ipaddr`, `ipcrm`, `iplink`, `ipneigh`, `iproute`, `iprule`, `iptunnel`, `killall5`, `klogd`, `linuxrc`, `load_policy`, `loadfont`, `loadkmap`, `logread`, `lpd`, `lpq`, `lpr`, `lzop`, `lzopcat`, `makedevs`, `makemime`, `matchpathcon`, `mdev`, `microcom`, `mkdosfs`, `mke2fs`, `mkfs.ext2`, `mkfs.minix`, `mkfs.reiser`, `mkfs.vfat`, `mkpasswd`, `mkswap`, `modprobe`, `mt`, `nameif`, `nanddump`, `nandwrite`, `nbd-client`, `nc`, `netcat`, `netstat`, `nmeter`, `nsenter`, `nslookup`, `ntpd`, `nuke`, `openvt`, `partprobe`, `passwd`, `ping`, `ping6`, `pivot_root`, `popmaildir`, `poweroff`, `powertop`, `pscan`, `raidautorun`, `rdate`, `readprofile`, `reboot`, `remove-shell`, `resize`, `restorecon`, `resume`, `rmmod`, `route`, `rtcwake`, `run-init`, `runcon`, `runsv`, `runsvdir`, `rx`, `script`, `seedrng`, `sendmail`, `setconsole`, `setenforce`, `setfiles`, `setfont`, `setkeycodes`, `setlogcons`, `setpriv`, `setsebool`, `setserial`, `setuidgid`, `sh`, `showkey`, `slattach`, `smemcap`, `ssl_client`, `ssl_server`, `start-stop-daemon`, `sulogin`, `sv`, `svc`, `svlogd`, `swapoff`, `switch_root`, `syslogd`, `tc`, `tcpsvd`, `telnet`, `telnetd`, `tftp`, `tftpd`, `traceroute`, `traceroute6`, `tunctl`, `tune2fs`, `ubiattach`, `ubidetach`, `ubimkvol`, `ubirename`, `ubirmvol`, `ubirsvol`, `ubiupdatevol`, `udhcpc`, `udhcpc6`, `udhcpd`, `udpsvd`, `uevent`, `unit`, `unlzop`, `unshare`, `vconfig`, `vi`, `vlock`, `wall`, `watchdog`, `wget`, `whois`, `zcip`
- Literal expectations only **16** — `ar`, `fgconsole`, `getenforce`, `getsebool`, `hwclock`, `losetup`, `lsmod`, `lsof`, `lspci`, `lsscsi`, `lsusb`, `minips`, `rfkill`, `selinuxenabled`, `sestatus`, `uncompress`
- Utilities with one reference input **65**
- Utilities with two to four reference inputs **66**
- Possible validation-only coverage **24** — `blockdev`, `chcpu`, `chroot`, `ctrlaltdel`, `df`, `dmesg`, `fdisk`, `fsfreeze`, `hugetop`, `last`, `locate`, `login`, `lsblk`, `mcookie`, `mktemp`, `mount`, `newgrp`, `slabtop`, `su`, `tload`, `top`, `umount`, `w`, `watch`

The validation flag means every reference input has an argument containing the word `invalid`, `missing` or `nonexistent`. Review these for a safe positive case.

Counts use arguments, stdin, files, directories, symlinks and PWD once per utility across locales and providers. They describe available cases before CI selection. GNU Perl suites, imported uutils tests and standalone checks are excluded.

<details><summary>All utilities by reference input count</summary>

| Utility | Reference inputs | Literal inputs | Reference providers |
| --- | ---: | ---: | --- |
| `acpid` | 0 | 0 | — |
| `add-shell` | 0 | 0 | — |
| `addgroup` | 0 | 0 | — |
| `adduser` | 0 | 0 | — |
| `ar` | 0 | 5 | — |
| `arp` | 0 | 0 | — |
| `arping` | 0 | 0 | — |
| `ash` | 0 | 0 | — |
| `bash` | 0 | 0 | — |
| `bbconfig` | 0 | 0 | — |
| `beep` | 0 | 0 | — |
| `blkdiscard` | 0 | 0 | — |
| `bootchartd` | 0 | 0 | — |
| `brctl` | 0 | 0 | — |
| `busybox` | 0 | 0 | — |
| `chat` | 0 | 0 | — |
| `chattr` | 0 | 0 | — |
| `chcon` | 0 | 0 | — |
| `chpasswd` | 0 | 0 | — |
| `chvt` | 0 | 0 | — |
| `conspy` | 0 | 0 | — |
| `crond` | 0 | 0 | — |
| `crontab` | 0 | 0 | — |
| `cryptpw` | 0 | 0 | — |
| `cttyhack` | 0 | 0 | — |
| `deallocvt` | 0 | 0 | — |
| `delgroup` | 0 | 0 | — |
| `deluser` | 0 | 0 | — |
| `depmod` | 0 | 0 | — |
| `devfsd` | 0 | 0 | — |
| `devmem` | 0 | 0 | — |
| `dhcprelay` | 0 | 0 | — |
| `dnsd` | 0 | 0 | — |
| `dpkg` | 0 | 0 | — |
| `dumpkmap` | 0 | 0 | — |
| `eject` | 0 | 0 | — |
| `ether-wake` | 0 | 0 | — |
| `fakeidentd` | 0 | 0 | — |
| `fatattr` | 0 | 0 | — |
| `fbset` | 0 | 0 | — |
| `fbsplash` | 0 | 0 | — |
| `fdflush` | 0 | 0 | — |
| `fdformat` | 0 | 0 | — |
| `fgconsole` | 0 | 1 | — |
| `flash_eraseall` | 0 | 0 | — |
| `flash_lock` | 0 | 0 | — |
| `flash_unlock` | 0 | 0 | — |
| `flashcp` | 0 | 0 | — |
| `freeramdisk` | 0 | 0 | — |
| `fsck` | 0 | 0 | — |
| `fsck.minix` | 0 | 0 | — |
| `fstrim` | 0 | 0 | — |
| `ftpd` | 0 | 0 | — |
| `ftpget` | 0 | 0 | — |
| `ftpput` | 0 | 0 | — |
| `getenforce` | 0 | 3 | — |
| `getsebool` | 0 | 3 | — |
| `getty` | 0 | 0 | — |
| `halt` | 0 | 0 | — |
| `hdparm` | 0 | 0 | — |
| `hexedit` | 0 | 0 | — |
| `httpd` | 0 | 0 | — |
| `hush` | 0 | 0 | — |
| `hwclock` | 0 | 2 | — |
| `i2cdetect` | 0 | 0 | — |
| `i2cdump` | 0 | 0 | — |
| `i2cget` | 0 | 0 | — |
| `i2cset` | 0 | 0 | — |
| `i2ctransfer` | 0 | 0 | — |
| `ifconfig` | 0 | 0 | — |
| `ifdown` | 0 | 0 | — |
| `ifenslave` | 0 | 0 | — |
| `ifplugd` | 0 | 0 | — |
| `ifup` | 0 | 0 | — |
| `inetd` | 0 | 0 | — |
| `init` | 0 | 0 | — |
| `inotifyd` | 0 | 0 | — |
| `insmod` | 0 | 0 | — |
| `ip` | 0 | 0 | — |
| `ipaddr` | 0 | 0 | — |
| `ipcrm` | 0 | 0 | — |
| `iplink` | 0 | 0 | — |
| `ipneigh` | 0 | 0 | — |
| `iproute` | 0 | 0 | — |
| `iprule` | 0 | 0 | — |
| `iptunnel` | 0 | 0 | — |
| `killall5` | 0 | 0 | — |
| `klogd` | 0 | 0 | — |
| `linuxrc` | 0 | 0 | — |
| `load_policy` | 0 | 0 | — |
| `loadfont` | 0 | 0 | — |
| `loadkmap` | 0 | 0 | — |
| `logread` | 0 | 0 | — |
| `losetup` | 0 | 2 | — |
| `lpd` | 0 | 0 | — |
| `lpq` | 0 | 0 | — |
| `lpr` | 0 | 0 | — |
| `lsmod` | 0 | 2 | — |
| `lsof` | 0 | 1 | — |
| `lspci` | 0 | 2 | — |
| `lsscsi` | 0 | 2 | — |
| `lsusb` | 0 | 2 | — |
| `lzop` | 0 | 0 | — |
| `lzopcat` | 0 | 0 | — |
| `makedevs` | 0 | 0 | — |
| `makemime` | 0 | 0 | — |
| `matchpathcon` | 0 | 0 | — |
| `mdev` | 0 | 0 | — |
| `microcom` | 0 | 0 | — |
| `minips` | 0 | 1 | — |
| `mkdosfs` | 0 | 0 | — |
| `mke2fs` | 0 | 0 | — |
| `mkfs.ext2` | 0 | 0 | — |
| `mkfs.minix` | 0 | 0 | — |
| `mkfs.reiser` | 0 | 0 | — |
| `mkfs.vfat` | 0 | 0 | — |
| `mkpasswd` | 0 | 0 | — |
| `mkswap` | 0 | 0 | — |
| `modprobe` | 0 | 0 | — |
| `mt` | 0 | 0 | — |
| `nameif` | 0 | 0 | — |
| `nanddump` | 0 | 0 | — |
| `nandwrite` | 0 | 0 | — |
| `nbd-client` | 0 | 0 | — |
| `nc` | 0 | 0 | — |
| `netcat` | 0 | 0 | — |
| `netstat` | 0 | 0 | — |
| `nmeter` | 0 | 0 | — |
| `nsenter` | 0 | 0 | — |
| `nslookup` | 0 | 0 | — |
| `ntpd` | 0 | 0 | — |
| `nuke` | 0 | 0 | — |
| `openvt` | 0 | 0 | — |
| `partprobe` | 0 | 0 | — |
| `passwd` | 0 | 0 | — |
| `ping` | 0 | 0 | — |
| `ping6` | 0 | 0 | — |
| `pivot_root` | 0 | 0 | — |
| `popmaildir` | 0 | 0 | — |
| `poweroff` | 0 | 0 | — |
| `powertop` | 0 | 0 | — |
| `pscan` | 0 | 0 | — |
| `raidautorun` | 0 | 0 | — |
| `rdate` | 0 | 0 | — |
| `readprofile` | 0 | 0 | — |
| `reboot` | 0 | 0 | — |
| `remove-shell` | 0 | 0 | — |
| `resize` | 0 | 0 | — |
| `restorecon` | 0 | 0 | — |
| `resume` | 0 | 0 | — |
| `rfkill` | 0 | 3 | — |
| `rmmod` | 0 | 0 | — |
| `route` | 0 | 0 | — |
| `rtcwake` | 0 | 0 | — |
| `run-init` | 0 | 0 | — |
| `runcon` | 0 | 0 | — |
| `runsv` | 0 | 0 | — |
| `runsvdir` | 0 | 0 | — |
| `rx` | 0 | 0 | — |
| `script` | 0 | 0 | — |
| `seedrng` | 0 | 0 | — |
| `selinuxenabled` | 0 | 2 | — |
| `sendmail` | 0 | 0 | — |
| `sestatus` | 0 | 2 | — |
| `setconsole` | 0 | 0 | — |
| `setenforce` | 0 | 0 | — |
| `setfiles` | 0 | 0 | — |
| `setfont` | 0 | 0 | — |
| `setkeycodes` | 0 | 0 | — |
| `setlogcons` | 0 | 0 | — |
| `setpriv` | 0 | 0 | — |
| `setsebool` | 0 | 0 | — |
| `setserial` | 0 | 0 | — |
| `setuidgid` | 0 | 0 | — |
| `sh` | 0 | 0 | — |
| `showkey` | 0 | 0 | — |
| `slattach` | 0 | 0 | — |
| `smemcap` | 0 | 0 | — |
| `ssl_client` | 0 | 0 | — |
| `ssl_server` | 0 | 0 | — |
| `start-stop-daemon` | 0 | 0 | — |
| `sulogin` | 0 | 0 | — |
| `sv` | 0 | 0 | — |
| `svc` | 0 | 0 | — |
| `svlogd` | 0 | 0 | — |
| `swapoff` | 0 | 0 | — |
| `switch_root` | 0 | 0 | — |
| `syslogd` | 0 | 0 | — |
| `tc` | 0 | 0 | — |
| `tcpsvd` | 0 | 0 | — |
| `telnet` | 0 | 0 | — |
| `telnetd` | 0 | 0 | — |
| `tftp` | 0 | 0 | — |
| `tftpd` | 0 | 0 | — |
| `traceroute` | 0 | 0 | — |
| `traceroute6` | 0 | 0 | — |
| `tunctl` | 0 | 0 | — |
| `tune2fs` | 0 | 0 | — |
| `ubiattach` | 0 | 0 | — |
| `ubidetach` | 0 | 0 | — |
| `ubimkvol` | 0 | 0 | — |
| `ubirename` | 0 | 0 | — |
| `ubirmvol` | 0 | 0 | — |
| `ubirsvol` | 0 | 0 | — |
| `ubiupdatevol` | 0 | 0 | — |
| `udhcpc` | 0 | 0 | — |
| `udhcpc6` | 0 | 0 | — |
| `udhcpd` | 0 | 0 | — |
| `udpsvd` | 0 | 0 | — |
| `uevent` | 0 | 0 | — |
| `uncompress` | 0 | 3 | — |
| `unit` | 0 | 0 | — |
| `unlzop` | 0 | 0 | — |
| `unshare` | 0 | 0 | — |
| `vconfig` | 0 | 0 | — |
| `vi` | 0 | 0 | — |
| `vlock` | 0 | 0 | — |
| `wall` | 0 | 0 | — |
| `watchdog` | 0 | 0 | — |
| `wget` | 0 | 0 | — |
| `whois` | 0 | 0 | — |
| `zcip` | 0 | 0 | — |
| `adjtimex` | 1 | 0 | busybox |
| `arch` | 1 | 0 | gnu |
| `blockdev` | 1 | 0 | util-linux |
| `chacl` | 1 | 0 | acl |
| `chcpu` | 1 | 0 | util-linux |
| `chgrp` | 1 | 0 | gnu |
| `chown` | 1 | 0 | gnu |
| `chroot` | 1 | 0 | gnu |
| `chrt` | 1 | 0 | busybox |
| `ctrlaltdel` | 1 | 0 | util-linux |
| `df` | 1 | 0 | gnu |
| `dircolors` | 1 | 0 | gnu |
| `dmesg` | 1 | 0 | util-linux |
| `dnsdomainname` | 1 | 0 | busybox |
| `false` | 1 | 0 | gnu, uutils |
| `fdisk` | 1 | 0 | util-linux |
| `free` | 1 | 0 | procps |
| `fsfreeze` | 1 | 0 | util-linux |
| `groups` | 1 | 0 | gnu |
| `hostid` | 1 | 0 | gnu |
| `hostname` | 1 | 0 | hostname |
| `hugetop` | 1 | 0 | procps |
| `last` | 1 | 0 | util-linux |
| `locate` | 1 | 0 | plocate |
| `login` | 1 | 0 | shadow |
| `logname` | 1 | 0 | gnu |
| `lsblk` | 1 | 0 | util-linux |
| `lsipc` | 1 | 0 | util-linux |
| `lslocks` | 1 | 0 | util-linux |
| `lsns` | 1 | 0 | util-linux |
| `mcookie` | 1 | 0 | util-linux |
| `mesg` | 1 | 0 | util-linux |
| `mknod` | 1 | 0 | gnu |
| `mktemp` | 1 | 0 | gnu |
| `mount` | 1 | 0 | util-linux |
| `newgrp` | 1 | 0 | shadow |
| `nohup` | 1 | 0 | gnu |
| `nologin` | 1 | 0 | util-linux |
| `pidof` | 1 | 0 | procps |
| `pidwait` | 1 | 0 | procps |
| `pinky` | 1 | 0 | gnu |
| `pipe_progress` | 1 | 0 | busybox |
| `pkill` | 1 | 0 | procps |
| `pmap` | 1 | 0 | procps |
| `ptx` | 1 | 0 | gnu |
| `rdev` | 1 | 0 | busybox |
| `renice` | 1 | 0 | util-linux |
| `reset` | 1 | 0 | busybox |
| `shred` | 1 | 0 | gnu |
| `skill` | 1 | 0 | uutils-procps |
| `slabtop` | 1 | 0 | procps |
| `snice` | 1 | 0 | uutils-procps |
| `stty` | 1 | 0 | gnu |
| `su` | 1 | 0 | shadow-su |
| `swapon` | 1 | 2 | util-linux |
| `tload` | 1 | 0 | procps |
| `top` | 1 | 0 | procps |
| `true` | 1 | 0 | gnu, uutils |
| `tty` | 1 | 0 | gnu |
| `umount` | 1 | 0 | util-linux |
| `updatedb` | 1 | 0 | plocate |
| `vmstat` | 1 | 0 | procps |
| `w` | 1 | 0 | procps |
| `watch` | 1 | 0 | procps |
| `whoami` | 1 | 0 | gnu |
| `ascii` | 2 | 0 | busybox |
| `bunzip2` | 2 | 0 | busybox |
| `bzcat` | 2 | 0 | busybox |
| `clear` | 2 | 0 | busybox |
| `dpkg-deb` | 2 | 2 | busybox |
| `fuser` | 2 | 0 | busybox |
| `gunzip` | 2 | 0 | busybox |
| `kbd_mode` | 2 | 0 | busybox |
| `killall` | 2 | 0 | busybox |
| `lzcat` | 2 | 0 | busybox |
| `lzma` | 2 | 0 | busybox |
| `pstree` | 2 | 0 | busybox |
| `reformime` | 2 | 0 | busybox |
| `sleep` | 2 | 0 | gnu, uutils |
| `svok` | 2 | 0 | busybox |
| `taskset` | 2 | 0 | busybox |
| `timeout` | 2 | 0 | gnu |
| `unlzma` | 2 | 0 | busybox |
| `unxz` | 2 | 0 | busybox |
| `uptime` | 2 | 0 | procps |
| `xz` | 2 | 0 | busybox |
| `xzcat` | 2 | 0 | busybox |
| `zcat` | 2 | 0 | busybox |
| `crc32` | 3 | 0 | busybox |
| `dos2unix` | 3 | 0 | busybox |
| `egrep` | 3 | 0 | busybox |
| `fallocate` | 3 | 0 | busybox |
| `fgrep` | 3 | 0 | busybox |
| `flock` | 3 | 0 | busybox |
| `getfattr` | 3 | 0 | busybox |
| `ionice` | 3 | 0 | busybox |
| `iostat` | 3 | 0 | busybox |
| `ipcs` | 3 | 0 | busybox |
| `less` | 3 | 0 | busybox |
| `linux64` | 3 | 0 | busybox |
| `man` | 3 | 0 | busybox |
| `mpstat` | 3 | 0 | busybox |
| `readahead` | 3 | 0 | busybox |
| `run-parts` | 3 | 0 | busybox |
| `scriptreplay` | 3 | 0 | busybox |
| `setfattr` | 3 | 0 | busybox |
| `time` | 3 | 0 | busybox |
| `tree` | 3 | 0 | busybox |
| `unix2dos` | 3 | 0 | busybox |
| `usleep` | 3 | 0 | busybox |
| `volname` | 3 | 0 | busybox |
| `blkid` | 4 | 0 | busybox |
| `bzip2` | 4 | 0 | busybox |
| `chpst` | 4 | 0 | busybox |
| `envdir` | 4 | 0 | busybox |
| `fsync` | 4 | 0 | busybox |
| `gzip` | 4 | 0 | busybox |
| `hd` | 4 | 0 | busybox |
| `linux32` | 4 | 0 | busybox |
| `logger` | 4 | 0 | busybox |
| `lsattr` | 4 | 0 | busybox |
| `lscpu` | 4 | 0 | util-linux |
| `lsmem` | 4 | 0 | util-linux |
| `modinfo` | 4 | 0 | busybox |
| `rpm` | 4 | 0 | busybox |
| `runlevel` | 4 | 0 | busybox |
| `setarch` | 4 | 0 | busybox |
| `sum` | 4 | 0 | gnu, uutils |
| `ttysize` | 4 | 0 | busybox |
| `uuencode` | 4 | 0 | busybox |
| `which` | 4 | 0 | busybox |
| `dumpleases` | 5 | 0 | busybox |
| `findfs` | 5 | 0 | busybox |
| `rpm2cpio` | 5 | 0 | busybox |
| `strings` | 5 | 0 | busybox |
| `ts` | 5 | 0 | busybox |
| `uudecode` | 5 | 0 | busybox |
| `dc` | 6 | 0 | busybox |
| `envuidgid` | 6 | 0 | busybox |
| `id` | 6 | 0 | gnu, uutils |
| `ipcalc` | 6 | 0 | busybox |
| `pwdx` | 6 | 0 | procps |
| `setpgid` | 6 | 0 | util-linux |
| `setsid` | 6 | 0 | util-linux |
| `sha3sum` | 6 | 0 | busybox |
| `softlimit` | 6 | 0 | busybox |
| `stdbuf` | 6 | 0 | gnu |
| `yes` | 6 | 0 | gnu, uutils |
| `[[` | 7 | 0 | busybox |
| `getfacl` | 7 | 0 | acl |
| `link` | 7 | 0 | gnu, uutils |
| `more` | 7 | 0 | util-linux |
| `nice` | 7 | 0 | gnu |
| `nproc` | 7 | 0 | gnu, uutils |
| `sync` | 7 | 0 | gnu, uutils |
| `uname` | 7 | 0 | gnu, uutils |
| `unzip` | 7 | 0 | busybox |
| `ed` | 8 | 2 | busybox |
| `kill` | 8 | 0 | gnu, util-linux |
| `mim` | 8 | 0 | busybox |
| `rmdir` | 8 | 0 | gnu, uutils |
| `sdiff` | 8 | 0 | gnu |
| `bc` | 9 | 0 | busybox |
| `mountpoint` | 9 | 0 | util-linux |
| `pwd` | 9 | 0 | gnu, uutils |
| `seq` | 9 | 1 | gnu, uutils |
| `unlink` | 9 | 0 | gnu, uutils |
| `who` | 9 | 0 | gnu |
| `cpio` | 10 | 0 | busybox |
| `printenv` | 10 | 0 | gnu, uutils |
| `shuf` | 10 | 0 | gnu, uutils |
| `tsort` | 10 | 0 | gnu, uutils |
| `users` | 10 | 0 | gnu |
| `uuidgen` | 10 | 0 | util-linux |
| `[` | 11 | 0 | gnu |
| `fold` | 11 | 0 | gnu, uutils |
| `pathchk` | 11 | 0 | gnu, uutils |
| `setfacl` | 11 | 0 | acl |
| `sysctl` | 12 | 0 | procps |
| `tee` | 12 | 0 | gnu, uutils |
| `base32` | 13 | 0 | gnu, uutils |
| `dir` | 13 | 0 | gnu, uutils |
| `expand` | 13 | 0 | gnu, uutils |
| `pgrep` | 13 | 0 | procps |
| `printf` | 13 | 0 | gnu, uutils |
| `vdir` | 13 | 0 | gnu, uutils |
| `base64` | 14 | 0 | gnu, uutils |
| `factor` | 14 | 0 | gnu, uutils |
| `getopt` | 14 | 0 | busybox |
| `sha1sum` | 14 | 0 | gnu, uutils |
| `sha224sum` | 14 | 0 | gnu, uutils |
| `sha384sum` | 14 | 0 | gnu, uutils |
| `sha512sum` | 14 | 0 | gnu, uutils |
| `unexpand` | 14 | 0 | gnu, uutils |
| `echo` | 15 | 0 | gnu, uutils |
| `fmt` | 15 | 0 | gnu |
| `paste` | 15 | 0 | gnu, uutils |
| `pr` | 15 | 0 | gnu |
| `tr` | 15 | 0 | gnu, uutils |
| `diff3` | 16 | 0 | gnu |
| `md5sum` | 16 | 0 | gnu, uutils |
| `ps` | 16 | 0 | procps |
| `comm` | 17 | 0 | gnu, uutils |
| `ln` | 17 | 0 | gnu, uutils |
| `mkfifo` | 17 | 0 | gnu, uutils |
| `nl` | 17 | 0 | gnu, uutils |
| `readlink` | 17 | 0 | gnu |
| `sha256sum` | 17 | 0 | gnu, uutils |
| `tac` | 17 | 0 | gnu, uutils |
| `mkdir` | 18 | 0 | gnu, uutils |
| `patch` | 18 | 0 | busybox |
| `csplit` | 19 | 0 | gnu, uutils |
| `dd` | 19 | 0 | gnu, uutils |
| `dirname` | 19 | 9 | gnu, uutils |
| `xxd` | 19 | 0 | busybox |
| `rm` | 20 | 0 | gnu, uutils |
| `stat` | 20 | 0 | gnu, uutils |
| `cmp` | 21 | 0 | gnu |
| `hexdump` | 21 | 0 | util-linux |
| `od` | 21 | 0 | gnu, uutils |
| `touch` | 21 | 0 | gnu, uutils |
| `uniq` | 21 | 0 | gnu, uutils |
| `cal` | 22 | 0 | util-linux |
| `head` | 22 | 7 | gnu, uutils |
| `truncate` | 22 | 0 | gnu |
| `chmod` | 23 | 0 | gnu, uutils |
| `env` | 23 | 0 | gnu, uutils |
| `join` | 23 | 0 | gnu, uutils |
| `rev` | 23 | 0 | util-linux |
| `test` | 23 | 0 | gnu, uutils |
| `basename` | 24 | 12 | gnu, uutils |
| `basenc` | 24 | 0 | gnu, uutils |
| `cat` | 25 | 2 | busybox, gnu, uutils |
| `numfmt` | 25 | 0 | gnu, uutils |
| `cut` | 28 | 0 | gnu, uutils |
| `realpath` | 28 | 0 | gnu, uutils |
| `split` | 28 | 0 | gnu, uutils |
| `xargs` | 28 | 0 | gnu |
| `cksum` | 29 | 0 | gnu, uutils |
| `du` | 29 | 0 | gnu, uutils |
| `awk` | 30 | 0 | busybox |
| `tail` | 31 | 4 | gnu, uutils |
| `expr` | 32 | 0 | gnu, uutils |
| `tar` | 33 | 0 | tar |
| `date` | 35 | 0 | gnu, uutils |
| `install` | 35 | 0 | gnu, uutils |
| `b2sum` | 38 | 0 | gnu, uutils |
| `mv` | 38 | 0 | gnu, uutils |
| `wc` | 38 | 0 | gnu, uutils |
| `ls` | 43 | 0 | gnu, uutils |
| `find` | 48 | 0 | gnu |
| `diff` | 51 | 0 | gnu |
| `cp` | 56 | 0 | gnu, uutils |
| `sed` | 58 | 0 | gnu |
| `sort` | 60 | 0 | gnu, uutils |
| `grep` | 101 | 0 | gnu |

</details>

## Results by utility

Each cell is passed/total. `—` means no test in that source. An imported check is a ported uutils case. A GNU suite counts as one suite check. Several projects share utilities. Their rows repeat the same test counts and the headline counts each check once. The focused applet smoke checks run separately from these reference cases.

| Project    | Utility             | Implemented   | GNU     | uutils   | NetBSD   | FreeBSD   | Behavior   | Basic   | Imported   | GNU suite   | Total   | Result   |
|------------|---------------------|---------------|---------|----------|----------|-----------|------------|---------|------------|-------------|---------|----------|
| Coreutils  | `[`                 | Yes           | 20/20   | —        | —        | —         | —          | 2/2     | —          | —           | 22/22   | Passing  |
| Coreutils  | `arch`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `b2sum`             | Yes           | 76/76   | 70/70    | —        | —         | —          | —       | —          | —           | 146/146 | Passing  |
| Coreutils  | `base32`            | Yes           | 26/26   | 22/22    | —        | —         | —          | —       | —          | —           | 48/48   | Passing  |
| Coreutils  | `base64`            | Yes           | 28/28   | 24/24    | —        | —         | —          | —       | —          | —           | 52/52   | Passing  |
| Coreutils  | `basename`          | Yes           | 48/48   | 48/48    | 12/12    | —         | —          | —       | 13/13      | 1/1         | 122/122 | Passing  |
| Coreutils  | `basenc`            | Yes           | 48/48   | 48/48    | —        | —         | —          | —       | —          | —           | 96/96   | Passing  |
| Coreutils  | `cat`               | Yes           | 48/48   | 42/42    | 1/2      | —         | 2/2        | —       | —          | —           | 93/94   | Failing  |
| Coreutils  | `chgrp`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `chmod`             | Yes           | 44/44   | 26/26    | —        | —         | —          | 2/2     | —          | —           | 72/72   | Passing  |
| Coreutils  | `chown`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `chroot`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `cksum`             | Yes           | 60/60   | 26/26    | —        | —         | —          | —       | —          | —           | 86/86   | Passing  |
| Coreutils  | `comm`              | Yes           | 30/30   | 28/28    | —        | —         | 4/4        | —       | —          | —           | 62/62   | Passing  |
| Coreutils  | `cp`                | Yes           | 96/96   | 34/34    | —        | —         | 18/18      | —       | —          | —           | 148/148 | Passing  |
| Coreutils  | `csplit`            | Yes           | 36/36   | 14/14    | —        | —         | —          | 2/2     | —          | —           | 52/52   | Passing  |
| Coreutils  | `cut`               | Yes           | 56/56   | 50/50    | —        | —         | —          | —       | —          | —           | 106/106 | Passing  |
| Coreutils  | `date`              | Yes           | 68/68   | 28/28    | —        | —         | —          | 2/2     | —          | —           | 98/98   | Passing  |
| Coreutils  | `dd`                | Yes           | 36/36   | 36/36    | —        | —         | —          | 2/2     | —          | —           | 74/74   | Passing  |
| Coreutils  | `df`                | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `dir`               | Yes           | 24/24   | 18/18    | —        | —         | —          | 2/2     | —          | —           | 44/44   | Passing  |
| Coreutils  | `dircolors`         | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `dirname`           | Yes           | 38/38   | 38/38    | 9/9      | —         | —          | —       | 11/11      | 1/1         | 97/97   | Passing  |
| Coreutils  | `du`                | Yes           | 56/56   | 10/10    | —        | —         | —          | 2/2     | —          | —           | 68/68   | Passing  |
| Coreutils  | `echo`              | Yes           | 30/30   | 30/30    | —        | —         | —          | —       | 12/12      | —           | 72/72   | Passing  |
| Coreutils  | `env`               | Yes           | 44/44   | 14/14    | —        | —         | —          | 2/2     | —          | —           | 60/60   | Passing  |
| Coreutils  | `expand`            | Yes           | 26/26   | 14/14    | —        | —         | —          | —       | —          | —           | 40/40   | Passing  |
| Coreutils  | `expr`              | Yes           | 62/62   | 32/32    | —        | —         | —          | 2/2     | —          | —           | 96/96   | Passing  |
| Coreutils  | `factor`            | Yes           | 26/26   | 26/26    | —        | —         | —          | 2/2     | —          | —           | 54/54   | Passing  |
| Coreutils  | `false`             | Yes           | 2/2     | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `fmt`               | Yes           | 28/28   | —        | —        | —         | —          | 2/2     | —          | —           | 30/30   | Passing  |
| Coreutils  | `fold`              | Yes           | 20/20   | 12/12    | —        | —         | —          | 2/2     | —          | —           | 34/34   | Passing  |
| Coreutils  | `groups`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `head`              | Yes           | 44/44   | 40/40    | —        | 7/7       | —          | —       | —          | 1/1         | 92/92   | Passing  |
| Coreutils  | `hostid`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `hostname`          | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Coreutils  | `id`                | Yes           | 10/10   | 10/10    | —        | —         | —          | 2/2     | —          | —           | 22/22   | Passing  |
| Coreutils  | `install`           | Yes           | 68/68   | 18/18    | —        | —         | —          | 2/2     | —          | —           | 88/88   | Passing  |
| Coreutils  | `join`              | Yes           | 44/44   | 38/38    | —        | —         | —          | 2/2     | —          | —           | 84/84   | Passing  |
| Coreutils  | `kill`              | Yes           | 14/14   | —        | —        | —         | 6/14       | 2/2     | —          | —           | 22/30   | Failing  |
| Coreutils  | `link`              | Yes           | 14/14   | 6/6      | —        | —         | —          | —       | —          | —           | 20/20   | Passing  |
| Coreutils  | `ln`                | Yes           | 32/32   | 4/4      | —        | —         | —          | 2/2     | —          | —           | 38/38   | Passing  |
| Coreutils  | `logname`           | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `ls`                | Yes           | 86/86   | 40/40    | —        | —         | —          | —       | —          | —           | 126/126 | Passing  |
| Coreutils  | `md5sum`            | Yes           | 32/32   | 32/32    | —        | —         | —          | —       | —          | —           | 64/64   | Passing  |
| Coreutils  | `mkdir`             | Yes           | 36/36   | 16/20    | —        | —         | —          | —       | —          | —           | 52/56   | Failing  |
| Coreutils  | `mkfifo`            | Yes           | 32/32   | 16/16    | —        | —         | —          | 2/2     | —          | —           | 50/50   | Passing  |
| Coreutils  | `mknod`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `mktemp`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `more`              | Yes           | —       | —        | —        | —         | 12/12      | 2/2     | —          | —           | 14/14   | Passing  |
| Coreutils  | `mv`                | Yes           | 76/76   | 28/28    | —        | —         | —          | —       | —          | —           | 104/104 | Passing  |
| Coreutils  | `nice`              | Yes           | 12/12   | —        | —        | —         | —          | 2/2     | —          | —           | 14/14   | Passing  |
| Coreutils  | `nl`                | Yes           | 32/32   | 20/24    | —        | —         | —          | 2/2     | —          | —           | 54/58   | Failing  |
| Coreutils  | `nohup`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `nproc`             | Yes           | 12/12   | 12/12    | —        | —         | —          | 2/2     | —          | —           | 26/26   | Passing  |
| Coreutils  | `numfmt`            | Yes           | 48/48   | 24/24    | —        | —         | —          | 2/2     | —          | —           | 74/74   | Passing  |
| Coreutils  | `od`                | Yes           | 40/40   | 24/24    | —        | —         | —          | 2/2     | —          | —           | 66/66   | Passing  |
| Coreutils  | `paste`             | Yes           | 30/30   | 20/20    | —        | —         | —          | —       | —          | —           | 50/50   | Passing  |
| Coreutils  | `pathchk`           | Yes           | 20/20   | 10/10    | —        | —         | —          | 2/2     | —          | —           | 32/32   | Passing  |
| Coreutils  | `pinky`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `pr`                | Yes           | 28/28   | —        | —        | —         | —          | 2/2     | —          | —           | 30/30   | Passing  |
| Coreutils  | `printenv`          | Yes           | 20/20   | 20/20    | —        | —         | —          | —       | —          | —           | 40/40   | Passing  |
| Coreutils  | `printf`            | Yes           | 26/26   | 2/2      | —        | —         | —          | —       | —          | —           | 28/28   | Passing  |
| Coreutils  | `ptx`               | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `pwd`               | Yes           | 18/18   | 4/4      | —        | —         | —          | —       | —          | —           | 22/22   | Passing  |
| Coreutils  | `readlink`          | Yes           | 32/32   | —        | —        | —         | —          | 2/2     | —          | —           | 34/34   | Passing  |
| Coreutils  | `realpath`          | Yes           | 56/56   | 26/26    | —        | —         | —          | —       | —          | —           | 82/82   | Passing  |
| Coreutils  | `rm`                | Yes           | 40/40   | 24/24    | —        | —         | —          | —       | —          | —           | 64/64   | Passing  |
| Coreutils  | `rmdir`             | Yes           | 16/16   | 2/2      | —        | —         | —          | —       | —          | —           | 18/18   | Passing  |
| Coreutils  | `seq`               | Yes           | 18/18   | 18/18    | —        | 0/1       | —          | —       | 5/5        | 1/1         | 42/43   | Failing  |
| Coreutils  | `sha1sum`           | Yes           | 28/28   | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `sha224sum`         | Yes           | 28/28   | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `sha256sum`         | Yes           | 34/34   | 34/34    | —        | —         | —          | —       | —          | —           | 68/68   | Passing  |
| Coreutils  | `sha384sum`         | Yes           | 28/28   | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `sha512sum`         | Yes           | 28/28   | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `shred`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `shuf`              | Yes           | 18/18   | 18/18    | —        | —         | —          | 2/2     | —          | —           | 38/38   | Passing  |
| Coreutils  | `sleep`             | Yes           | 2/2     | 2/2      | —        | —         | 2/2        | —       | —          | —           | 6/6     | Passing  |
| Coreutils  | `sort`              | Yes           | 120/120 | 62/62    | —        | —         | —          | —       | —          | —           | 182/182 | Passing  |
| Coreutils  | `split`             | Yes           | 54/54   | 24/26    | —        | —         | —          | 2/2     | —          | —           | 80/82   | Failing  |
| Coreutils  | `stat`              | Yes           | 38/38   | 16/18    | —        | —         | —          | 2/2     | —          | —           | 56/58   | Failing  |
| Coreutils  | `stdbuf`            | Yes           | 10/10   | —        | —        | —         | —          | 2/2     | —          | —           | 12/12   | Passing  |
| Coreutils  | `stty`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `sum`               | Yes           | 8/8     | 8/8      | —        | —         | —          | —       | —          | —           | 16/16   | Passing  |
| Coreutils  | `sync`              | Yes           | 12/12   | 10/10    | —        | —         | —          | 2/2     | —          | —           | 24/24   | Passing  |
| Coreutils  | `tac`               | Yes           | 34/34   | 12/12    | —        | —         | —          | —       | —          | —           | 46/46   | Passing  |
| Coreutils  | `tail`              | Yes           | 62/62   | 56/56    | —        | 4/4       | —          | —       | —          | —           | 122/122 | Passing  |
| Coreutils  | `tee`               | Yes           | 24/24   | 4/4      | —        | —         | —          | —       | —          | —           | 28/28   | Passing  |
| Coreutils  | `test`              | Yes           | 44/44   | 44/44    | —        | —         | —          | 2/2     | —          | —           | 90/90   | Passing  |
| Coreutils  | `timeout`           | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `touch`             | Yes           | 40/40   | 14/14    | —        | —         | —          | 2/2     | —          | —           | 56/56   | Passing  |
| Coreutils  | `tr`                | Yes           | 30/30   | 26/26    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| Coreutils  | `true`              | Yes           | 2/2     | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| Coreutils  | `truncate`          | Yes           | 42/42   | —        | —        | —         | —          | 2/2     | —          | —           | 44/44   | Passing  |
| Coreutils  | `tsort`             | Yes           | 18/18   | 18/18    | —        | —         | —          | 2/2     | —          | —           | 38/38   | Passing  |
| Coreutils  | `tty`               | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `uname`             | Yes           | 12/12   | 10/12    | —        | —         | —          | 2/2     | —          | —           | 24/26   | Failing  |
| Coreutils  | `unexpand`          | Yes           | 28/28   | 22/22    | —        | —         | —          | —       | —          | —           | 50/50   | Passing  |
| Coreutils  | `uniq`              | Yes           | 42/42   | 42/42    | —        | —         | —          | —       | —          | —           | 84/84   | Passing  |
| Coreutils  | `unlink`            | Yes           | 18/18   | 10/10    | —        | —         | —          | —       | —          | —           | 28/28   | Passing  |
| Coreutils  | `uptime`            | Yes           | —       | —        | —        | —         | 2/2        | 2/2     | —          | —           | 4/4     | Passing  |
| Coreutils  | `users`             | Yes           | 18/18   | —        | —        | —         | —          | 2/2     | —          | —           | 20/20   | Passing  |
| Coreutils  | `vdir`              | Yes           | 24/24   | 18/18    | —        | —         | —          | 2/2     | —          | —           | 44/44   | Passing  |
| Coreutils  | `wc`                | Yes           | 76/76   | 47/50    | —        | —         | —          | —       | —          | —           | 123/126 | Failing  |
| Coreutils  | `who`               | Yes           | 16/16   | —        | —        | —         | —          | 2/2     | —          | —           | 18/18   | Passing  |
| Coreutils  | `whoami`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Coreutils  | `yes`               | Yes           | 12/12   | 12/12    | —        | —         | —          | —       | —          | —           | 24/24   | Passing  |
| Findutils  | `find`              | Yes           | 54/54   | —        | —        | —         | 42/42      | —       | —          | —           | 96/96   | Passing  |
| Findutils  | `locate`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Findutils  | `updatedb`          | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Findutils  | `xargs`             | Yes           | 36/36   | —        | —        | —         | 20/20      | —       | —          | —           | 56/56   | Passing  |
| Diffutils  | `cmp`               | Yes           | 38/38   | —        | —        | —         | 4/4        | —       | —          | —           | 42/42   | Passing  |
| Diffutils  | `diff`              | Yes           | 96/96   | —        | —        | —         | 6/6        | —       | —          | —           | 102/102 | Passing  |
| Diffutils  | `diff3`             | Yes           | 28/28   | —        | —        | —         | 4/4        | —       | —          | —           | 32/32   | Passing  |
| Diffutils  | `sdiff`             | Yes           | 14/14   | —        | —        | —         | 2/2        | —       | —          | —           | 16/16   | Passing  |
| Util-linux | `blockdev`          | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `cal`               | Yes           | —       | —        | —        | —         | 44/44      | —       | —          | —           | 44/44   | Passing  |
| Util-linux | `chcpu`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `ctrlaltdel`        | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `dmesg`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `fdisk`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `fsfreeze`          | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `hexdump`           | Yes           | —       | —        | —        | —         | 42/42      | —       | —          | —           | 42/42   | Passing  |
| Util-linux | `kill`              | Yes           | 14/14   | —        | —        | —         | 6/14       | 2/2     | —          | —           | 22/30   | Failing  |
| Util-linux | `last`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `lsblk`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `lscpu`             | Yes           | —       | —        | —        | —         | 6/6        | 2/2     | —          | —           | 8/8     | Passing  |
| Util-linux | `lsipc`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `lslocks`           | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `lsmem`             | Yes           | —       | —        | —        | —         | 6/6        | 2/2     | —          | —           | 8/8     | Passing  |
| Util-linux | `lsns`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `mcookie`           | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `mesg`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `mount`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `mountpoint`        | Yes           | —       | —        | —        | —         | 18/18      | —       | —          | —           | 18/18   | Passing  |
| Util-linux | `nologin`           | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `renice`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `rev`               | Yes           | —       | —        | —        | —         | 42/42      | —       | —          | —           | 42/42   | Passing  |
| Util-linux | `setpgid`           | Yes           | —       | —        | —        | —         | 10/10      | 2/2     | —          | —           | 12/12   | Passing  |
| Util-linux | `setsid`            | Yes           | —       | —        | —        | —         | 10/10      | 2/2     | —          | —           | 12/12   | Passing  |
| Util-linux | `umount`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Util-linux | `uuidgen`           | Yes           | —       | —        | —        | —         | 18/18      | 2/2     | —          | —           | 20/20   | Passing  |
| Procps     | `free`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `hugetop`           | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `kill`              | Yes           | 14/14   | —        | —        | —         | 6/14       | 2/2     | —          | —           | 22/30   | Failing  |
| Procps     | `pgrep`             | Yes           | —       | —        | —        | —         | 24/24      | 2/2     | —          | —           | 26/26   | Passing  |
| Procps     | `pidof`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `pidwait`           | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `pkill`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `pmap`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `ps`                | Yes           | —       | —        | —        | —         | 30/30      | 2/2     | —          | —           | 32/32   | Passing  |
| Procps     | `pwdx`              | Yes           | —       | —        | —        | —         | 10/10      | 2/2     | —          | —           | 12/12   | Passing  |
| Procps     | `skill`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `slabtop`           | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `snice`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `sysctl`            | Yes           | —       | —        | —        | —         | 24/24      | —       | —          | —           | 24/24   | Passing  |
| Procps     | `tload`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `top`               | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Procps     | `uptime`            | Yes           | —       | —        | —        | —         | 2/2        | 2/2     | —          | —           | 4/4     | Passing  |
| Procps     | `vmstat`            | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `w`                 | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Procps     | `watch`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Sed        | `sed`               | Yes           | 72/72   | —        | —        | —         | 44/44      | —       | —          | —           | 116/116 | Passing  |
| Tar        | `tar`               | Yes           | —       | —        | —        | —         | 66/66      | —       | —          | —           | 66/66   | Passing  |
| Acl        | `chacl`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Acl        | `getfacl`           | Yes           | —       | —        | —        | —         | 14/14      | —       | —          | —           | 14/14   | Passing  |
| Acl        | `setfacl`           | Yes           | —       | —        | —        | —         | 22/22      | —       | —          | —           | 22/22   | Passing  |
| Hostname   | `hostname`          | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| Login      | `login`             | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Login      | `newgrp`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| Login      | `su`                | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| Grep       | `grep`              | Yes           | 202/202 | —        | —        | —         | —          | —       | —          | —           | 202/202 | Passing  |
| BusyBox    | `[`                 | Yes           | 20/20   | —        | —        | —         | —          | 2/2     | —          | —           | 22/22   | Passing  |
| BusyBox    | `[[`                | Yes           | —       | —        | —        | —         | 14/14      | —       | —          | —           | 14/14   | Passing  |
| BusyBox    | `acpid`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `add-shell`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `addgroup`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `adduser`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `adjtimex`          | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `ar`                | Yes           | —       | —        | —        | —         | 5/5        | —       | —          | —           | 5/5     | Passing  |
| BusyBox    | `arch`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `arp`               | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `arping`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ascii`             | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `ash`               | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `awk`               | Yes           | —       | —        | —        | —         | 60/60      | —       | —          | —           | 60/60   | Passing  |
| BusyBox    | `base32`            | Yes           | 26/26   | 22/22    | —        | —         | —          | —       | —          | —           | 48/48   | Passing  |
| BusyBox    | `base64`            | Yes           | 28/28   | 24/24    | —        | —         | —          | —       | —          | —           | 52/52   | Passing  |
| BusyBox    | `basename`          | Yes           | 48/48   | 48/48    | 12/12    | —         | —          | —       | 13/13      | 1/1         | 122/122 | Passing  |
| BusyBox    | `bash`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `bbconfig`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `bc`                | Yes           | —       | —        | —        | —         | 18/18      | —       | —          | —           | 18/18   | Passing  |
| BusyBox    | `beep`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `blkdiscard`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `blkid`             | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `blockdev`          | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `bootchartd`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `brctl`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `bunzip2`           | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `busybox`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `bzcat`             | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `bzip2`             | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `cal`               | Yes           | —       | —        | —        | —         | 44/44      | —       | —          | —           | 44/44   | Passing  |
| BusyBox    | `cat`               | Yes           | 48/48   | 42/42    | 1/2      | —         | 2/2        | —       | —          | —           | 93/94   | Failing  |
| BusyBox    | `chat`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `chattr`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `chcon`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `chgrp`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `chmod`             | Yes           | 44/44   | 26/26    | —        | —         | —          | 2/2     | —          | —           | 72/72   | Passing  |
| BusyBox    | `chown`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `chpasswd`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `chpst`             | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `chroot`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `chrt`              | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `chvt`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `cksum`             | Yes           | 60/60   | 26/26    | —        | —         | —          | —       | —          | —           | 86/86   | Passing  |
| BusyBox    | `clear`             | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `cmp`               | Yes           | 38/38   | —        | —        | —         | 4/4        | —       | —          | —           | 42/42   | Passing  |
| BusyBox    | `comm`              | Yes           | 30/30   | 28/28    | —        | —         | 4/4        | —       | —          | —           | 62/62   | Passing  |
| BusyBox    | `conspy`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `cp`                | Yes           | 96/96   | 34/34    | —        | —         | 18/18      | —       | —          | —           | 148/148 | Passing  |
| BusyBox    | `cpio`              | Yes           | —       | —        | —        | —         | 20/20      | —       | —          | —           | 20/20   | Passing  |
| BusyBox    | `crc32`             | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `crond`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `crontab`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `cryptpw`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `cttyhack`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `cut`               | Yes           | 56/56   | 50/50    | —        | —         | —          | —       | —          | —           | 106/106 | Passing  |
| BusyBox    | `date`              | Yes           | 68/68   | 28/28    | —        | —         | —          | 2/2     | —          | —           | 98/98   | Passing  |
| BusyBox    | `dc`                | Yes           | —       | —        | —        | —         | 12/12      | —       | —          | —           | 12/12   | Passing  |
| BusyBox    | `dd`                | Yes           | 36/36   | 36/36    | —        | —         | —          | 2/2     | —          | —           | 74/74   | Passing  |
| BusyBox    | `deallocvt`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `delgroup`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `deluser`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `depmod`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `devfsd`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `devmem`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `df`                | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `dhcprelay`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `diff`              | Yes           | 96/96   | —        | —        | —         | 6/6        | —       | —          | —           | 102/102 | Passing  |
| BusyBox    | `dirname`           | Yes           | 38/38   | 38/38    | 9/9      | —         | —          | —       | 11/11      | 1/1         | 97/97   | Passing  |
| BusyBox    | `dmesg`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `dnsd`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `dnsdomainname`     | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `dos2unix`          | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `dpkg`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `dpkg-deb`          | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `du`                | Yes           | 56/56   | 10/10    | —        | —         | —          | 2/2     | —          | —           | 68/68   | Passing  |
| BusyBox    | `dumpkmap`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `dumpleases`        | Yes           | —       | —        | —        | —         | 10/10      | —       | —          | —           | 10/10   | Passing  |
| BusyBox    | `echo`              | Yes           | 30/30   | 30/30    | —        | —         | —          | —       | 12/12      | —           | 72/72   | Passing  |
| BusyBox    | `ed`                | Yes           | —       | —        | —        | —         | 20/20      | —       | —          | —           | 20/20   | Passing  |
| BusyBox    | `egrep`             | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `eject`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `env`               | Yes           | 44/44   | 14/14    | —        | —         | —          | 2/2     | —          | —           | 60/60   | Passing  |
| BusyBox    | `envdir`            | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `envuidgid`         | Yes           | —       | —        | —        | —         | 12/12      | —       | —          | —           | 12/12   | Passing  |
| BusyBox    | `ether-wake`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `expand`            | Yes           | 26/26   | 14/14    | —        | —         | —          | —       | —          | —           | 40/40   | Passing  |
| BusyBox    | `expr`              | Yes           | 62/62   | 32/32    | —        | —         | —          | 2/2     | —          | —           | 96/96   | Passing  |
| BusyBox    | `factor`            | Yes           | 26/26   | 26/26    | —        | —         | —          | 2/2     | —          | —           | 54/54   | Passing  |
| BusyBox    | `fakeidentd`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fallocate`         | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `false`             | Yes           | 2/2     | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `fatattr`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fbset`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fbsplash`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fdflush`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fdformat`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fdisk`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `fgconsole`         | Yes           | —       | —        | —        | —         | 1/1        | —       | —          | —           | 1/1     | Passing  |
| BusyBox    | `fgrep`             | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `find`              | Yes           | 54/54   | —        | —        | —         | 42/42      | —       | —          | —           | 96/96   | Passing  |
| BusyBox    | `findfs`            | Yes           | —       | —        | —        | —         | 10/10      | —       | —          | —           | 10/10   | Passing  |
| BusyBox    | `flash_eraseall`    | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `flash_lock`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `flash_unlock`      | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `flashcp`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `flock`             | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `fold`              | Yes           | 20/20   | 12/12    | —        | —         | —          | 2/2     | —          | —           | 34/34   | Passing  |
| BusyBox    | `free`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `freeramdisk`       | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fsck`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fsck.minix`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fsfreeze`          | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `fstrim`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fsync`             | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `ftpd`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ftpget`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ftpput`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `fuser`             | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `getenforce`        | Yes           | —       | —        | —        | —         | 3/3        | —       | —          | —           | 3/3     | Passing  |
| BusyBox    | `getfattr`          | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `getopt`            | Yes           | —       | —        | —        | —         | 28/28      | —       | —          | —           | 28/28   | Passing  |
| BusyBox    | `getsebool`         | Yes           | —       | —        | —        | —         | 3/3        | —       | —          | —           | 3/3     | Passing  |
| BusyBox    | `getty`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `grep`              | Yes           | 202/202 | —        | —        | —         | —          | —       | —          | —           | 202/202 | Passing  |
| BusyBox    | `groups`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `gunzip`            | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `gzip`              | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `halt`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `hd`                | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `hdparm`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `head`              | Yes           | 44/44   | 40/40    | —        | 7/7       | —          | —       | —          | 1/1         | 92/92   | Passing  |
| BusyBox    | `hexdump`           | Yes           | —       | —        | —        | —         | 42/42      | —       | —          | —           | 42/42   | Passing  |
| BusyBox    | `hexedit`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `hostid`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `hostname`          | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `httpd`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `hush`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `hwclock`           | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `i2cdetect`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `i2cdump`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `i2cget`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `i2cset`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `i2ctransfer`       | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `id`                | Yes           | 10/10   | 10/10    | —        | —         | —          | 2/2     | —          | —           | 22/22   | Passing  |
| BusyBox    | `ifconfig`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ifdown`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ifenslave`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ifplugd`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ifup`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `inetd`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `init`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `inotifyd`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `insmod`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `install`           | Yes           | 68/68   | 18/18    | —        | —         | —          | 2/2     | —          | —           | 88/88   | Passing  |
| BusyBox    | `ionice`            | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `iostat`            | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `ip`                | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ipaddr`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ipcalc`            | Yes           | —       | —        | —        | —         | 12/12      | —       | —          | —           | 12/12   | Passing  |
| BusyBox    | `ipcrm`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ipcs`              | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `iplink`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ipneigh`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `iproute`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `iprule`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `iptunnel`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `kbd_mode`          | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `kill`              | Yes           | 14/14   | —        | —        | —         | 6/14       | 2/2     | —          | —           | 22/30   | Failing  |
| BusyBox    | `killall`           | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `killall5`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `klogd`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `last`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `less`              | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `link`              | Yes           | 14/14   | 6/6      | —        | —         | —          | —       | —          | —           | 20/20   | Passing  |
| BusyBox    | `linux32`           | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `linux64`           | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `linuxrc`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ln`                | Yes           | 32/32   | 4/4      | —        | —         | —          | 2/2     | —          | —           | 38/38   | Passing  |
| BusyBox    | `load_policy`       | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `loadfont`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `loadkmap`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `logger`            | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `login`             | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| BusyBox    | `logname`           | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `logread`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `losetup`           | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `lpd`               | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `lpq`               | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `lpr`               | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ls`                | Yes           | 86/86   | 40/40    | —        | —         | —          | —       | —          | —           | 126/126 | Passing  |
| BusyBox    | `lsattr`            | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `lsblk`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `lsmod`             | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `lsof`              | Yes           | —       | —        | —        | —         | 1/1        | —       | —          | —           | 1/1     | Passing  |
| BusyBox    | `lspci`             | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `lsscsi`            | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `lsusb`             | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `lzcat`             | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `lzma`              | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `lzop`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `lzopcat`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `makedevs`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `makemime`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `man`               | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `matchpathcon`      | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `md5sum`            | Yes           | 32/32   | 32/32    | —        | —         | —          | —       | —          | —           | 64/64   | Passing  |
| BusyBox    | `mdev`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mesg`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `microcom`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mim`               | Yes           | —       | —        | —        | —         | 16/16      | —       | —          | —           | 16/16   | Passing  |
| BusyBox    | `minips`            | Yes           | —       | —        | —        | —         | 1/1        | —       | —          | —           | 1/1     | Passing  |
| BusyBox    | `mkdir`             | Yes           | 36/36   | 16/20    | —        | —         | —          | —       | —          | —           | 52/56   | Failing  |
| BusyBox    | `mkdosfs`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mke2fs`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mkfifo`            | Yes           | 32/32   | 16/16    | —        | —         | —          | 2/2     | —          | —           | 50/50   | Passing  |
| BusyBox    | `mkfs.ext2`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mkfs.minix`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mkfs.reiser`       | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mkfs.vfat`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mknod`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `mkpasswd`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mkswap`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mktemp`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `modinfo`           | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `modprobe`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `more`              | Yes           | —       | —        | —        | —         | 12/12      | 2/2     | —          | —           | 14/14   | Passing  |
| BusyBox    | `mount`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `mountpoint`        | Yes           | —       | —        | —        | —         | 18/18      | —       | —          | —           | 18/18   | Passing  |
| BusyBox    | `mpstat`            | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `mt`                | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `mv`                | Yes           | 76/76   | 28/28    | —        | —         | —          | —       | —          | —           | 104/104 | Passing  |
| BusyBox    | `nameif`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `nanddump`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `nandwrite`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `nbd-client`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `nc`                | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `netcat`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `netstat`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `nice`              | Yes           | 12/12   | —        | —        | —         | —          | 2/2     | —          | —           | 14/14   | Passing  |
| BusyBox    | `nl`                | Yes           | 32/32   | 20/24    | —        | —         | —          | 2/2     | —          | —           | 54/58   | Failing  |
| BusyBox    | `nmeter`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `nohup`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `nologin`           | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `nproc`             | Yes           | 12/12   | 12/12    | —        | —         | —          | 2/2     | —          | —           | 26/26   | Passing  |
| BusyBox    | `nsenter`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `nslookup`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ntpd`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `nuke`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `od`                | Yes           | 40/40   | 24/24    | —        | —         | —          | 2/2     | —          | —           | 66/66   | Passing  |
| BusyBox    | `openvt`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `partprobe`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `passwd`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `paste`             | Yes           | 30/30   | 20/20    | —        | —         | —          | —       | —          | —           | 50/50   | Passing  |
| BusyBox    | `patch`             | Yes           | —       | —        | —        | —         | 36/36      | —       | —          | —           | 36/36   | Passing  |
| BusyBox    | `pgrep`             | Yes           | —       | —        | —        | —         | 24/24      | 2/2     | —          | —           | 26/26   | Passing  |
| BusyBox    | `pidof`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `ping`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ping6`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `pipe_progress`     | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `pivot_root`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `pkill`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `pmap`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `popmaildir`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `poweroff`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `powertop`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `printenv`          | Yes           | 20/20   | 20/20    | —        | —         | —          | —       | —          | —           | 40/40   | Passing  |
| BusyBox    | `printf`            | Yes           | 26/26   | 2/2      | —        | —         | —          | —       | —          | —           | 28/28   | Passing  |
| BusyBox    | `ps`                | Yes           | —       | —        | —        | —         | 30/30      | 2/2     | —          | —           | 32/32   | Passing  |
| BusyBox    | `pscan`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `pstree`            | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `pwd`               | Yes           | 18/18   | 4/4      | —        | —         | —          | —       | —          | —           | 22/22   | Passing  |
| BusyBox    | `pwdx`              | Yes           | —       | —        | —        | —         | 10/10      | 2/2     | —          | —           | 12/12   | Passing  |
| BusyBox    | `raidautorun`       | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `rdate`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `rdev`              | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `readahead`         | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `readlink`          | Yes           | 32/32   | —        | —        | —         | —          | 2/2     | —          | —           | 34/34   | Passing  |
| BusyBox    | `readprofile`       | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `realpath`          | Yes           | 56/56   | 26/26    | —        | —         | —          | —       | —          | —           | 82/82   | Passing  |
| BusyBox    | `reboot`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `reformime`         | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `remove-shell`      | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `renice`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `reset`             | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `resize`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `restorecon`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `resume`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `rev`               | Yes           | —       | —        | —        | —         | 42/42      | —       | —          | —           | 42/42   | Passing  |
| BusyBox    | `rfkill`            | Yes           | —       | —        | —        | —         | 3/3        | —       | —          | —           | 3/3     | Passing  |
| BusyBox    | `rm`                | Yes           | 40/40   | 24/24    | —        | —         | —          | —       | —          | —           | 64/64   | Passing  |
| BusyBox    | `rmdir`             | Yes           | 16/16   | 2/2      | —        | —         | —          | —       | —          | —           | 18/18   | Passing  |
| BusyBox    | `rmmod`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `route`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `rpm`               | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `rpm2cpio`          | Yes           | —       | —        | —        | —         | 10/10      | —       | —          | —           | 10/10   | Passing  |
| BusyBox    | `rtcwake`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `run-init`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `run-parts`         | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `runcon`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `runlevel`          | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `runsv`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `runsvdir`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `rx`                | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `script`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `scriptreplay`      | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `sed`               | Yes           | 72/72   | —        | —        | —         | 44/44      | —       | —          | —           | 116/116 | Passing  |
| BusyBox    | `seedrng`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `selinuxenabled`    | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `sendmail`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `seq`               | Yes           | 18/18   | 18/18    | —        | 0/1       | —          | —       | 5/5        | 1/1         | 42/43   | Failing  |
| BusyBox    | `sestatus`          | Yes           | —       | —        | —        | —         | 2/2        | —       | —          | —           | 2/2     | Passing  |
| BusyBox    | `setarch`           | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `setconsole`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `setenforce`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `setfattr`          | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `setfiles`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `setfont`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `setkeycodes`       | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `setlogcons`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `setpriv`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `setsebool`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `setserial`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `setsid`            | Yes           | —       | —        | —        | —         | 10/10      | 2/2     | —          | —           | 12/12   | Passing  |
| BusyBox    | `setuidgid`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `sh`                | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `sha1sum`           | Yes           | 28/28   | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| BusyBox    | `sha256sum`         | Yes           | 34/34   | 34/34    | —        | —         | —          | —       | —          | —           | 68/68   | Passing  |
| BusyBox    | `sha384sum`         | Yes           | 28/28   | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| BusyBox    | `sha3sum`           | Yes           | —       | —        | —        | —         | 12/12      | —       | —          | —           | 12/12   | Passing  |
| BusyBox    | `sha512sum`         | Yes           | 28/28   | 28/28    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| BusyBox    | `showkey`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `shred`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `shuf`              | Yes           | 18/18   | 18/18    | —        | —         | —          | 2/2     | —          | —           | 38/38   | Passing  |
| BusyBox    | `slattach`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `sleep`             | Yes           | 2/2     | 2/2      | —        | —         | 2/2        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `smemcap`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `softlimit`         | Yes           | —       | —        | —        | —         | 12/12      | —       | —          | —           | 12/12   | Passing  |
| BusyBox    | `sort`              | Yes           | 120/120 | 62/62    | —        | —         | —          | —       | —          | —           | 182/182 | Passing  |
| BusyBox    | `split`             | Yes           | 54/54   | 24/26    | —        | —         | —          | 2/2     | —          | —           | 80/82   | Failing  |
| BusyBox    | `ssl_client`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ssl_server`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `start-stop-daemon` | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `stat`              | Yes           | 38/38   | 16/18    | —        | —         | —          | 2/2     | —          | —           | 56/58   | Failing  |
| BusyBox    | `strings`           | Yes           | —       | —        | —        | —         | 10/10      | —       | —          | —           | 10/10   | Passing  |
| BusyBox    | `stty`              | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `su`                | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| BusyBox    | `sulogin`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `sum`               | Yes           | 8/8     | 8/8      | —        | —         | —          | —       | —          | —           | 16/16   | Passing  |
| BusyBox    | `sv`                | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `svc`               | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `svlogd`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `svok`              | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `swapoff`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `swapon`            | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `switch_root`       | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `sync`              | Yes           | 12/12   | 10/10    | —        | —         | —          | 2/2     | —          | —           | 24/24   | Passing  |
| BusyBox    | `sysctl`            | Yes           | —       | —        | —        | —         | 24/24      | —       | —          | —           | 24/24   | Passing  |
| BusyBox    | `syslogd`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `tac`               | Yes           | 34/34   | 12/12    | —        | —         | —          | —       | —          | —           | 46/46   | Passing  |
| BusyBox    | `tail`              | Yes           | 62/62   | 56/56    | —        | 4/4       | —          | —       | —          | —           | 122/122 | Passing  |
| BusyBox    | `tar`               | Yes           | —       | —        | —        | —         | 66/66      | —       | —          | —           | 66/66   | Passing  |
| BusyBox    | `taskset`           | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `tc`                | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `tcpsvd`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `tee`               | Yes           | 24/24   | 4/4      | —        | —         | —          | —       | —          | —           | 28/28   | Passing  |
| BusyBox    | `telnet`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `telnetd`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `test`              | Yes           | 44/44   | 44/44    | —        | —         | —          | 2/2     | —          | —           | 90/90   | Passing  |
| BusyBox    | `tftp`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `tftpd`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `time`              | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `timeout`           | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `top`               | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `touch`             | Yes           | 40/40   | 14/14    | —        | —         | —          | 2/2     | —          | —           | 56/56   | Passing  |
| BusyBox    | `tr`                | Yes           | 30/30   | 26/26    | —        | —         | —          | —       | —          | —           | 56/56   | Passing  |
| BusyBox    | `traceroute`        | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `traceroute6`       | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `tree`              | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `true`              | Yes           | 2/2     | 2/2      | —        | —         | —          | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `truncate`          | Yes           | 42/42   | —        | —        | —         | —          | 2/2     | —          | —           | 44/44   | Passing  |
| BusyBox    | `ts`                | Yes           | —       | —        | —        | —         | 10/10      | —       | —          | —           | 10/10   | Passing  |
| BusyBox    | `tsort`             | Yes           | 18/18   | 18/18    | —        | —         | —          | 2/2     | —          | —           | 38/38   | Passing  |
| BusyBox    | `tty`               | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `ttysize`           | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `tunctl`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `tune2fs`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ubiattach`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ubidetach`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ubimkvol`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ubirename`         | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ubirmvol`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ubirsvol`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `ubiupdatevol`      | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `udhcpc`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `udhcpc6`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `udhcpd`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `udpsvd`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `uevent`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `umount`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `uname`             | Yes           | 12/12   | 10/12    | —        | —         | —          | 2/2     | —          | —           | 24/26   | Failing  |
| BusyBox    | `uncompress`        | Yes           | —       | —        | —        | —         | 3/3        | —       | —          | —           | 3/3     | Passing  |
| BusyBox    | `unexpand`          | Yes           | 28/28   | 22/22    | —        | —         | —          | —       | —          | —           | 50/50   | Passing  |
| BusyBox    | `uniq`              | Yes           | 42/42   | 42/42    | —        | —         | —          | —       | —          | —           | 84/84   | Passing  |
| BusyBox    | `unit`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `unix2dos`          | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `unlink`            | Yes           | 18/18   | 10/10    | —        | —         | —          | —       | —          | —           | 28/28   | Passing  |
| BusyBox    | `unlzma`            | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `unlzop`            | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `unshare`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `unxz`              | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `unzip`             | Yes           | —       | —        | —        | —         | 14/14      | —       | —          | —           | 14/14   | Passing  |
| BusyBox    | `uptime`            | Yes           | —       | —        | —        | —         | 2/2        | 2/2     | —          | —           | 4/4     | Passing  |
| BusyBox    | `users`             | Yes           | 18/18   | —        | —        | —         | —          | 2/2     | —          | —           | 20/20   | Passing  |
| BusyBox    | `usleep`            | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `uudecode`          | Yes           | —       | —        | —        | —         | 10/10      | —       | —          | —           | 10/10   | Passing  |
| BusyBox    | `uuencode`          | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `uuidgen`           | Yes           | —       | —        | —        | —         | 18/18      | 2/2     | —          | —           | 20/20   | Passing  |
| BusyBox    | `vconfig`           | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `vi`                | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `vlock`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `vmstat`            | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| BusyBox    | `volname`           | Yes           | —       | —        | —        | —         | 6/6        | —       | —          | —           | 6/6     | Passing  |
| BusyBox    | `w`                 | Yes           | —       | —        | —        | —         | —          | 0/2     | —          | —           | 0/2     | Failing  |
| BusyBox    | `wall`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `watch`             | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `watchdog`          | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `wc`                | Yes           | 76/76   | 47/50    | —        | —         | —          | —       | —          | —           | 123/126 | Failing  |
| BusyBox    | `wget`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `which`             | Yes           | —       | —        | —        | —         | 8/8        | —       | —          | —           | 8/8     | Passing  |
| BusyBox    | `who`               | Yes           | 16/16   | —        | —        | —         | —          | 2/2     | —          | —           | 18/18   | Passing  |
| BusyBox    | `whoami`            | Yes           | —       | —        | —        | —         | —          | 2/2     | —          | —           | 2/2     | Passing  |
| BusyBox    | `whois`             | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
| BusyBox    | `xargs`             | Yes           | 36/36   | —        | —        | —         | 20/20      | —       | —          | —           | 56/56   | Passing  |
| BusyBox    | `xxd`               | Yes           | —       | —        | —        | —         | 38/38      | —       | —          | —           | 38/38   | Passing  |
| BusyBox    | `xz`                | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `xzcat`             | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `yes`               | Yes           | 12/12   | 12/12    | —        | —         | —          | —       | —          | —           | 24/24   | Passing  |
| BusyBox    | `zcat`              | Yes           | —       | —        | —        | —         | 4/4        | —       | —          | —           | 4/4     | Passing  |
| BusyBox    | `zcip`              | No            | —       | —        | —        | —         | —          | —       | —          | —           | —       | Untested |
