-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Lzo.Decode
import Lutils.Compression.Lzo.Encode

namespace Lutils.Compression.Lzo

-- Identical low opcodes change meaning after a short or a long run.
#guard parseInstruction ⟨#[1, 0, 65]⟩ .shortRun 0 == some (.copy ⟨1, 2⟩ "A".toUTF8, 3)
#guard parseInstruction ⟨#[1, 0, 65]⟩ .longRun 0 == some (.copy ⟨2049, 3⟩ "A".toUTF8, 3)
#guard parseInstruction ⟨#[1, 0, 65]⟩ .noLiterals 0 == none
#guard parseInstruction ⟨#[1, 1, 2, 3, 4]⟩ .noLiterals 0 ==
  some (.literals ⟨#[1, 2, 3, 4]⟩, 5)
#guard parseInstruction ⟨#[18, 4, 0]⟩ .noLiterals 0 == some (.copy ⟨16385, 4⟩ ByteArray.empty, 3)
#guard parseInstruction ⟨#[31, 255, 255, 1, 2, 3]⟩ .noLiterals 0 ==
  some (.copy ⟨49151, 9⟩ ⟨#[1, 2, 3]⟩, 6)
#guard parseInstruction ⟨#[17, 0, 0]⟩ .initial 0 == some (.stop, 3)
#guard parseInstruction ⟨#[32, 0, 0]⟩ .longRun 0 == none

#guard ["", "a", "abc", "abcd", "aaaaa", "hello hello hello!", "abababababaXabababababa"].all
  fun s => (decode (encode s.toUTF8) s.toUTF8.size).toOption == some s.toUTF8

end Lutils.Compression.Lzo
