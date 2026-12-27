# SPDX-License-Identifier: Apache-2.0
"""Check standalone command resolution without a system PATH fallback."""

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

    def test_explicit_directory_skips_build(self):
        directory = Path(__file__).resolve().parent
        args = argparse.Namespace(bin=directory, no_build=False)
        with patch("commands.subprocess.run") as build:
            self.assertEqual(resolve_binary(argparse.ArgumentParser(), args), directory)
            build.assert_not_called()

    def test_rejects_a_file_as_the_command_directory(self):
        args = argparse.Namespace(bin=Path(__file__), no_build=True)
        with patch("sys.stderr"), self.assertRaises(SystemExit) as error:
            resolve_binary(argparse.ArgumentParser(), args)
        self.assertEqual(error.exception.code, 2)
