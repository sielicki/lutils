-- SPDX-License-Identifier: Apache-2.0
import Lutils.Chmod.Main
import Lutils.Compression.Bzip2Format
import Lutils.Compression.Gzip
import Lutils.Compression.Zstd.FSE
import Lutils.Compression.History
import Lutils.Compression.LzmaModel
import Lutils.Compression.Lzop
import Lutils.Getfacl.Main
import Lutils.Getsebool.Query
import Lutils.Hexdump.Format
import Lutils.Shared.Ascii
import Lutils.Shared.AsciiClass
import Lutils.Shared.Caret
import Lutils.Grep.Regex
import Lutils.Shared.LineEndings
import Lutils.Awk.Program
import Lutils.Xargs.Batch
import Lutils.Shared.TabColumns
import Lutils.Strings.Stream
import Lutils.Unexpand.Main
import Lutils.Shared.DateFormat
import Lutils.Shared.LinuxLoad
import Lutils.Time.Main
import Lutils.Install.Main
import Lutils.Join.Main
import Lutils.Mkfifo.Main
import Lutils.Reformime.Main
import Lutils.Setfacl.Main
import Lutils.Shared.Acl.Entries
import Lutils.Shared.LegacySum
import Lutils.Shared.BaseEncoding
import Lutils.Shared.Calculator
import Lutils.Shared.Copy
import Lutils.Shared.Dhcp.Build
import Lutils.Shared.Dhcp.Client
import Lutils.Shared.Dhcp.Field
import Lutils.Shared.Dhcp.Lease
import Lutils.Shared.Dhcp.Message
import Lutils.Shared.Dhcp.Options
import Lutils.Shared.Dhcp.Packet
import Lutils.Shared.Dhcp.Wire
import Lutils.Shared.Octal
import Lutils.Shared.Mode
import Lutils.Kill.Main
import Lutils.Shared.Hex
import Lutils.Shared.Posix
import Lutils.Shared.ProcessId
import Lutils.Shared.ProofGuard
import Lutils.Shared.Rpm
import Lutils.Shared.Tftp.Reassembly
import Lutils.Shared.TextArgs
import Lutils.Tar.Member
import Lutils.Tftpd.Access
import Lutils.Unzip.Main
import Lutils.Shared.Ubifs.Scan
import Lutils.Shared.RoundNearest
import Lutils.Shared.SideBySide
import Lutils.Shared.Sysstat
import Lutils.Usleep.Main
import Lutils.Uudecode.Main
import Lutils.Wc.Main
import Lutils.Xxd.Main

/- Import the elaborator here so its Lean compiler dependencies stay out of
the standalone commands. The theorems themselves live beside their code. -/
open scoped Lutils

#guard_proofs Lutils.Dhcp.Codec.narrow8, Lutils.Dhcp.Codec.narrow16, Lutils.Dhcp.Codec.narrow32,
  Lutils.Dhcp.Codec.exact_iff, Lutils.Dhcp.Header.size, Lutils.Dhcp.Header.roundtrip,
  Lutils.Dhcp.Header.consumed, Lutils.Dhcp.Header.hardware_length
#guard_proofs Lutils.Dhcp.Item.positive, Lutils.Dhcp.Step.roundtrip, Lutils.Dhcp.Step.lossless,
  Lutils.Dhcp.Step.truncated, Lutils.Dhcp.Field.body_bound, Lutils.Dhcp.Field.size,
  Lutils.Dhcp.Field.scan_encode, Lutils.Dhcp.Field.roundtrip, Lutils.Dhcp.Field.scan_lossless,
  Lutils.Dhcp.Field.parse_iff, Lutils.Dhcp.Field.terminated
#guard_proofs Lutils.Dhcp.Packet.roundtrip, Lutils.Dhcp.Packet.parse_iff, Lutils.Dhcp.Packet.injective,
  Lutils.Dhcp.Packet.size, Lutils.Dhcp.Packet.minimum, Lutils.Dhcp.Packet.wrong_cookie,
  Lutils.Dhcp.payload_append, Lutils.Dhcp.payload_other, Lutils.Dhcp.fragment_roundtrip,
  Lutils.Dhcp.lookup_fragment, Lutils.Dhcp.Aggregate.order, Lutils.Dhcp.Packet.plain
