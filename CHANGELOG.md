# Changelog

## Unreleased — candidate implementation

- The unadopted settlement candidate now rejects proof-mode sources without
  deployed code or a valid supported response, and checks source availability
  before activation. The source remains a runtime dependency for withdrawals;
  a later outage can still block withdrawal and has no recovery path in this
  candidate profile.
- Added an independent, non-upgradeable EVM entitlement-settlement candidate with deployment-scoped claim commitments, an immutable per-operation proof-mode floor, exact-transfer custody, pre-activation refunds, single-use withdrawals and liability closure. The candidate profile and vectors are explicitly unadopted pending cross-language review by the canonical allocation owner.
- Added shared three-member odd-width candidate vectors across Clojure, Rust and Solidity, including duplicate-last node and proof-sibling checks. This extends regression coverage without adopting or changing the candidate commitment profile.
- Changed the unadopted candidate constructor to require a sealed PRF genesis anchor and an independently derived expected root; it rejects unsealed, mismatched-root, wrong-chain and runtime-mismatched anchors, then uses the root read back from that anchor for commitment verification.
