"""Check standalone and multicall command resolution without a system PATH fallback."""

import argparse
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from commands import command, registered_utilities, resolve_binary


class CommandTests(unittest.TestCase):
    def test_directory_selects_only_the_named_executable(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            (directory / "[").touch(mode=0o755)
            (directory / "[.repo_mapping").touch(mode=0o755)
            (directory / "[.runfiles_manifest").touch(mode=0o755)
            (directory / "data").touch()
            (directory / "bin.runfiles").mkdir()
            self.assertEqual(registered_utilities(directory), {"["})
            (directory / "untracked.repo_mapping").touch(mode=0o755)
            self.assertEqual(registered_utilities(directory), {"[", "untracked.repo_mapping"})
            self.assertEqual(command(directory, "["), [str(directory / "[")])
            self.assertEqual(command(directory, "cat"), [str(directory / "cat")])
            for name in ("", ".", "..", "../cat", "/bin/cat"):
                with self.subTest(name=name), self.assertRaises(ValueError):
                    command(directory, name)

    def test_explicit_path_skips_build_and_preserves_multicall_arguments(self):
        binary = Path(__file__).resolve()
        args = argparse.Namespace(bin=binary, no_build=False)
        with patch("commands.subprocess.run") as build:
            self.assertEqual(resolve_binary(argparse.ArgumentParser(), args), binary)
            build.assert_not_called()
        self.assertEqual(command(binary, "cat"), [str(binary), "cat"])
        with patch("commands.subprocess.check_output", return_value="cat\nls\n") as listing:
            self.assertEqual(registered_utilities(binary), {"cat", "ls"})
            listing.assert_called_once_with([str(binary), "--list"], text=True)
