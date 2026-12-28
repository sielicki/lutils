-- SPDX-License-Identifier: Apache-2.0
import Lutils.Chmod.Main
import Lutils.Compression.History
import Lutils.Compression.Lzop
import Lutils.Getfacl.Main
import Lutils.Getsebool.Query
import Lutils.Install.Main
import Lutils.Join.Main
import Lutils.Mkfifo.Main
import Lutils.Reformime.Main
import Lutils.Setfacl.Main
import Lutils.Shared.Acl.Entries
import Lutils.Shared.BaseEncoding
import Lutils.Shared.Copy
import Lutils.Shared.Mode
import Lutils.Shared.Posix
import Lutils.Shared.ProofGuard
import Lutils.Shared.Rpm
import Lutils.Shared.Tftp.Reassembly
import Lutils.Tar.Member
import Lutils.Unzip.Main
import Lutils.Shared.Ubifs.Scan
import Lutils.Uudecode.Main
import Lutils.Wc.Main
import Lutils.Xxd.Main

/- Import the elaborator here so its Lean compiler dependencies stay out of
the standalone commands. The theorems themselves live beside their code. -/
open scoped Lutils

#guard_proofs Lutils.Chmod.parse_ok, Lutils.Chmod.report_changes_iff
#guard_proofs Lutils.Getfacl.body_length
#guard_proofs Lutils.Getsebool.validNames_iff, Lutils.Getsebool.parseQuery_after_terminator, Lutils.Getsebool.parseBit_iff, Lutils.Getsebool.renderState_iff
#guard_proofs Lutils.Install.permissions_override
#guard_proofs Lutils.Install.comparable_regular
#guard_proofs Lutils.Compression.copyMatch_size, Lutils.Compression.copyMatch_prefix
#guard_proofs Lutils.Compression.copyMatch_repeats
#guard_proofs Lutils.Compression.Lzo.short_context, Lutils.Compression.Lzo.copy_valid
#guard_proofs Lutils.Compression.Lzo.instruction_size, Lutils.Compression.Lzo.step_bounded
#guard_proofs Lutils.Compression.Lzo.decoded_size, Lutils.Compression.Lzo.extension_exact
#guard_proofs Lutils.Compression.Lzo.offset_roundtrip, Lutils.Compression.Lzo.findMatch_sound
#guard_proofs Lutils.Compression.Lzop.adler32_fits, Lutils.Compression.Lzop.validBlock_bounds
#guard_proofs Lutils.Join.selectField_at, Lutils.Join.splitRun_exact
#guard_proofs Lutils.Mkfifo.permissions_ok
#guard_proofs Lutils.Reformime.Part.plainName
#guard_proofs Lutils.Acl.maskBits_iff, Lutils.Acl.readId_writeId
#guard_proofs Lutils.CopyMode.permissions_changed_owner
#guard_proofs Lutils.Mode.Action.outside_scope, Lutils.Mode.Action.masked_add
#guard_proofs Lutils.Mode.Spec.outside_scope
#guard_proofs Lutils.Posix.parseProcessId_iff, Lutils.Posix.parsePriority_iff, Lutils.Posix.parseSignalNumber_iff
#guard_proofs Lutils.Posix.Launch.argv_nonempty
#guard_proofs Lutils.Rpm.Table.entry_bounds
#guard_proofs Lutils.Ubifs.Wire.slice_bounds, Lutils.Ubifs.Wire.read_write
#guard_proofs Lutils.Ubifs.Kind.ofCode_code, Lutils.Ubifs.Frame.readAt_valid
#guard_proofs Lutils.Ubifs.Key.word_parts, Lutils.Ubifs.maskHash_range, Lutils.Ubifs.DataBlock.end_bound
#guard_proofs Lutils.Ubifs.BranchTable.bounds, Lutils.Ubifs.Geometry.target_bounds
#guard_proofs Lutils.Ubifs.Orphans.word_parts, Lutils.Ubifs.align8_bounds, Lutils.Ubifs.Located.progress
#guard_proofs Lutils.Ubifs.Volume.readAt_bounds
#guard_proofs Lutils.Tar.permissions_bit, Lutils.Tar.permissions_bound
#guard_proofs Lutils.Unzip.Member.contents_valid
#guard_proofs Lutils.Uudecode.decodeGroups_size
#guard_proofs Lutils.wcNewlineCount_eq_count, Lutils.wcSpace_exact, Lutils.wcSpace_unicode, Lutils.WcCounts.total_column
#guard_proofs Lutils.Xxd.includeName_chars
#guard_proofs Lutils.Xxd.first_row_error
#guard_proofs Lutils.Setfacl.removeAll_masked
#guard_proofs Lutils.BaseEncoding.alphabet_nodup, Lutils.BaseEncoding.pack64_roundtrip,
  Lutils.BaseEncoding.pack32_roundtrip, Lutils.BaseEncoding.blockTail_size

-- Protocol theorems must be independent of native evaluation.
#guard_proofs Lutils.Tftp.word_roundtrip
#guard_proofs Lutils.Tftp.fault_code_injective
#guard_proofs Lutils.Tftp.decode_encode_ack
#guard_proofs Lutils.Tftp.decode_encode_data
#guard_proofs Lutils.Tftp.ack_exact_length
#guard_proofs Lutils.Tftp.blockSize_valid
#guard_proofs Lutils.Tftp.seconds_valid
#guard_proofs Lutils.Tftp.accepted_block
#guard_proofs Lutils.Tftp.accepted_timeout
#guard_proofs Lutils.Tftp.upload_size_exact
#guard_proofs Lutils.Tftp.download_size_query
#guard_proofs Lutils.Tftp.netascii_roundtrip
#guard_proofs Lutils.Tftp.localBytes_append
#guard_proofs Lutils.Tftp.text_roundtrip
#guard_proofs Lutils.Tftp.serial_periodic
#guard_proofs Lutils.Tftp.serial_successor_ne
#guard_proofs Lutils.Tftp.last_block_bounds
#guard_proofs Lutils.Tftp.accept_iff
#guard_proofs Lutils.Tftp.duplicate_acked
#guard_proofs Lutils.Tftp.final_short
#guard_proofs Lutils.Tftp.full_not_final
#guard_proofs Lutils.Tftp.acknowledges_iff
#guard_proofs Lutils.Tftp.old_ack_no_progress
#guard_proofs Lutils.Tftp.locked_peer_iff
#guard_proofs Lutils.Tftp.other_host_rejected
#guard_proofs Lutils.Tftp.wait_bounded
#guard_proofs Lutils.Tftp.read_fallback
#guard_proofs Lutils.Tftp.write_fallback
#guard_proofs Lutils.Tftp.final_size
#guard_proofs Lutils.Tftp.received_bounded
#guard_proofs Lutils.Tftp.duplicate_never_delivered
#guard_proofs Lutils.Tftp.advance_progress
#guard_proofs Lutils.Tftp.old_ack_wait
#guard_proofs Lutils.Tftp.deliver_exact
#guard_proofs Lutils.Tftp.reassemble_prefix
#guard_proofs Lutils.Tftp.transfer_roundtrip