#guard_proofs Lutils.Dhcp.Schedule.forever_iff, Lutils.Dhcp.Schedule.exact_expiration,
  Lutils.Dhcp.Schedule.defaults, Lutils.Dhcp.Schedule.bound_iff, Lutils.Dhcp.Schedule.renewing_iff,
  Lutils.Dhcp.Schedule.rebinding_iff, Lutils.Dhcp.Schedule.expired_iff, Lutils.Dhcp.Schedule.expired_stays,
  Lutils.Dhcp.retry_bounds, Lutils.Dhcp.retry_last_minute, Lutils.Dhcp.backoff_bounds
#guard_proofs Lutils.Dhcp.Kind.roundtrip, Lutils.Dhcp.Kind.unique, Lutils.Dhcp.Kind.reply_iff,
  Lutils.Dhcp.optional_absent, Lutils.Dhcp.optional_exact, Lutils.Dhcp.readIPs_encode,
  Lutils.Dhcp.addresses_roundtrip, Lutils.Dhcp.maxSize_iff
#guard_proofs Lutils.Dhcp.selecting_iff, Lutils.Dhcp.rebooting_iff, Lutils.Dhcp.extending_iff,
  Lutils.Dhcp.Parameters.request_iff, Lutils.Dhcp.Parameters.offer_requires_lease,
  Lutils.Dhcp.Message.checked, Lutils.Dhcp.Message.roundtrip, Lutils.Dhcp.Message.parse_iff,
  Lutils.Dhcp.Message.wire_bounds, Lutils.Dhcp.Message.server_iff
#guard_proofs Lutils.Dhcp.emit_lookup, Lutils.Dhcp.sending_size, Lutils.Dhcp.sending_preserves,
  Lutils.Dhcp.relay_first, Lutils.Dhcp.nak_broadcast, Lutils.Dhcp.configured_unicast
#guard_proofs Lutils.Dhcp.Attempt.request_xid, Lutils.Dhcp.Attempt.extension_fields,
  Lutils.Dhcp.Attempt.renewal_server, Lutils.Dhcp.State.current_iff, Lutils.Dhcp.State.no_expired,
  Lutils.Dhcp.State.expire_bound, Lutils.Dhcp.State.expire_pending, Lutils.Dhcp.State.rebind_due,
  Lutils.Dhcp.State.malformed, Lutils.Dhcp.State.wrong_xid, Lutils.Dhcp.State.wrong_client,
  Lutils.Dhcp.State.wrong_hardware, Lutils.Dhcp.State.bound_ignores, Lutils.Dhcp.State.conflict_wait,
  Lutils.Dhcp.State.waiting_quiet, Lutils.Dhcp.State.release_forgets
#guard_proofs Lutils.Dhcp.State.grant_live, Lutils.Dhcp.State.initial_probe,
  Lutils.Dhcp.State.extension_keeps_address, Lutils.Dhcp.State.select_offer,
  Lutils.Dhcp.State.wrong_server, Lutils.Dhcp.State.nak_stops

