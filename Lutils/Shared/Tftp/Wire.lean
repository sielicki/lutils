-- SPDX-License-Identifier: Apache-2.0
/- RFC 1350 and RFC 2347 wire format. All multi-byte words are big endian.
The option layer decides which extensions to accept. -/
namespace Lutils.Tftp

abbrev Word := Fin UInt16.size
abbrev Fields := List (String × String)

/-- RFC 2347 limits the whole request, including its two-byte opcode. -/
def maxRequestBytes : Nat := 512
private def opcodeBytes : Nat := 2

/-- RFC 2348 limits the DATA payload, excluding the opcode and block number. -/
def maxBlockBytes : Nat := 65464

inductive Direction where
  | read
  | write
  deriving BEq, DecidableEq

inductive Mode where
  | octet
  | netascii
  deriving BEq, DecidableEq

def Mode.name : Mode → String
  | .octet => "octet"
  | .netascii => "netascii"

structure Request where
  direction : Direction
  filename : String
  mode : Mode := .octet
  options : Fields := []
  deriving BEq

/-- Preserve unrecognized error codes received from independent peers. -/
inductive Packet where
  | request (req : Request)
  | data (block : Word) (bytes : ByteArray)
  | ack (block : Word)
  | error (code : Word) (message : String)
  | oack (options : Fields)
  deriving BEq

inductive Fault where
  | undefined | missing | access | full | illegal | unknownId | exists | noUser | negotiation
  deriving BEq, DecidableEq

def Fault.code : Fault → Word
  | .undefined => 0
  | .missing => 1
  | .access => 2
  | .full => 3
  | .illegal => 4
  | .unknownId => 5
  | .exists => 6
  | .noUser => 7
  | .negotiation => 8

def Fault.message : Fault → String
  | .undefined => "Transfer failed"
  | .missing => "File not found"
  | .access => "Access violation"
  | .full => "Disk full or allocation exceeded"
  | .illegal => "Illegal TFTP operation"
  | .unknownId => "Unknown transfer ID"
  | .exists => "File already exists"
  | .noUser => "No such user"
  | .negotiation => "Option negotiation failed"

def Fault.packet (f : Fault) : Packet := .error f.code f.message

def high (w : Word) : UInt8 := UInt8.ofNat (w.val / UInt8.size)
def low (w : Word) : UInt8 := UInt8.ofNat w.val

def word (hi lo : UInt8) : Word :=
  ⟨hi.toNat * UInt8.size + lo.toNat, by
    have := UInt8.toNat_lt hi
    have := UInt8.toNat_lt lo
    simp [UInt8.size, UInt16.size]
    omega⟩

