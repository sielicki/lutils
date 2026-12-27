-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Terminal

/-- Portable flag names in the order of the termios table in devices.cpp. -/
inductive Flag where
  | echo | echoe | echok | icanon | iexten | isig | echonl | noflsh | tostop
  | ignbrk | igncr | inlcr | istrip | ixoff | parmrk | brkint | icrnl | ixon
  | opost | onlcr
  deriving BEq

/-- Window size on standard input, in rows and columns. -/
@[extern "lu_tty_size"] opaque size : IO (Nat × Nat)
@[extern "lu_tty_flags"] opaque flags : IO (Array Flag)

/-- Apply both lists to a single termios snapshot, preserving all other settings. -/
@[extern "lu_tty_set"] opaque updateFlags (enable disable : @& Array Flag) : IO Unit

end Lutils.Terminal
