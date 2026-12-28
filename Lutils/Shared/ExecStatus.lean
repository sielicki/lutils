-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.ExecStatus

/-- The wrapper failed before it could run the requested command. -/
def wrapperFailed : UInt32 := 125
def cannotInvoke : UInt32 := 126
def notFound : UInt32 := 127

/-- Standard shell statuses for an unsuccessful command launch. -/
def ofError : IO.Error → UInt32
  | .noFileOrDirectory .. => notFound
  | _ => cannotInvoke

#guard wrapperFailed == 125
#guard ofError (.noFileOrDirectory "cmd" 2 "") == 127
#guard ofError (.permissionDenied (some "cmd") 13 "") == 126
#guard ofError (.userError "invalid executable") == 126

end Lutils.ExecStatus
