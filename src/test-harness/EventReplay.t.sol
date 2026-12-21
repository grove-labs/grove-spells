// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { Test }   from "forge-std/Test.sol";
import { VmSafe } from "forge-std/Vm.sol";

import { Plume } from "grove-address-registry/Plume.sol";

import { EventReplay } from "./EventReplay.sol";
import { SpellRunner } from "./SpellRunner.sol";

contract EventReplayTest is Test {

    address constant EMITTER = address(0x1234567890);
    address constant OTHER   = address(0xABCDEF);

    bytes32 constant TOPIC0 = keccak256("Event(bytes32)");
    bytes32 constant OTHER0 = keccak256("Other(bytes32)");

    function test_parseEtherscanLogs() public view {
        string memory response = string.concat(
            '{"status":"1","message":"OK","result":[',
            '{"address":"0x0000000000000000000000000000001234567890",',
            '"topics":["', vm.toString(TOPIC0), '","', vm.toString(bytes32(uint256(7))), '"],',
            '"data":"0x00000000000000000000000000000000000000000000000000000000000000ff",',
            '"blockNumber":"0x155bea0","logIndex":"0x","transactionIndex":"0x",',
            '"transactionHash":"', vm.toString(keccak256("tx1")), '"},',
            '{"address":"0x0000000000000000000000000000001234567890",',
            '"topics":["', vm.toString(TOPIC0), '"],',
            '"data":"0x",',
            '"blockNumber":"0x155bea1","logIndex":"0x1","transactionIndex":"0x2",',
            '"transactionHash":"', vm.toString(keccak256("tx2")), '"}',
            ']}'
        );

        VmSafe.EthGetLogs[] memory logs = EventReplay.parseEtherscanLogs(response);

        assertEq(logs.length, 2);

        assertEq(logs[0].emitter,         EMITTER);
        assertEq(logs[0].topics.length,   2);
        assertEq(logs[0].topics[0],       TOPIC0);
        assertEq(logs[0].topics[1],       bytes32(uint256(7)));
        assertEq(abi.decode(logs[0].data, (uint256)), 255);
        assertEq(logs[0].blockNumber,     0x155bea0);
        assertEq(logs[0].transactionHash, keccak256("tx1"));

        assertEq(logs[1].topics.length,   1);
        assertEq(logs[1].data.length,     0);
        assertEq(logs[1].blockNumber,     0x155bea1);
        assertEq(logs[1].transactionHash, keccak256("tx2"));
    }

    function test_parseEtherscanLogsEmptyResult() public view {
        assertEq(EventReplay.parseEtherscanLogs('{"status":"1","message":"OK","result":[]}').length, 0);
    }

    function test_filterKeepsOnlyEmitterAndTopic() public pure {
        SpellRunner.CapturedLog[] memory captured = new SpellRunner.CapturedLog[](5);
        captured[0] = _captured(EMITTER, TOPIC0, "a");
        captured[1] = _captured(OTHER,   TOPIC0, "b");
        captured[2] = _captured(EMITTER, OTHER0, "c");
        captured[3] = SpellRunner.CapturedLog({ emitter: EMITTER, topics: new bytes32[](0), data: "d" });
        captured[4] = _captured(EMITTER, TOPIC0, "e");

        VmSafe.EthGetLogs[] memory logs = EventReplay.filter(captured, EMITTER, TOPIC0);

        assertEq(logs.length, 2);
        assertEq(logs[0].data, "a");
        assertEq(logs[1].data, "e");
        assertEq(logs[0].emitter, EMITTER);
        assertEq(logs[0].topics[0], TOPIC0);
        assertEq(logs[0].topics[1], keccak256("a"));
    }

    function test_mergeAppendsMatchingCapturedLogsAfterOnChainLogs() public pure {
        VmSafe.EthGetLogs[] memory onChain = new VmSafe.EthGetLogs[](2);
        onChain[0] = _log(10, "x");
        onChain[1] = _log(11, "y");

        SpellRunner.CapturedLog[] memory captured = new SpellRunner.CapturedLog[](3);
        captured[0] = _captured(EMITTER, TOPIC0, "a");
        captured[1] = _captured(OTHER,   TOPIC0, "b");
        captured[2] = _captured(EMITTER, TOPIC0, "c");

        VmSafe.EthGetLogs[] memory logs = EventReplay.merge(onChain, captured, EMITTER, TOPIC0);

        assertEq(logs.length, 4);
        assertEq(logs[0].data, "x");
        assertEq(logs[1].data, "y");
        assertEq(logs[2].data, "a");
        assertEq(logs[3].data, "c");
    }

    function test_mergeWithNoCapturedLogs() public pure {
        VmSafe.EthGetLogs[] memory onChain = new VmSafe.EthGetLogs[](1);
        onChain[0] = _log(10, "x");

        VmSafe.EthGetLogs[] memory logs = EventReplay.merge(onChain, new SpellRunner.CapturedLog[](0), EMITTER, TOPIC0);

        assertEq(logs.length, 1);
        assertEq(logs[0].data, "x");
    }

    function test_parseEtherscanLogsReadsLogIndex() public view {
        string memory response = string.concat(
            '{"status":"1","message":"OK","result":[',
            '{"address":"0x0000000000000000000000000000001234567890","topics":["', vm.toString(TOPIC0), '"],',
            '"data":"0x","blockNumber":"0x10","logIndex":"0x","transactionHash":"', vm.toString(keccak256("tx1")), '"},',
            '{"address":"0x0000000000000000000000000000001234567890","topics":["', vm.toString(TOPIC0), '"],',
            '"data":"0x","blockNumber":"0x10","logIndex":"0x1a","transactionHash":"', vm.toString(keccak256("tx1")), '"}',
            ']}'
        );

        VmSafe.EthGetLogs[] memory logs = EventReplay.parseEtherscanLogs(response);

        assertEq(logs[0].logIndex, 0);
        assertEq(logs[1].logIndex, 26);
    }

    function test_sortByPositionOrdersGrantAndRevokeInOneBlock() public pure {
        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](5);
        logs[0] = _positioned(20, 3, TOPIC0, "grant-late");
        logs[1] = _positioned(10, 0, TOPIC0, "grant-first");
        logs[2] = _positioned(20, 1, TOPIC0, "grant");
        logs[3] = _positioned(20, 2, OTHER0, "revoke");
        logs[4] = _positioned(15, 7, OTHER0, "revoke-early");

        logs = EventReplay.sortByPosition(logs);

        assertEq(logs[0].data, "grant-first");
        assertEq(logs[1].data, "revoke-early");
        assertEq(logs[2].data, "grant");
        assertEq(logs[3].data, "revoke");
        assertEq(logs[4].data, "grant-late");
    }

    function test_sortByPositionKeepsOrderOfEqualPositions() public pure {
        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](3);
        logs[0] = _positioned(5, 0, TOPIC0, "a");
        logs[1] = _positioned(5, 0, OTHER0, "b");
        logs[2] = _positioned(4, 9, TOPIC0, "c");

        logs = EventReplay.sortByPosition(logs);

        assertEq(logs[0].data, "c");
        assertEq(logs[1].data, "a");
        assertEq(logs[2].data, "b");
    }

    function test_filterKeepsSeveralTopicsInCaptureOrder() public pure {
        SpellRunner.CapturedLog[] memory captured = new SpellRunner.CapturedLog[](5);
        captured[0] = _captured(EMITTER, OTHER0, "revoke");
        captured[1] = _captured(EMITTER, keccak256("Third()"), "x");
        captured[2] = _captured(OTHER,   TOPIC0, "y");
        captured[3] = _captured(EMITTER, TOPIC0, "grant");
        captured[4] = _captured(EMITTER, OTHER0, "revoke-again");

        bytes32[] memory topic0s = new bytes32[](2);
        topic0s[0] = TOPIC0;
        topic0s[1] = OTHER0;

        VmSafe.EthGetLogs[] memory logs = EventReplay.filter(captured, EMITTER, topic0s);

        assertEq(logs.length, 3);
        assertEq(logs[0].data, "revoke");
        assertEq(logs[1].data, "grant");
        assertEq(logs[2].data, "revoke-again");
    }

    function test_mergeSeveralTopicsAppendsAfterOnChainLogs() public pure {
        VmSafe.EthGetLogs[] memory onChain = new VmSafe.EthGetLogs[](1);
        onChain[0] = _log(10, "x");

        SpellRunner.CapturedLog[] memory captured = new SpellRunner.CapturedLog[](2);
        captured[0] = _captured(EMITTER, OTHER0, "a");
        captured[1] = _captured(EMITTER, TOPIC0, "b");

        bytes32[] memory topic0s = new bytes32[](2);
        topic0s[0] = TOPIC0;
        topic0s[1] = OTHER0;

        VmSafe.EthGetLogs[] memory logs = EventReplay.merge(onChain, captured, EMITTER, topic0s);

        assertEq(logs.length, 3);
        assertEq(logs[0].data, "x");
        assertEq(logs[1].data, "a");
        assertEq(logs[2].data, "b");
    }

    function test_etherscanUrlCarriesQuery() public pure {
        assertEq(
            EventReplay.etherscanUrl(8453, EMITTER, TOPIC0, 123, 456, 1000),
            string.concat(
                "https://api.etherscan.io/v2/api?chainid=8453&module=logs&action=getLogs",
                "&fromBlock=123&toBlock=456",
                "&address=", vm.toString(EMITTER),
                "&topic0=", vm.toString(TOPIC0),
                "&page=1&offset=1000"
            )
        );
    }

    function test_appendPartialPageFinishes() public pure {
        VmSafe.EthGetLogs[] memory page = new VmSafe.EthGetLogs[](2);
        page[0] = _log(5, "a");
        page[1] = _log(6, "b");

        ( VmSafe.EthGetLogs[] memory logs, bool done, ) = EventReplay.appendPage(_logs1(_log(4, "z")), page, 3, 0);

        assertTrue(done);
        assertEq(logs.length, 3);
        assertEq(logs[0].data, "z");
        assertEq(logs[2].data, "b");
    }

    function test_appendFullPageRestartsAtLastBlock() public pure {
        VmSafe.EthGetLogs[] memory page = new VmSafe.EthGetLogs[](3);
        page[0] = _log(5, "a");
        page[1] = _log(7, "b");
        page[2] = _log(7, "c");

        ( VmSafe.EthGetLogs[] memory logs, bool done, uint256 nextFromBlock ) =
            EventReplay.appendPage(new VmSafe.EthGetLogs[](0), page, 3, 0);

        assertFalse(done);
        assertEq(nextFromBlock, 7);
        assertEq(logs.length, 1);
        assertEq(logs[0].data, "a");

        VmSafe.EthGetLogs[] memory next = new VmSafe.EthGetLogs[](2);
        next[0] = _log(7, "b");
        next[1] = _log(7, "c");

        ( logs, done, ) = EventReplay.appendPage(logs, next, 3, nextFromBlock);

        assertTrue(done);
        assertEq(logs.length, 3);
        assertEq(logs[0].data, "a");
        assertEq(logs[1].data, "b");
        assertEq(logs[2].data, "c");
    }

    function test_appendFullPageWithinOneBlockReverts() public {
        VmSafe.EthGetLogs[] memory page = new VmSafe.EthGetLogs[](2);
        page[0] = _log(7, "a");
        page[1] = _log(7, "b");

        vm.expectRevert(bytes("EventReplay/etherscan-page-within-one-block"));
        this.appendPage(new VmSafe.EthGetLogs[](0), page, 2, 0);
    }

    function test_appendEmptyRestartPageReverts() public {
        vm.expectRevert(bytes("EventReplay/etherscan-restart-mismatch"));
        this.appendPage(_logs1(_log(5, "a")), new VmSafe.EthGetLogs[](0), 3, 7);
    }

    function test_appendRestartPageAfterRestartBlockReverts() public {
        VmSafe.EthGetLogs[] memory page = new VmSafe.EthGetLogs[](2);
        page[0] = _log(8, "b");
        page[1] = _log(9, "c");

        vm.expectRevert(bytes("EventReplay/etherscan-restart-mismatch"));
        this.appendPage(_logs1(_log(5, "a")), page, 3, 7);
    }

    function test_appendFirstPageMayStartAfterFromBlock() public pure {
        VmSafe.EthGetLogs[] memory page = new VmSafe.EthGetLogs[](1);
        page[0] = _log(9, "a");

        ( VmSafe.EthGetLogs[] memory logs, bool done, ) =
            EventReplay.appendPage(new VmSafe.EthGetLogs[](0), page, 3, 7);

        assertTrue(done);
        assertEq(logs.length, 1);
    }

    function test_appendUnorderedPartialPageReverts() public {
        VmSafe.EthGetLogs[] memory page = new VmSafe.EthGetLogs[](2);
        page[0] = _log(7, "a");
        page[1] = _log(6, "b");

        vm.expectRevert(bytes("EventReplay/etherscan-page-unordered"));
        this.appendPage(new VmSafe.EthGetLogs[](0), page, 3, 0);
    }

    function test_appendUnorderedFullPageReverts() public {
        VmSafe.EthGetLogs[] memory page = new VmSafe.EthGetLogs[](3);
        page[0] = _log(5, "a");
        page[1] = _log(8, "b");
        page[2] = _log(7, "c");

        vm.expectRevert(bytes("EventReplay/etherscan-page-unordered"));
        this.appendPage(new VmSafe.EthGetLogs[](0), page, 3, 0);
    }

    function test_fetchLogsFromBlockOnRpcChain() public {
        vm.createSelectFork(vm.envString("PLUME_RPC_URL"), 111266389);

        bytes32 rateLimitDataSet = keccak256("RateLimitDataSet(bytes32,uint256,uint256,uint256,uint256)");

        VmSafe.EthGetLogs[] memory all = EventReplay.fetchLogs(Plume.ALM_RATE_LIMITS, rateLimitDataSet, 0);

        assertGt(all.length, 0);

        uint256 lastBlock = all[all.length - 1].blockNumber;

        _assertFetchedFrom(all, rateLimitDataSet, all[0].blockNumber + 1);
        _assertFetchedFrom(all, rateLimitDataSet, lastBlock);
        _assertFetchedFrom(all, rateLimitDataSet, lastBlock + 1);
    }

    function test_fetchSeveralTopicsOnRpcChainIsSorted() public {
        vm.createSelectFork(vm.envString("PLUME_RPC_URL"), 111266389);

        bytes32[] memory topic0s = new bytes32[](2);
        topic0s[0] = keccak256("RoleGranted(bytes32,address,address)");
        topic0s[1] = keccak256("RoleRevoked(bytes32,address,address)");

        VmSafe.EthGetLogs[] memory logs = EventReplay.fetchLogs(Plume.GROVE_EXECUTOR, topic0s, 0);

        assertEq(
            logs.length,
            EventReplay.fetchLogs(Plume.GROVE_EXECUTOR, topic0s[0], 0).length +
            EventReplay.fetchLogs(Plume.GROVE_EXECUTOR, topic0s[1], 0).length
        );

        bool sawRevoke;

        for (uint256 i = 1; i < logs.length; ++i) {
            assertTrue(
                logs[i - 1].blockNumber < logs[i].blockNumber ||
                (logs[i - 1].blockNumber == logs[i].blockNumber && logs[i - 1].logIndex < logs[i].logIndex)
            );

            if (logs[i].topics[0] == topic0s[1]) sawRevoke = true;
        }

        assertTrue(sawRevoke);
    }

    function _assertFetchedFrom(VmSafe.EthGetLogs[] memory all, bytes32 topic0, uint256 fromBlock) private {
        uint256 expected;

        for (uint256 i; i < all.length; ++i) {
            if (all[i].blockNumber >= fromBlock) ++expected;
        }

        VmSafe.EthGetLogs[] memory tail = EventReplay.fetchLogs(Plume.ALM_RATE_LIMITS, topic0, fromBlock);

        assertEq(tail.length, expected);

        for (uint256 i; i < tail.length; ++i) {
            assertGe(tail[i].blockNumber, fromBlock);
            assertEq(tail[i].emitter,     Plume.ALM_RATE_LIMITS);
            assertEq(tail[i].topics[0],   topic0);
        }
    }

    function appendPage(
        VmSafe.EthGetLogs[] memory logs,
        VmSafe.EthGetLogs[] memory page,
        uint256                    pageSize,
        uint256                    fromBlock
    ) external pure returns (VmSafe.EthGetLogs[] memory, bool, uint256) {
        return EventReplay.appendPage(logs, page, pageSize, fromBlock);
    }

    function _captured(address emitter, bytes32 topic0, bytes memory data)
        private pure returns (SpellRunner.CapturedLog memory captured)
    {
        captured.emitter   = emitter;
        captured.topics    = new bytes32[](2);
        captured.topics[0] = topic0;
        captured.topics[1] = keccak256(data);
        captured.data      = data;
    }

    function _log(uint64 blockNumber, bytes memory data) private pure returns (VmSafe.EthGetLogs memory log) {
        log.emitter     = EMITTER;
        log.topics      = new bytes32[](1);
        log.topics[0]   = TOPIC0;
        log.data        = data;
        log.blockNumber = blockNumber;
    }

    function _positioned(uint64 blockNumber, uint256 logIndex, bytes32 topic0, bytes memory data)
        private pure returns (VmSafe.EthGetLogs memory log)
    {
        log = _log(blockNumber, data);
        log.topics[0] = topic0;
        log.logIndex  = logIndex;
    }

    function _logs1(VmSafe.EthGetLogs memory log) private pure returns (VmSafe.EthGetLogs[] memory logs) {
        logs = new VmSafe.EthGetLogs[](1);
        logs[0] = log;
    }

}
