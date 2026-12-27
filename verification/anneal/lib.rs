// SPDX-License-Identifier: Apache-2.0
// One extraction with set-ID bits and a restrictive process mask.
pub fn extract_mode() -> u64 {
    let archived = 0o6755_u64;
    let mask = 0o027_u64;
    archived & 0o777 & !mask
}