#guard_proofs Lutils.Chmod.parse_ok, Lutils.Chmod.report_changes_iff
#guard_proofs Lutils.Getfacl.body_length
#guard_proofs Lutils.Getsebool.validNames_iff, Lutils.Getsebool.parseQuery_after_terminator, Lutils.Getsebool.parseBit_iff, Lutils.Getsebool.renderState_iff
#guard_proofs Lutils.Ascii.Control.ofByte_byte, Lutils.Ascii.Control.byte_injective, Lutils.Ascii.control_not_printable
#guard_proofs Lutils.Ascii.Class.mem_members, Lutils.Ascii.case_nonAscii
#guard_proofs Lutils.Caret.key_printable, Lutils.Caret.key_involutive, Lutils.Caret.append_bounds
#guard_proofs Lutils.Hexdump.signedWord_bounds
#guard_proofs Lutils.Strings.isRunByte_control, Lutils.Strings.step_valid, Lutils.Strings.pending_lt
#guard_proofs Lutils.LineEndings.convert_append, Lutils.LineEndings.convert_twice
#guard_proofs Lutils.Ascii.Control.escape_roundtrip, Lutils.Ascii.toUpper_idempotent, Lutils.Awk.upper_idempotent
#guard_proofs Lutils.TabUtf8.seen_le_two, Lutils.Xargs.argvBytes_cons
#guard_proofs Lutils.TabColumnState.advance_ascii, Lutils.TabColumnState.advance_le, Lutils.unexpandFinish_noPending
#guard_proofs Lutils.grepClass_span, Lutils.GrepAtom.literal_accepts_self
#guard_proofs Lutils.Calendar.weekdayOfEpochDay_periodic, Lutils.Calendar.clock_exact, Lutils.Calendar.clock_eq_iff
#guard_proofs Lutils.Time.secondParts_exact, Lutils.Time.clockParts_exact
#guard_proofs Lutils.Linux.elapsedParts_exact, Lutils.formatNanos_length
#guard_proofs Lutils.Install.permissions_override
#guard_proofs Lutils.Install.comparable_regular
#guard_proofs Lutils.Compression.Bzip2Format.msbShift_involutive
#guard_proofs Lutils.Compression.Gzip.matchSlot_exact, Lutils.Compression.Deflate.byteAfterBits_bounds
#guard_proofs Lutils.Compression.LzmaModel.directBits_split, Lutils.Compression.LzmaModel.distanceSlot_fits
#guard_proofs Lutils.Compression.LzmaModel.distance_roundtrip, Lutils.Compression.Zstd.bytesForBits_bounds
#guard_proofs Lutils.Compression.Lzo.offset_repack, Lutils.Compression.Lzop.block_index_valid
#guard_proofs Lutils.Compression.copyMatch_size, Lutils.Compression.copyMatch_prefix
#guard_proofs Lutils.Compression.copyMatch_repeats
#guard_proofs Lutils.Compression.LzmaModel.adapt_bounds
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
#guard_proofs Lutils.Calculator.validExponent_toNat, Lutils.TextApplet.parseDimension_bounds
#guard_proofs Lutils.ProcessId.valid_iff
#guard_proofs Lutils.Kill.listedName_status, Lutils.Hex.parseLower_valid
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
#guard_proofs Lutils.Octal.parse_bounded_iff, Lutils.Octal.escapeByte_consumed
#guard_proofs Lutils.UuFormat.digit_roundtrip, Lutils.UuFormat.sextets_roundtrip
#guard_proofs Lutils.Uudecode.decodeGroups_size
#guard_proofs Lutils.wcNewlineCount_eq_count, Lutils.wcSpace_exact, Lutils.wcSpace_unicode, Lutils.WcCounts.total_column
#guard_proofs Lutils.Xxd.includeName_chars
#guard_proofs Lutils.roundHalfEven_half, Lutils.SideBySide.layout_tab_aligned
#guard_proofs Lutils.roundNearest_bounds, Lutils.roundNearest_le
#guard_proofs Lutils.Sysstat.hundredths_error, Lutils.Sysstat.hundredths_le, Lutils.Usleep.sleepMillis_bounds
#guard_proofs Lutils.Xxd.first_row_error
#guard_proofs Lutils.Setfacl.removeAll_masked
#guard_proofs Lutils.LegacySum.bsdBlocks_bounds, Lutils.LegacySum.sysvBlocks_bounds
#guard_proofs Lutils.BaseEncoding.invalidDigit_outside_alphabet, Lutils.BaseEncoding.packZ85_roundtrip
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
#guard_proofs Lutils.Tftp.blockPayload_fits, Lutils.Tftp.payload_final_iff
#guard_proofs Lutils.Tftp.accept_iff
#guard_proofs Lutils.Tftp.duplicate_acked
#guard_proofs Lutils.Tftp.final_short
#guard_proofs Lutils.Tftp.full_not_final
#guard_proofs Lutils.Tftp.acknowledges_iff
#guard_proofs Lutils.Tftp.old_ack_no_progress
#guard_proofs Lutils.Tftp.locked_peer_iff
#guard_proofs Lutils.Tftp.other_host_rejected
#guard_proofs Lutils.Tftp.wait_bounded, Lutils.Tftp.dally_bounded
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
#guard_proofs Lutils.Tftp.path_components_safe
#guard_proofs Lutils.Tftp.no_parent_reference
#guard_proofs Lutils.Tftp.read_only
