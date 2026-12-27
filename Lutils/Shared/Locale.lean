-- SPDX-License-Identifier: Apache-2.0
namespace Lutils

/-- Select UTF-8 processing for the non-C locales supported by lutils. -/
def unicodeLocale : IO Bool := do
  let all ← IO.getEnv "LC_ALL"
  let ctype ← IO.getEnv "LC_CTYPE"
  let lang ← IO.getEnv "LANG"
  let locale := (([all, ctype, lang] : List (Option String)).filterMap id).find? (!·.isEmpty)
    |>.getD "C"
  return locale != "C" && locale != "POSIX"

end Lutils
