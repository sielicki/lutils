<!-- SPDX-License-Identifier: Apache-2.0 -->
# Anneal permission experiment

This isolated [Anneal](https://github.com/google/anneal/tree/anneal-v0.2.0-alpha.19)
experiment checks the captured MIR of one Rust function on x86-64 glibc Linux.
The function models tar extracting mode `06755` with umask `0027`. The
independent Lean specification requires termination with mode `0750`.
The negative control keeps the set-ID bits and should fail verification.

The scope is one concrete input pair. It excludes the production C++,
other modes, system calls, FFI, compilation to machine code, and other targets.
See Anneal's [trust model](https://github.com/google/anneal/blob/anneal-v0.2.0-alpha.19/docs/trust-model.md).
The proof adapts its [scalar starter](https://github.com/google/anneal/tree/anneal-v0.2.0-alpha.19/trusted/cargo-anneal/assets/scalar)
under Apache-2.0. Anneal supplies its own compiler and Lean SDK.

Run the Anneal workflow manually or change files here in a PR. Inspect
the receipt artifact for the selected scope, assumptions and containment
backend. Installation time and verification time are reported separately.
The normal lutils build and verification report have no Rust dependency.
