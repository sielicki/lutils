-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Mode

/-- All permission and special bits, excluding the file type. -/
def permissionMask : Nat := 0o7777

/-- Execute permission for owner, group and other. -/
def executeMask : Nat := 0o111

end Lutils.Mode