theorem word_roundtrip (w : Word) : word (high w) (low w) = w := by
  apply Fin.ext
  change w.val / UInt8.size % UInt8.size * UInt8.size + w.val % UInt8.size = w.val
  have fits : w.val / UInt8.size < UInt8.size :=
    (Nat.div_lt_iff_lt_mul (by decide : 0 < UInt8.size)).mpr w.isLt
  rw [Nat.mod_eq_of_lt fits, Nat.div_add_mod']

theorem fault_code_injective (x y : Fault) : x.code = y.code ↔ x = y := by
  cases x <;> cases y <;> decide

def validField (s : String) : Bool :=
  !s.isEmpty && s.toList.all fun c => ' ' ≤ c && c ≤ '~'

private def field (s : String) : List UInt8 := s.toUTF8.data.toList ++ [0]

private def pairs (opts : Fields) : List UInt8 :=
  opts.flatMap fun (k, v) => field k ++ field v

-- RFC 1350 and RFC 2347 opcodes all have a zero high byte. Share the
-- low bytes between encoding and pattern matching on incoming packets.
@[match_pattern] private abbrev Opcode.rrq : UInt8 := 1
@[match_pattern] private abbrev Opcode.wrq : UInt8 := 2
@[match_pattern] private abbrev Opcode.data : UInt8 := 3
@[match_pattern] private abbrev Opcode.ack : UInt8 := 4
@[match_pattern] private abbrev Opcode.error : UInt8 := 5
@[match_pattern] private abbrev Opcode.oack : UInt8 := 6

def Packet.encodeList : Packet → List UInt8
  | .request r =>
    let op := if r.direction == .read then Opcode.rrq else Opcode.wrq
    [0, op] ++ field r.filename ++ field r.mode.name ++ pairs r.options
  | .data n bytes => 0 :: Opcode.data :: high n :: low n :: bytes.data.toList
  | .ack n => [0, Opcode.ack, high n, low n]
  | .error code msg => 0 :: Opcode.error :: high code :: low code :: field msg
  | .oack opts => 0 :: Opcode.oack :: pairs opts

def Packet.encode (p : Packet) : ByteArray := ⟨p.encodeList.toArray⟩

private def fields (bytes : List UInt8) : Except Fault (List String) := do
  -- Apply the same field budget to requests, OACK and ERROR text.
  unless bytes.length ≤ maxRequestBytes - opcodeBytes do throw .illegal
  let some text := String.fromUTF8? ⟨bytes.toArray⟩ | throw .illegal
  let "" :: rev := (text.splitOn "\x00").reverse | throw .illegal
  return rev.reverse

/-- RFC 2347 option names are case insensitive and must occur at most once. -/
private def options (xs : List String) : Except Fault Fields :=
  go [] xs
where
  go (acc : Fields) : List String → Except Fault Fields
    | [] => .ok acc.reverse
    | [_] => .error .negotiation
    | key :: value :: rest =>
      let k := key.toLower
      if validField key && validField value && !(acc.any (·.1 == k)) then
        go ((k, value) :: acc) rest
      else .error .negotiation

private def request (dir : Direction) (bytes : List UInt8) : Except Fault Packet := do
  let name :: mode :: rest ← fields bytes | throw .illegal
  unless validField name do throw .illegal
  let mode ← match mode.toLower with
    | "octet" => pure Mode.octet
    | "netascii" => pure Mode.netascii
    | _ => throw Fault.illegal
  return .request ⟨dir, name, mode, ← options rest⟩

def decodeList : List UInt8 → Except Fault Packet
  | 0 :: Opcode.rrq :: xs => request .read xs
  | 0 :: Opcode.wrq :: xs => request .write xs
  | 0 :: Opcode.data :: a :: b :: xs =>
    if xs.length ≤ maxBlockBytes then .ok (.data (word a b) ⟨xs.toArray⟩) else .error .illegal
  | [0, Opcode.ack, a, b] => .ok (.ack (word a b))
  | 0 :: Opcode.error :: a :: b :: xs => do
    let [msg] ← fields xs | throw .illegal
    unless msg.isEmpty || validField msg do throw .illegal
    return .error (word a b) msg
  | 0 :: Opcode.oack :: xs => do
    let opts ← options (← fields xs)
    if opts.isEmpty then throw .negotiation
    return .oack opts
  | _ => .error .illegal

def decode (bytes : ByteArray) : Except Fault Packet := decodeList bytes.data.toList

theorem decode_encode_ack (n : Word) : decode (Packet.ack n).encode = .ok (.ack n) := by
  simp [decode, Packet.encode, Packet.encodeList, decodeList, Opcode.ack, word_roundtrip]

theorem decode_encode_data (n : Word) (bytes : ByteArray) (h : bytes.size ≤ 65464) :
    decode (Packet.data n bytes).encode = .ok (.data n bytes) := by
  simp [decode, Packet.encode, Packet.encodeList, decodeList, Opcode.data, word_roundtrip, maxBlockBytes, h]

theorem ack_exact_length (n : Word) (extra : UInt8) (more : List UInt8) :
    decodeList ((Packet.ack n).encodeList ++ extra :: more) = .error .illegal := by
  simp [Packet.encodeList, decodeList, Opcode.ack]

#guard validField " ~" && !validField "\x1f" && !validField "\x7f"
-- The opcode, "octet" and two NULs add nine bytes to the filename.
#guard
  let requestFits := fun n =>
    let name := String.ofList (List.replicate n 'x')
    (decode (Packet.request ⟨.read, name, .octet, []⟩).encode).toOption.isSome
  requestFits 503 && !requestFits 504
#guard (Packet.ack 0x1234).encode == ByteArray.mk #[0, 4, 18, 52]
#guard (decodeList [0, 4, 0]).toOption.isNone
#guard (decodeList [0, 9]).toOption.isNone
#guard (decodeList [0, 1, 65, 0, 0]).toOption.isNone
#guard (decodeList [0, 5, 0, 1, 97]).toOption.isNone
#guard (decodeList [0, 6]).toOption.isNone
#guard (decode (Packet.oack [("Blksize", "8"), ("BLKSIZE", "8")]).encode).toOption.isNone
#guard (decode (Packet.request ⟨.read, "file", .octet, [("BLKSIZE", "512")]⟩).encode).toOption ==
  some (.request ⟨.read, "file", .octet, [("blksize", "512")]⟩)
#guard (decode (Packet.request ⟨.write, "out", .netascii, []⟩).encode).toOption ==
  some (.request ⟨.write, "out", .netascii, []⟩)
#guard (decode (Fault.unknownId.packet.encode)).toOption == some (.error 5 "Unknown transfer ID")

end Lutils.Tftp
