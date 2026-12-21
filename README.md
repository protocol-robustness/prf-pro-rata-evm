# prf-pro-rata-evm

Independent Solidity implementation of a narrow pro-rata entitlement settlement capability.

## Current status

This repository is a local implementation candidate. It is not released, deployed, or qualified. The deployment-scoped claim profile remains unadopted. Its candidate roots and three-member odd-width tree are now independently reproduced by Clojure, Rust and Solidity tests; semantic adoption and deployment qualification remain separate decisions.

The implementation is written independently. It does not import `prf-evm` contracts or implementation code. `test/BucketWithdrawalConformance.t.sol` exercises three committed beneficiary claims through permissionless callers in all six claim orders, checks pre-activation and duplicate rejection, and covers payout rollback/retry plus a reentrant token callback. This is local conformance evidence, not a production gas bound.

## Ownership boundary

- `prf-pro-rata-allocation` owns normative allocation semantics and shared Clojure/Rust conformance vectors.
- `prf-pro-rata-evm` owns this Solidity settlement implementation and its EVM-specific verification tests.
- `prf-evm` may integrate through a narrow adapter. This repository must not depend on `prf-evm`.
- Source authentication, reserve policy, verifier admission, governance implementation and deployment qualification remain outside this repository.

The entitlement table proves membership in a committed table; it does not prove the allocation is fair or that the underlying claim population is complete. Those claims require the allocation validator or an admitted proof from their owning systems.

## Candidate behavior

`ProRataEntitlementSettlementV2` is non-upgradeable and currently provides:

- operation creation with an immutable minimum proof mode;
- exact-token funding and pre-activation refund;
- activation and liability accounting;
- one-time, deployment-scoped entitlement withdrawal;
- per-token accounting of funded amounts and outstanding liabilities;
- exact sender/recipient token-delta checks and retry after transfer failure;
- a mutable proof-mode source read on every withdrawal, combined with the operation floor and caller minimum.

The candidate leaf binds the profile version, `block.chainid`, the PRF `chain-instance-genesis.v1` root, `address(this)`, token address, operation and allocation roots, entitlement index and identity, beneficiary, amount, policy profile, and immutable minimum proof mode. The table opening additionally binds its salt. Construction now requires a sealed genesis contract, an independently derived expected canonical root, matching execution chain ID, and a live runtime hash equal to the hash sealed by that genesis contract. The settlement stores the root read from the anchor and uses that exact immutable value for operation commitments. The expected root must come from PRF's canonical derivation and verified seal workflow; this Solidity check cannot establish the provenance of a caller-supplied expected root by itself.

The proof-mode source must return a valid value at activation and on each withdrawal. Its current mode is combined with the immutable operation floor and the caller's requested minimum. A later change to `Required` can make retained allocation proofs necessary for already activated claims. If the source is unavailable, withdrawals fail until it is available again; this liveness dependency is an explicit candidate limitation. A caller may request a stricter mode for an individual withdrawal.

The initial implementation has no proxy support, reserve, proof registry, or governance engine. Withdrawals remain publicly observable: beneficiary, amount, calldata opening and timing are not private.

Activated beneficiary claims have no deadline, reclamation or sweep path. The operation closes only after every committed entitlement is claimed and the outstanding liability reaches zero.

## Candidate vector

The candidate fixtures use fixed inputs and compare table and allocation roots against independently computed Foundry `cast abi-encode` and `cast keccak` values. The three-member fixture also checks leaves, ordered pairs, duplicate-last nodes, member roots, envelopes and proof siblings across Clojure, Rust and Solidity. These are regression vectors for this candidate implementation, **not adopted canonical vectors**. The profile remains subject to semantic-owner adoption; matching vectors do not authenticate the constructor-supplied genesis root or qualify a deployment.

## Checks

```sh
forge fmt --check
forge test
```

The current tests cover rejection of unsealed genesis, expected-root substitution, wrong execution chain and genesis runtime mismatch, plus substitution of the chain-instance root, chain ID, allocator, asset, operation, allocation binding, entitlement index and identity, beneficiary, amount, policy, proof floor and profile domain. They also reject a legacy source-bound V2 claim root, exercise a three-leaf odd-width Merkle proof (including rejection of an incorrect duplicate-last sibling), test the pre-activation Required-to-Requested downgrade case, exact-transfer rollback and retry, and pre-activation refund. These candidate tests validate the readback binding against a test genesis interface; an end-to-end run against the deployed PRF genesis-seal gate and its actual contract remains required for deployment qualification.
