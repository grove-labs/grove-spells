// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { Test }   from "forge-std/Test.sol";
import { VmSafe } from "forge-std/Vm.sol";

import {
    Category,
    RateLimitIntegration,
    RateLimitRegistryDelta,
    RateLimitTestHelpers,
    RetiredRateLimit
} from "./CommonRateLimitTests.sol";

contract RateLimitTestHelpersTest is Test {

    function test_replayHandlesLifecycle() public pure {
        bytes32 keyA = keccak256("A");
        bytes32 keyB = keccak256("B");

        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](5);
        logs[0] = _rateLimitLog(keyA, 100);
        logs[1] = _rateLimitLog(keyA, 200);
        logs[2] = _rateLimitLog(keyB, 300);
        logs[3] = _rateLimitLog(keyA, 0);
        logs[4] = _rateLimitLog(keyA, 400);

        bytes32[] memory keys = RateLimitTestHelpers.replay(logs);

        assertEq(keys.length, 2);
        assertEq(keys[0], keyB);
        assertEq(keys[1], keyA);
    }

    function test_zeroSlopeStillValidatesFiniteMax() public pure {
        assertEq(
            RateLimitTestHelpers.checkValue(10_000_000_001e18, 0, 1e18),
            "max-amount-over-10b"
        );
    }

    function test_applyDeltaRemovesOneKeyOfEntry() public pure {
        RateLimitIntegration[] memory base = _base();

        RateLimitRegistryDelta memory delta;
        delta.removedKeys = new bytes32[](1);
        delta.removedKeys[0] = keccak256("A-entry");

        RateLimitIntegration[] memory result = RateLimitTestHelpers.applyDelta(base, delta);

        assertEq(result.length, 2);
        assertEq(result[0].label, "A");
        assertEq(result[0].entryId, bytes32(0));
        assertEq(result[0].exitId, keccak256("A-exit"));
        assertEq(result[1].label, "B");
    }

    function test_applyDeltaDropsEntryWithNoKeysLeft() public pure {
        RateLimitIntegration[] memory base = _base();

        RateLimitRegistryDelta memory delta;
        delta.removedKeys = new bytes32[](1);
        delta.removedKeys[0] = keccak256("B-entry");

        RateLimitIntegration[] memory result = RateLimitTestHelpers.applyDelta(base, delta);

        assertEq(result.length, 1);
        assertEq(result[0].label, "A");
    }

    function test_applyDeltaAppendsAddedEntries() public pure {
        RateLimitIntegration[] memory base = _base();

        RateLimitRegistryDelta memory delta;
        delta.added = new RateLimitIntegration[](1);
        delta.added[0] = _integration("C", keccak256("C-entry"), bytes32(0));

        RateLimitIntegration[] memory result = RateLimitTestHelpers.applyDelta(base, delta);

        assertEq(result.length, 3);
        assertEq(result[2].label, "C");
        assertEq(result[2].entryId, keccak256("C-entry"));
    }

    function test_applyDeltaLeavesBaseUnchanged() public pure {
        RateLimitIntegration[] memory base = _base();

        RateLimitRegistryDelta memory delta;
        delta.removedKeys = new bytes32[](2);
        delta.removedKeys[0] = keccak256("A-entry");
        delta.removedKeys[1] = keccak256("B-entry");

        RateLimitTestHelpers.applyDelta(base, delta);

        assertEq(base.length, 2);
        assertEq(base[0].entryId, keccak256("A-entry"));
        assertEq(base[0].exitId,  keccak256("A-exit"));
        assertEq(base[1].entryId, keccak256("B-entry"));
    }

    function test_applyDeltaRevertsOnRemovingUnregisteredKey() public {
        RateLimitRegistryDelta memory delta;
        delta.removedKeys = new bytes32[](1);
        delta.removedKeys[0] = keccak256("X");

        vm.expectRevert(bytes(string.concat(
            "CommonRateLimitTests/delta-removes-unregistered-key ", vm.toString(keccak256("X"))
        )));
        this.applyDelta(_base(), delta);
    }

    function test_applyDeltaRevertsOnAddingRegisteredKey() public {
        RateLimitRegistryDelta memory delta;
        delta.added = new RateLimitIntegration[](1);
        delta.added[0] = _integration("C", keccak256("C-entry"), keccak256("A-exit"));

        vm.expectRevert(bytes("CommonRateLimitTests/delta-adds-registered-key C"));
        this.applyDelta(_base(), delta);
    }

    function test_applyRetiredConsumesLiveKeyBeforeRetirement() public pure {
        bytes32[] memory live = new bytes32[](2);
        live[0] = keccak256("A");
        live[1] = keccak256("R");

        bytes32[] memory result = RateLimitTestHelpers.applyRetired(live, _retired(), 99);

        assertEq(result.length, 1);
        assertEq(result[0], keccak256("A"));
    }

    function test_applyRetiredIgnoresAbsentKeyFromRetirement() public pure {
        bytes32[] memory live = new bytes32[](1);
        live[0] = keccak256("A");

        bytes32[] memory result = RateLimitTestHelpers.applyRetired(live, _retired(), 100);

        assertEq(result.length, 1);
        assertEq(result[0], keccak256("A"));
    }

    function test_applyRetiredRevertsOnMissingKeyBeforeRetirement() public {
        bytes32[] memory live = new bytes32[](1);
        live[0] = keccak256("A");

        vm.expectRevert(bytes("CommonRateLimitTests/retired-rate-limit-not-live R"));
        this.applyRetired(live, _retired(), 99);
    }

    function test_applyRetiredRevertsOnLiveKeyFromRetirement() public {
        bytes32[] memory live = new bytes32[](1);
        live[0] = keccak256("R");

        vm.expectRevert(bytes("CommonRateLimitTests/retired-rate-limit-still-live R"));
        this.applyRetired(live, _retired(), 100);
    }

    function test_reonboardedRetiredKeyPassesPostExecution() public pure {
        RateLimitIntegration[] memory added = new RateLimitIntegration[](1);
        added[0] = _integration("R", keccak256("R"), bytes32(0));

        bytes32[] memory live = RateLimitTestHelpers.replay(_retireThenReonboardLogs());

        bytes32[] memory result = RateLimitTestHelpers.applyRetired(
            live,
            RateLimitTestHelpers.dropReonboarded(_retired(), added),
            100
        );

        assertEq(result.length, 2);
        assertEq(result[0], keccak256("A"));
        assertEq(result[1], keccak256("R"));
    }

    function test_retiredKeyNotInDeltaStillFailsPostExecution() public {
        RateLimitIntegration[] memory added = new RateLimitIntegration[](1);
        added[0] = _integration("C", keccak256("C-entry"), bytes32(0));

        bytes32[] memory live = RateLimitTestHelpers.replay(_retireThenReonboardLogs());

        RetiredRateLimit[] memory retired = RateLimitTestHelpers.dropReonboarded(_retired(), added);

        vm.expectRevert(bytes("CommonRateLimitTests/retired-rate-limit-still-live R"));
        this.applyRetired(live, retired, 100);
    }

    function applyDelta(RateLimitIntegration[] memory base, RateLimitRegistryDelta memory delta)
        external pure returns (RateLimitIntegration[] memory)
    {
        return RateLimitTestHelpers.applyDelta(base, delta);
    }

    function applyRetired(bytes32[] memory live, RetiredRateLimit[] memory retired, uint256 forkBlock)
        external pure returns (bytes32[] memory)
    {
        return RateLimitTestHelpers.applyRetired(live, retired, forkBlock);
    }

    function _retireThenReonboardLogs() private pure returns (VmSafe.EthGetLogs[] memory logs) {
        logs = new VmSafe.EthGetLogs[](4);
        logs[0] = _rateLimitLog(keccak256("A"), 100);
        logs[1] = _rateLimitLog(keccak256("R"), 100);
        logs[2] = _rateLimitLog(keccak256("R"), 0);
        logs[3] = _rateLimitLog(keccak256("R"), 500);
    }

    function _retired() private pure returns (RetiredRateLimit[] memory retired) {
        retired = new RetiredRateLimit[](1);
        retired[0] = RetiredRateLimit({ key: keccak256("R"), retiredAtBlock: 100, label: "R" });
    }

    function _base() private pure returns (RateLimitIntegration[] memory base) {
        base = new RateLimitIntegration[](2);
        base[0] = _integration("A", keccak256("A-entry"), keccak256("A-exit"));
        base[1] = _integration("B", keccak256("B-entry"), bytes32(0));
    }

    function _integration(string memory label, bytes32 entryId, bytes32 exitId)
        private pure returns (RateLimitIntegration memory)
    {
        return RateLimitIntegration({
            label       : label,
            category    : Category.ERC4626,
            integration : address(0),
            asset       : address(0),
            entryId     : entryId,
            entryId2    : bytes32(0),
            exitId      : exitId,
            exitId2     : bytes32(0),
            extraData   : ""
        });
    }

    function _rateLimitLog(bytes32 key, uint256 maxAmount)
        private pure returns (VmSafe.EthGetLogs memory log)
    {
        log.topics = new bytes32[](2);
        log.topics[1] = key;
        log.data = abi.encode(maxAmount, uint256(0), maxAmount, uint256(0));
    }

}
