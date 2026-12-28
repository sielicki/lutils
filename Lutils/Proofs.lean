-- SPDX-License-Identifier: Apache-2.0
import Lutils.Chmod.Main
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
import Lutils.Shared.Dhcp.Build
import Lutils.Shared.Dhcp.Client
import Lutils.Shared.Dhcp.Field
import Lutils.Shared.Dhcp.Lease
import Lutils.Shared.Dhcp.Message
import Lutils.Shared.Dhcp.Options
import Lutils.Shared.Dhcp.Packet
import Lutils.Shared.Dhcp.Wire
import Lutils.Shared.Mode
import Lutils.Shared.Posix
import Lutils.Shared.ProofGuard
import Lutils.Shared.Rpm
import Lutils.Tar.Member
import Lutils.Unzip.Main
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
#guard_proofs Lutils.Install.permissions_override
#guard_proofs Lutils.Install.comparable_regular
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
#guard_proofs Lutils.Tar.permissions_bit, Lutils.Tar.permissions_bound
#guard_proofs Lutils.Unzip.Member.contents_valid
#guard_proofs Lutils.Uudecode.decodeGroups_size
#guard_proofs Lutils.wcNewlineCount_eq_count, Lutils.wcSpace_exact, Lutils.wcSpace_unicode, Lutils.WcCounts.total_column
#guard_proofs Lutils.Xxd.includeName_chars
#guard_proofs Lutils.Xxd.first_row_error
#guard_proofs Lutils.Setfacl.removeAll_masked
#guard_proofs Lutils.BaseEncoding.alphabet_nodup, Lutils.BaseEncoding.pack64_roundtrip,
  Lutils.BaseEncoding.pack32_roundtrip, Lutils.BaseEncoding.blockTail_size
