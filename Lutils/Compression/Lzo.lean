-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Lzo.Encode

namespace Lutils.Compression.Lzo

#guard ["", "a", "abc", "abcd", "aaaaa", "hello hello hello!", "abababababaXabababababa"].all
  fun s => (decode (encode s.toUTF8) s.toUTF8.size).toOption == some s.toUTF8

end Lutils.Compression.Lzo
