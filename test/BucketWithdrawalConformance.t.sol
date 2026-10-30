// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.33;

import {ProRataEntitlementSettlementV2} from "../src/ProRataEntitlementSettlementV2.sol";
import {IProRataSettlementToken} from "../src/IProRataSettlementToken.sol";
import {
    SettlementTestToken,
    SettlementTestModeSource,
    SettlementTestGenesisAnchor
} from "./ProRataEntitlementSettlementV2.t.sol";

contract PermissionlessBucketClaimSubmitter {
    function submit(
        ProRataEntitlementSettlementV2 settlement,
        bytes32 operationId,
        ProRataEntitlementSettlementV2.Opening calldata opening,
        bytes32[] calldata tableSiblings
    ) external {
        bytes32[] memory noAllocationProof = new bytes32[](0);
        settlement.withdraw(
            operationId,
            opening,
            tableSiblings,
            false,
            noAllocationProof,
            ProRataEntitlementSettlementV2.ProofMode.Requested
        );
    }
}

contract BucketReentrantSettlementToken is IProRataSettlementToken {
    mapping(address => uint256) public override balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    ProRataEntitlementSettlementV2 private _settlement;
    bytes32 private _operationId;
    ProRataEntitlementSettlementV2.Opening private _opening;
    bytes32[] private _tableSiblings;
    bool public callbackAttempted;
    bool public callbackAccepted;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function configureReentry(
        ProRataEntitlementSettlementV2 settlement,
        bytes32 operationId,
        ProRataEntitlementSettlementV2.Opening calldata opening,
        bytes32[] calldata tableSiblings
    ) external {
        _settlement = settlement;
        _operationId = operationId;
        _opening = opening;
        delete _tableSiblings;
        for (uint256 i; i < tableSiblings.length; ++i) {
            _tableSiblings.push(tableSiblings[i]);
        }
    }

    function transfer(address to, uint256 amount) external override returns (bool) {
        _move(msg.sender, to, amount);
        if (!callbackAttempted && address(_settlement) != address(0)) {
            callbackAttempted = true;
            bytes32[] memory noAllocationProof = new bytes32[](0);
            (callbackAccepted,) = address(_settlement)
                .call(
                    abi.encodeCall(
                        ProRataEntitlementSettlementV2.withdraw,
                        (
                            _operationId,
                            _opening,
                            _tableSiblings,
                            false,
                            noAllocationProof,
                            ProRataEntitlementSettlementV2.ProofMode.Requested
                        )
                    )
                );
        }
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external override returns (bool) {
        uint256 approved = allowance[from][msg.sender];
        require(approved >= amount, "allowance");
        allowance[from][msg.sender] = approved - amount;
        _move(from, to, amount);
        return true;
    }

    function _move(address from, address to, uint256 amount) private {
        require(balanceOf[from] >= amount, "balance");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
    }
}

    contract DisableableBucketActivationAuthority {
        bool public available = true;

        function createFundAndActivate(
            ProRataEntitlementSettlementV2 settlement,
            SettlementTestToken token,
            bytes32 operationId,
            bytes32 bindingRoot,
            bytes32 tableRoot,
            bytes32 claimRoot,
            bytes32 policyProfile,
            uint256 amount,
            uint256 entitlementCount
        ) external {
            require(available, "authority unavailable");
            settlement.createOperation(
                operationId,
                bindingRoot,
                tableRoot,
                claimRoot,
                policyProfile,
                token,
                amount,
                entitlementCount,
                ProRataEntitlementSettlementV2.ProofMode.Requested
            );
            require(token.approve(address(settlement), amount), "approval failed");
            settlement.fund(operationId);
            settlement.activate(operationId);
        }

        function disable() external {
            available = false;
        }
    }

    contract BucketWithdrawalConformanceTest {
        bytes32 private constant GENESIS_ROOT = 0x88c4d0ca7ce42120b8059a6a4f894be3a8d8c563e5d228b5fd067932fe2aad73;
        bytes32 private constant OPERATION_ID = keccak256("bucket-withdrawal-ordering-v1");
        bytes32 private constant BINDING_ROOT = keccak256("bucket-economic-binding-v1");
        bytes32 private constant POLICY_PROFILE = keccak256("requested-claim-policy-v1");
        uint256 private constant TOTAL_AMOUNT = 11;
        bytes32 private constant PROFILE_DOMAIN = keccak256("prf.pro-rata-entitlement.deployment-scoped.v2");
        bytes32 private constant TABLE_LEAF_DOMAIN = keccak256("prf.pro-rata-entitlement.table-leaf.v2");
        bytes32 private constant TABLE_NODE_DOMAIN = keccak256("prf.pro-rata-entitlement.table-node.v2");
        bytes32 private constant TABLE_ROOT_DOMAIN = keccak256("prf.pro-rata-entitlement.table-root.v2");
        bytes32 private constant CLAIM_LEAF_DOMAIN = keccak256("prf.pro-rata-entitlement.claim-leaf.v2");
        bytes32 private constant CLAIM_NODE_DOMAIN = keccak256("prf.pro-rata-entitlement.claim-node.v2");
        bytes32 private constant CLAIM_ROOT_DOMAIN = keccak256("prf.pro-rata-entitlement.claim-root.v2");

        function testThreeBucketClaimsCloseForEveryOrdering() external {
            _runOrdering(0, 1, 2);
            _runOrdering(0, 2, 1);
            _runOrdering(1, 0, 2);
            _runOrdering(1, 2, 0);
            _runOrdering(2, 0, 1);
            _runOrdering(2, 1, 0);
        }

        function testClaimsRejectBeforeActivationInCreatedAndFundedStates() external {
            SettlementTestToken token = new SettlementTestToken();
            SettlementTestModeSource proofModeSource = new SettlementTestModeSource();
            SettlementTestGenesisAnchor anchor = new SettlementTestGenesisAnchor(
                GENESIS_ROOT, block.chainid, true, false
            );
            ProRataEntitlementSettlementV2 settlement =
                new ProRataEntitlementSettlementV2(address(this), anchor, GENESIS_ROOT, proofModeSource);
            ProRataEntitlementSettlementV2.Opening[] memory openings = _openings();
            bytes32[] memory tableLeaves = new bytes32[](3);
            bytes32[] memory claimLeaves = new bytes32[](3);
            for (uint256 i; i < openings.length; ++i) {
                tableLeaves[i] = _leaf(settlement, token, openings[i], true);
                claimLeaves[i] = _leaf(settlement, token, openings[i], false);
            }

            settlement.createOperation(
                OPERATION_ID,
                BINDING_ROOT,
                _root(tableLeaves, TABLE_NODE_DOMAIN, TABLE_ROOT_DOMAIN),
                _root(claimLeaves, CLAIM_NODE_DOMAIN, CLAIM_ROOT_DOMAIN),
                POLICY_PROFILE,
                token,
                TOTAL_AMOUNT,
                3,
                ProRataEntitlementSettlementV2.ProofMode.Requested
            );
            PermissionlessBucketClaimSubmitter submitter = new PermissionlessBucketClaimSubmitter();
            (bool createdClaimAccepted,) = address(submitter)
                .call(
                    abi.encodeCall(
                        PermissionlessBucketClaimSubmitter.submit,
                        (settlement, OPERATION_ID, openings[0], _siblings(tableLeaves, 0))
                    )
                );
            require(!createdClaimAccepted, "claim succeeded before funding");
            require(
                settlement.operation(OPERATION_ID).status == ProRataEntitlementSettlementV2.Status.Created,
                "pre-funding claim changed operation state"
            );
            require(settlement.totalCustodiedLiability(address(token)) == 0, "pre-funding claim created liability");
            require(!settlement.consumedClaimIdentity(OPERATION_ID, openings[0].claimIdentity), "claim was consumed");

            token.mint(address(this), TOTAL_AMOUNT);
            token.approve(address(settlement), TOTAL_AMOUNT);
            settlement.fund(OPERATION_ID);
            (bool fundedClaimAccepted,) = address(submitter)
                .call(
                    abi.encodeCall(
                        PermissionlessBucketClaimSubmitter.submit,
                        (settlement, OPERATION_ID, openings[0], _siblings(tableLeaves, 0))
                    )
                );
            require(!fundedClaimAccepted, "claim succeeded before activation");
            require(
                settlement.operation(OPERATION_ID).status == ProRataEntitlementSettlementV2.Status.Funded,
                "pre-activation claim changed operation state"
            );
            require(settlement.operation(OPERATION_ID).outstandingLiability == 0, "pre-activation claim created debt");
            require(
                settlement.totalCustodiedLiability(address(token)) == TOTAL_AMOUNT,
                "pre-activation claim changed custody liability"
            );
            require(token.balanceOf(address(settlement)) == TOTAL_AMOUNT, "pre-activation claim moved custody");
            require(token.balanceOf(openings[0].beneficiary) == 0, "pre-activation claim paid a beneficiary");
            require(!settlement.consumedClaimIdentity(OPERATION_ID, openings[0].claimIdentity), "claim was consumed");
        }

        function testSettlementCannotBeExecutableBucketBeneficiary() external {
            SettlementTestToken token = new SettlementTestToken();
            SettlementTestModeSource proofModeSource = new SettlementTestModeSource();
            SettlementTestGenesisAnchor anchor = new SettlementTestGenesisAnchor(
                GENESIS_ROOT, block.chainid, true, false
            );
            ProRataEntitlementSettlementV2 settlement =
                new ProRataEntitlementSettlementV2(address(this), anchor, GENESIS_ROOT, proofModeSource);
            ProRataEntitlementSettlementV2.Opening memory opening = ProRataEntitlementSettlementV2.Opening(
                0, keccak256("self-beneficiary-claim"), address(settlement), 1, keccak256("self-beneficiary-salt")
            );
            bytes32 tableLeaf = _leaf(settlement, token, opening, true);
            bytes32 claimLeaf = _leaf(settlement, token, opening, false);
            bytes32 tableRoot = keccak256(abi.encode(TABLE_ROOT_DOMAIN, tableLeaf, uint256(1), uint256(1)));
            bytes32 claimRoot = keccak256(abi.encode(CLAIM_ROOT_DOMAIN, claimLeaf, uint256(1), uint256(1)));
            settlement.createOperation(
                OPERATION_ID,
                BINDING_ROOT,
                tableRoot,
                claimRoot,
                POLICY_PROFILE,
                token,
                1,
                1,
                ProRataEntitlementSettlementV2.ProofMode.Requested
            );
            token.mint(address(this), 1);
            token.approve(address(settlement), 1);
            settlement.fund(OPERATION_ID);
            settlement.activate(OPERATION_ID);

            PermissionlessBucketClaimSubmitter submitter = new PermissionlessBucketClaimSubmitter();
            bytes32[] memory noSiblings = new bytes32[](0);
            (bool accepted,) = address(submitter)
                .call(
                    abi.encodeCall(
                        PermissionlessBucketClaimSubmitter.submit, (settlement, OPERATION_ID, opening, noSiblings)
                    )
                );

            require(!accepted, "settlement self-beneficiary claim succeeded");
            require(
                !settlement.consumedClaimIdentity(OPERATION_ID, opening.claimIdentity),
                "rejected self-beneficiary claim was consumed"
            );
            require(settlement.operation(OPERATION_ID).outstandingLiability == 1, "rejection changed liability");
            require(settlement.totalCustodiedLiability(address(token)) == 1, "rejection changed custody liability");
            require(token.balanceOf(address(settlement)) == 1, "rejection moved settlement custody");
        }

        function testBeneficiaryClaimsRemainLiveAfterActivationAuthorityDisables() external {
            SettlementTestToken token = new SettlementTestToken();
            SettlementTestModeSource proofModeSource = new SettlementTestModeSource();
            SettlementTestGenesisAnchor anchor = new SettlementTestGenesisAnchor(
                GENESIS_ROOT, block.chainid, true, false
            );
            DisableableBucketActivationAuthority authority = new DisableableBucketActivationAuthority();
            ProRataEntitlementSettlementV2 settlement =
                new ProRataEntitlementSettlementV2(address(authority), anchor, GENESIS_ROOT, proofModeSource);
            ProRataEntitlementSettlementV2.Opening[] memory openings = _openings();
            bytes32[] memory tableLeaves = new bytes32[](3);
            bytes32[] memory claimLeaves = new bytes32[](3);
            for (uint256 i; i < openings.length; ++i) {
                tableLeaves[i] = _leaf(settlement, token, openings[i], true);
                claimLeaves[i] = _leaf(settlement, token, openings[i], false);
            }

            token.mint(address(authority), TOTAL_AMOUNT);
            authority.createFundAndActivate(
                settlement,
                token,
                OPERATION_ID,
                BINDING_ROOT,
                _root(tableLeaves, TABLE_NODE_DOMAIN, TABLE_ROOT_DOMAIN),
                _root(claimLeaves, CLAIM_NODE_DOMAIN, CLAIM_ROOT_DOMAIN),
                POLICY_PROFILE,
                TOTAL_AMOUNT,
                3
            );
            require(
                settlement.totalCustodiedLiability(address(token)) == TOTAL_AMOUNT,
                "activated custody liability missing"
            );
            authority.disable();
            require(!authority.available(), "activation authority remains available");

            PermissionlessBucketClaimSubmitter submitter = new PermissionlessBucketClaimSubmitter();
            for (uint256 i; i < openings.length; ++i) {
                submitter.submit(settlement, OPERATION_ID, openings[i], _siblings(tableLeaves, i));
                require(
                    settlement.totalCustodiedLiability(address(token))
                        == settlement.operation(OPERATION_ID).outstandingLiability,
                    "authority-independent claim changed custody accounting incorrectly"
                );
            }

            require(
                token.balanceOf(address(0xaAaAaAaaAaAaAaaAaAAAAAAAAaaaAaAaAaaAaaAa)) == 2,
                "first beneficiary was blocked"
            );
            require(
                token.balanceOf(address(0xbBbBBBBbbBBBbbbBbbBbbbbBBbBbbbbBbBbbBBbB)) == 4,
                "second beneficiary was blocked"
            );
            require(
                token.balanceOf(address(0xCcCCccccCCCCcCCCCCCcCcCccCcCCCcCcccccccC)) == 5,
                "third beneficiary was blocked"
            );
            require(
                settlement.operation(OPERATION_ID).status == ProRataEntitlementSettlementV2.Status.Closed,
                "claims did not close after authority became unavailable"
            );
            require(settlement.operation(OPERATION_ID).outstandingLiability == 0, "liability remains after claims");
        }

        function _runOrdering(uint256 first, uint256 second, uint256 third) private {
            SettlementTestToken token = new SettlementTestToken();
            SettlementTestModeSource proofModeSource = new SettlementTestModeSource();
            SettlementTestGenesisAnchor anchor = new SettlementTestGenesisAnchor(
                GENESIS_ROOT, block.chainid, true, false
            );
            ProRataEntitlementSettlementV2 settlement =
                new ProRataEntitlementSettlementV2(address(this), anchor, GENESIS_ROOT, proofModeSource);

            ProRataEntitlementSettlementV2.Opening[] memory openings = _openings();
            bytes32[] memory tableLeaves = new bytes32[](3);
            bytes32[] memory claimLeaves = new bytes32[](3);
            for (uint256 i; i < openings.length; ++i) {
                tableLeaves[i] = _leaf(settlement, token, openings[i], true);
                claimLeaves[i] = _leaf(settlement, token, openings[i], false);
            }

            settlement.createOperation(
                OPERATION_ID,
                BINDING_ROOT,
                _root(tableLeaves, TABLE_NODE_DOMAIN, TABLE_ROOT_DOMAIN),
                _root(claimLeaves, CLAIM_NODE_DOMAIN, CLAIM_ROOT_DOMAIN),
                POLICY_PROFILE,
                token,
                TOTAL_AMOUNT,
                3,
                ProRataEntitlementSettlementV2.ProofMode.Requested
            );
            PermissionlessBucketClaimSubmitter preActivationSubmitter = new PermissionlessBucketClaimSubmitter();
            (bool preActivationAccepted,) = address(preActivationSubmitter)
                .call(
                    abi.encodeCall(
                        PermissionlessBucketClaimSubmitter.submit,
                        (settlement, OPERATION_ID, openings[0], _siblings(tableLeaves, 0))
                    )
                );
            require(!preActivationAccepted, "beneficiary claim succeeded before activation");
            require(
                token.balanceOf(address(0xaAaAaAaaAaAaAaaAaAAAAAAAAaaaAaAaAaaAaaAa)) == 0,
                "pre-activation claim transferred tokens"
            );

            token.mint(address(this), TOTAL_AMOUNT);
            token.approve(address(settlement), TOTAL_AMOUNT);
            settlement.fund(OPERATION_ID);
            settlement.activate(OPERATION_ID);
            require(
                settlement.totalCustodiedLiability(address(token)) == TOTAL_AMOUNT, "initial bucket liability mismatch"
            );

            PermissionlessBucketClaimSubmitter submitter0 = new PermissionlessBucketClaimSubmitter();
            PermissionlessBucketClaimSubmitter submitter1 = new PermissionlessBucketClaimSubmitter();
            PermissionlessBucketClaimSubmitter submitter2 = new PermissionlessBucketClaimSubmitter();
            PermissionlessBucketClaimSubmitter[3] memory submitters = [submitter0, submitter1, submitter2];
            uint256[3] memory order = [first, second, third];
            for (uint256 i; i < order.length; ++i) {
                uint256 index = order[i];
                submitters[i].submit(settlement, OPERATION_ID, openings[index], _siblings(tableLeaves, index));
                if (i == 0) {
                    (bool duplicateAccepted,) = address(submitters[0])
                        .call(
                            abi.encodeCall(
                                PermissionlessBucketClaimSubmitter.submit,
                                (settlement, OPERATION_ID, openings[index], _siblings(tableLeaves, index))
                            )
                        );
                    require(!duplicateAccepted, "duplicate claim succeeded");
                    require(
                        settlement.operation(OPERATION_ID).outstandingLiability
                            == TOTAL_AMOUNT - openings[index].amount,
                        "duplicate rejection changed liability"
                    );
                    require(
                        settlement.totalCustodiedLiability(address(token)) == TOTAL_AMOUNT - openings[index].amount,
                        "duplicate rejection changed custody liability"
                    );
                }
                require(
                    settlement.totalCustodiedLiability(address(token))
                        == settlement.operation(OPERATION_ID).outstandingLiability,
                    "claim did not reconcile custody liability"
                );
            }

            require(
                token.balanceOf(address(0xaAaAaAaaAaAaAaaAaAAAAAAAAaaaAaAaAaaAaaAa)) == 2,
                "bucket 0 did not receive exact amount"
            );
            require(
                token.balanceOf(address(0xbBbBBBBbbBBBbbbBbbBbbbbBBbBbbbbBbBbbBBbB)) == 4,
                "bucket 1 did not receive exact amount"
            );
            require(
                token.balanceOf(address(0xCcCCccccCCCCcCCCCCCcCcCccCcCCCcCcccccccC)) == 5,
                "bucket 2 did not receive exact amount"
            );
            require(
                settlement.operation(OPERATION_ID).status == ProRataEntitlementSettlementV2.Status.Closed,
                "all claims did not close operation"
            );
            require(settlement.operation(OPERATION_ID).outstandingLiability == 0, "liability remains after claims");
            require(settlement.totalCustodiedLiability(address(token)) == 0, "custody liability remains after claims");
        }

        function testPayoutFailureDoesNotBlockOtherClaimsAndCanRetry() external {
            SettlementTestToken token = new SettlementTestToken();
            SettlementTestModeSource proofModeSource = new SettlementTestModeSource();
            SettlementTestGenesisAnchor anchor = new SettlementTestGenesisAnchor(
                GENESIS_ROOT, block.chainid, true, false
            );
            ProRataEntitlementSettlementV2 settlement =
                new ProRataEntitlementSettlementV2(address(this), anchor, GENESIS_ROOT, proofModeSource);
            ProRataEntitlementSettlementV2.Opening[] memory openings = _openings();
            bytes32[] memory tableLeaves = new bytes32[](3);
            bytes32[] memory claimLeaves = new bytes32[](3);
            for (uint256 i; i < openings.length; ++i) {
                tableLeaves[i] = _leaf(settlement, token, openings[i], true);
                claimLeaves[i] = _leaf(settlement, token, openings[i], false);
            }
            settlement.createOperation(
                OPERATION_ID,
                BINDING_ROOT,
                _root(tableLeaves, TABLE_NODE_DOMAIN, TABLE_ROOT_DOMAIN),
                _root(claimLeaves, CLAIM_NODE_DOMAIN, CLAIM_ROOT_DOMAIN),
                POLICY_PROFILE,
                token,
                TOTAL_AMOUNT,
                3,
                ProRataEntitlementSettlementV2.ProofMode.Requested
            );
            token.mint(address(this), TOTAL_AMOUNT);
            token.approve(address(settlement), TOTAL_AMOUNT);
            settlement.fund(OPERATION_ID);
            settlement.activate(OPERATION_ID);
            require(
                settlement.totalCustodiedLiability(address(token)) == TOTAL_AMOUNT, "initial bucket liability mismatch"
            );

            PermissionlessBucketClaimSubmitter submitter = new PermissionlessBucketClaimSubmitter();
            token.setFeeEnabled(true);
            (bool failedPayoutAccepted,) = address(submitter)
                .call(
                    abi.encodeCall(
                        PermissionlessBucketClaimSubmitter.submit,
                        (settlement, OPERATION_ID, openings[0], _siblings(tableLeaves, 0))
                    )
                );
            require(!failedPayoutAccepted, "inexact token payout succeeded");
            require(
                !settlement.consumedClaimIdentity(OPERATION_ID, openings[0].claimIdentity),
                "failed payout consumed claim"
            );
            require(
                settlement.operation(OPERATION_ID).outstandingLiability == TOTAL_AMOUNT,
                "failed payout changed liability"
            );
            require(
                settlement.totalCustodiedLiability(address(token)) == TOTAL_AMOUNT,
                "failed payout changed custody liability"
            );
            require(
                token.balanceOf(address(0xaAaAaAaaAaAaAaaAaAAAAAAAAaaaAaAaAaaAaaAa)) == 0,
                "failed payout left partial transfer"
            );

            token.setFeeEnabled(false);
            submitter.submit(settlement, OPERATION_ID, openings[1], _siblings(tableLeaves, 1));
            submitter.submit(settlement, OPERATION_ID, openings[2], _siblings(tableLeaves, 2));
            require(
                token.balanceOf(address(0xbBbBBBBbbBBBbbbBbbBbbbbBBbBbbbbBbBbbBBbB)) == 4,
                "second bucket claim failed after payout error"
            );
            require(
                token.balanceOf(address(0xCcCCccccCCCCcCCCCCCcCcCccCcCCCcCcccccccC)) == 5,
                "third bucket claim failed after payout error"
            );
            require(
                settlement.operation(OPERATION_ID).outstandingLiability == 2, "other claims changed wrong liability"
            );
            require(
                settlement.totalCustodiedLiability(address(token)) == 2, "other claims misreported custody liability"
            );

            submitter.submit(settlement, OPERATION_ID, openings[0], _siblings(tableLeaves, 0));
            require(
                token.balanceOf(address(0xaAaAaAaaAaAaAaaAaAAAAAAAAaaaAaAaAaaAaaAa)) == 2,
                "failed claim was not retryable"
            );
            require(
                settlement.operation(OPERATION_ID).status == ProRataEntitlementSettlementV2.Status.Closed,
                "retry did not close operation"
            );
            require(settlement.operation(OPERATION_ID).outstandingLiability == 0, "retry left liability");
            require(settlement.totalCustodiedLiability(address(token)) == 0, "retry left custody liability");
        }

        function testReentrantClaimCallbackCannotConsumeOrPayTwice() external {
            BucketReentrantSettlementToken token = new BucketReentrantSettlementToken();
            SettlementTestModeSource proofModeSource = new SettlementTestModeSource();
            SettlementTestGenesisAnchor anchor = new SettlementTestGenesisAnchor(
                GENESIS_ROOT, block.chainid, true, false
            );
            ProRataEntitlementSettlementV2 settlement =
                new ProRataEntitlementSettlementV2(address(this), anchor, GENESIS_ROOT, proofModeSource);
            ProRataEntitlementSettlementV2.Opening[] memory openings = _openings();
            bytes32[] memory tableLeaves = new bytes32[](3);
            bytes32[] memory claimLeaves = new bytes32[](3);
            for (uint256 i; i < openings.length; ++i) {
                tableLeaves[i] = _leaf(settlement, token, openings[i], true);
                claimLeaves[i] = _leaf(settlement, token, openings[i], false);
            }
            settlement.createOperation(
                OPERATION_ID,
                BINDING_ROOT,
                _root(tableLeaves, TABLE_NODE_DOMAIN, TABLE_ROOT_DOMAIN),
                _root(claimLeaves, CLAIM_NODE_DOMAIN, CLAIM_ROOT_DOMAIN),
                POLICY_PROFILE,
                token,
                TOTAL_AMOUNT,
                3,
                ProRataEntitlementSettlementV2.ProofMode.Requested
            );
            token.mint(address(this), TOTAL_AMOUNT);
            token.approve(address(settlement), TOTAL_AMOUNT);
            settlement.fund(OPERATION_ID);
            settlement.activate(OPERATION_ID);
            require(
                settlement.totalCustodiedLiability(address(token)) == TOTAL_AMOUNT, "initial bucket liability mismatch"
            );
            token.configureReentry(settlement, OPERATION_ID, openings[0], _siblings(tableLeaves, 0));

            PermissionlessBucketClaimSubmitter submitter = new PermissionlessBucketClaimSubmitter();
            submitter.submit(settlement, OPERATION_ID, openings[0], _siblings(tableLeaves, 0));
            require(token.callbackAttempted(), "token callback was not attempted");
            require(!token.callbackAccepted(), "reentrant claim succeeded");
            require(
                settlement.consumedClaimIdentity(OPERATION_ID, openings[0].claimIdentity), "outer claim not consumed"
            );
            require(
                token.balanceOf(address(0xaAaAaAaaAaAaAaaAaAAAAAAAAaaaAaAaAaaAaaAa)) == 2,
                "reentrant callback paid bucket twice"
            );
            require(settlement.operation(OPERATION_ID).outstandingLiability == 9, "reentry changed liability twice");
            require(settlement.totalCustodiedLiability(address(token)) == 9, "reentry changed custody liability twice");

            submitter.submit(settlement, OPERATION_ID, openings[1], _siblings(tableLeaves, 1));
            submitter.submit(settlement, OPERATION_ID, openings[2], _siblings(tableLeaves, 2));
            require(
                settlement.operation(OPERATION_ID).status == ProRataEntitlementSettlementV2.Status.Closed,
                "claims did not close"
            );
            require(
                settlement.operation(OPERATION_ID).outstandingLiability == 0, "liability remains after reentry test"
            );
            require(
                settlement.totalCustodiedLiability(address(token)) == 0, "custody liability remains after reentry test"
            );
        }

        function _openings() private pure returns (ProRataEntitlementSettlementV2.Opening[] memory openings) {
            openings = new ProRataEntitlementSettlementV2.Opening[](3);
            openings[0] = ProRataEntitlementSettlementV2.Opening(
                0,
                keccak256("bucket-a-claim"),
                address(0xaAaAaAaaAaAaAaaAaAAAAAAAAaaaAaAaAaaAaaAa),
                2,
                keccak256("bucket-a-salt")
            );
            openings[1] = ProRataEntitlementSettlementV2.Opening(
                1,
                keccak256("bucket-b-claim"),
                address(0xbBbBBBBbbBBBbbbBbbBbbbbBBbBbbbbBbBbbBBbB),
                4,
                keccak256("bucket-b-salt")
            );
            openings[2] = ProRataEntitlementSettlementV2.Opening(
                2,
                keccak256("bucket-c-claim"),
                address(0xCcCCccccCCCCcCCCCCCcCcCccCcCCCcCcccccccC),
                5,
                keccak256("bucket-c-salt")
            );
        }

        function _leaf(
            ProRataEntitlementSettlementV2 settlement,
            IProRataSettlementToken token,
            ProRataEntitlementSettlementV2.Opening memory opening,
            bool includeSalt
        ) private view returns (bytes32) {
            if (includeSalt) {
                return keccak256(
                    abi.encode(
                        PROFILE_DOMAIN,
                        TABLE_LEAF_DOMAIN,
                        block.chainid,
                        GENESIS_ROOT,
                        address(settlement),
                        address(token),
                        OPERATION_ID,
                        BINDING_ROOT,
                        opening.index,
                        opening.claimIdentity,
                        opening.beneficiary,
                        opening.amount,
                        POLICY_PROFILE,
                        uint8(0),
                        opening.salt
                    )
                );
            }
            return keccak256(
                abi.encode(
                    PROFILE_DOMAIN,
                    CLAIM_LEAF_DOMAIN,
                    block.chainid,
                    GENESIS_ROOT,
                    address(settlement),
                    address(token),
                    OPERATION_ID,
                    BINDING_ROOT,
                    opening.index,
                    opening.claimIdentity,
                    opening.beneficiary,
                    opening.amount,
                    POLICY_PROFILE,
                    uint8(0)
                )
            );
        }

        function _root(bytes32[] memory leaves, bytes32 nodeDomain, bytes32 rootDomain) private pure returns (bytes32) {
            bytes32 pair01 = keccak256(abi.encodePacked(nodeDomain, leaves[0], leaves[1]));
            bytes32 pair22 = keccak256(abi.encodePacked(nodeDomain, leaves[2], leaves[2]));
            bytes32 membersRoot = keccak256(abi.encodePacked(nodeDomain, pair01, pair22));
            return keccak256(abi.encode(rootDomain, membersRoot, uint256(3), TOTAL_AMOUNT));
        }

        function _siblings(bytes32[] memory leaves, uint256 index) private pure returns (bytes32[] memory siblings) {
            siblings = new bytes32[](2);
            bytes32 pair01 = keccak256(abi.encodePacked(TABLE_NODE_DOMAIN, leaves[0], leaves[1]));
            bytes32 pair22 = keccak256(abi.encodePacked(TABLE_NODE_DOMAIN, leaves[2], leaves[2]));
            if (index == 0) {
                siblings[0] = leaves[1];
                siblings[1] = pair22;
            } else if (index == 1) {
                siblings[0] = leaves[0];
                siblings[1] = pair22;
            } else {
                siblings[0] = leaves[2];
                siblings[1] = pair01;
            }
        }
    }
