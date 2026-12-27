-- SPDX-License-Identifier: Apache-2.0
namespace Lutils

/-- Select the first defined, nonempty setting in decreasing priority order. -/
def selectLocale : List (Option String) → String
  | [] => "C"
  | none :: rest => selectLocale rest
  | some name :: rest => if name = "" then selectLocale rest else name

/-- Lower-priority variables never override an explicit, nonempty setting. -/
theorem selectLocale_first (name : String) (rest : List (Option String)) (h : name ≠ "") :
    selectLocale (some name :: rest) = name := by
  simp [selectLocale, h]

theorem selectLocale_nonempty (settings : List (Option String)) : selectLocale settings ≠ "" := by
  induction settings with
  | nil => decide
  | cons value rest ih =>
    cases value with
    | none => exact ih
    | some name =>
      by_cases h : name = ""
      · simpa [selectLocale, h] using ih
      · rw [selectLocale_first _ _ h]
        exact h

#guard selectLocale [some "", none, some "C.UTF-8"] == "C.UTF-8"
#guard selectLocale [none, some "POSIX", some "C.UTF-8"] == "POSIX"
#guard selectLocale [none, some "", none] == "C"

def ctypeLocale : IO String := do
  return selectLocale [← IO.getEnv "LC_ALL", ← IO.getEnv "LC_CTYPE", ← IO.getEnv "LANG"]

/-- Select UTF-8 processing for the non-C locales supported by lutils. -/
def unicodeLocale : IO Bool := do
  let locale ← ctypeLocale
  return locale != "C" && locale != "POSIX"

end Lutils
