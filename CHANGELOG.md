# Changelog

## Unreleased — candidate implementation

- Added per-token accounting for funded amounts and outstanding liabilities. Activated beneficiary claims have no deadline, reclamation, or sweep path.
- The unadopted settlement candidate now rejects proof-mode sources without
  deployed code or a valid supported response, and checks source availability
  before activation and on every withdrawal. The current source mode is combined
  with the immutable operation floor and caller minimum, so a later change to
  Required can require proofs for existing claims. Source outages block
  withdrawals until service resumes. A caller may request a stricter mode.
- Added an independent, non-upgradeable EVM entitlement-settlement candidate with deployment-scoped claim commitments, an immutable per-operation proof-mode floor, exact-transfer custody, pre-activation refunds, single-use withdrawals and liability closure. The candidate profile and vectors are explicitly unadopted pending cross-language review by the canonical allocation owner.
- Added shared three-member odd-width candidate vectors across Clojure, Rust and Solidity, including duplicate-last node and proof-sibling checks. This extends regression coverage without adopting or changing the candidate commitment profile.
- Changed the unadopted candidate constructor to require a sealed PRF genesis anchor and an independently derived expected root; it rejects unsealed, mismatched-root, wrong-chain and runtime-mismatched anchors, then uses the root read back from that anchor for commitment verification.
