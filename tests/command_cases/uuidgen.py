# SPDX-License-Identifier: Apache-2.0
"""Compare deterministic version 3 UUIDs with util-linux."""

from corpus import Case


CASES = [
    Case("behavior", "uuidgen", "empty-name",
         args=("-n", "@dns", "-N", "", "-m"), reference="util-linux"),
    Case("behavior", "uuidgen", "dns-mixed-case",
         args=("-n", "@dns", "-N", "WwW.Example.ORG.", "-m"), reference="util-linux"),
    Case("behavior", "uuidgen", "option-like-name",
         args=("--namespace", "@url", "--name", "--random", "--md5"), reference="util-linux"),
    Case("behavior", "uuidgen", "oid-dotted",
         args=("-n", "@oid", "-N", "1.3.6.1.4.1.32473.1", "-m"), reference="util-linux"),
    Case("behavior", "uuidgen", "x500-distinguished-name",
         args=("-n", "@x500", "-N", "CN=Jane Doe,O=Example,C=US", "-m"), reference="util-linux"),
    Case("behavior", "uuidgen", "x500-dotted-alias",
         args=("--namespace", "@x.500", "--name", "CN=Jane Doe,O=Example,C=US", "--md5"),
         reference="util-linux"),
    # With the 16-byte namespace, these UTF-8 inputs total 55 and 56 bytes.
    Case("behavior", "uuidgen", "url-composed",
         args=("-n", "@url", "-N", "https://example.org/catalog/items/caf\u00e9", "-m"),
         reference="util-linux"),
    Case("behavior", "uuidgen", "url-decomposed",
         args=("-n", "@url", "-N", "https://example.org/catalog/items/cafe\u0301", "-m"),
         reference="util-linux"),
    Case("behavior", "uuidgen", "url-long-path",
         args=("--namespace", "@url", "--name", "https://example.org/" + "part/" * 64, "--md5"),
         reference="util-linux"),
]
