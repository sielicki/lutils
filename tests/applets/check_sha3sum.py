# SPDX-License-Identifier: Apache-2.0
import hashlib
import subprocess
import sys


for width in (224, 256, 384, 512):
    rate = 200 - width // 4
    for length in (0, 1, rate - 1, rate, rate + 1, 2 * rate - 1, 3 * rate + 7):
        data = bytes(n % 256 for n in range(length))
        result = subprocess.run([sys.argv[1], "sha3sum", "-a", str(width)], input=data,
                                capture_output=True, timeout=10)
        expected = hashlib.new(f"sha3_{width}", data).hexdigest().encode() + b"  -\n"
        assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result
bad = subprocess.run([sys.argv[1], "sha3sum", "-a", "0"], capture_output=True, timeout=5)
assert bad.returncode and bad.stderr and not bad.stdout, bad
