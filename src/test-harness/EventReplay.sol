// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { VmSafe } from "forge-std/Vm.sol";

import { ChainId, ChainIdUtils } from "src/libraries/helpers/ChainId.sol";

import { SpellRunner } from "./SpellRunner.sol";

library EventReplay {

    VmSafe private constant VM = VmSafe(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 internal constant ETHERSCAN_PAGE_SIZE = 1000;

    /// @dev Bounded at the forked block: the APIs report up to the chain head, past the fork.
    function fetchLogs(address emitter, bytes32 topic0, uint256 fromBlock)
        internal returns (VmSafe.EthGetLogs[] memory)
    {
        if (etherscanSupportsChain(ChainIdUtils.fromUint(block.chainid))) {
            return fetchLogsEtherscan(emitter, topic0, fromBlock, block.number);
        }

        bytes32[] memory topics = new bytes32[](1);
        topics[0] = topic0;

        return VM.eth_getLogs(fromBlock, block.number, emitter, topics);
    }

    function fetchLogs(address emitter, bytes32[] memory topic0s, uint256 fromBlock)
        internal returns (VmSafe.EthGetLogs[] memory logs)
    {
        logs = new VmSafe.EthGetLogs[](0);

        for (uint256 i; i < topic0s.length; ++i) {
            VmSafe.EthGetLogs[] memory fetched = fetchLogs(emitter, topic0s[i], fromBlock);

            logs = _concat(logs, fetched, fetched.length);
        }

        return sortByPosition(logs);
    }

    function sortByPosition(VmSafe.EthGetLogs[] memory logs)
        internal pure returns (VmSafe.EthGetLogs[] memory)
    {
        for (uint256 i = 1; i < logs.length; ++i) {
            VmSafe.EthGetLogs memory log = logs[i];

            uint256 j = i;

            while (j > 0 && _after(logs[j - 1], log)) {
                logs[j] = logs[j - 1];
                --j;
            }

            logs[j] = log;
        }

        return logs;
    }

    function etherscanSupportsChain(ChainId chain) internal pure returns (bool) {
        return chain != ChainIdUtils.Plume() && chain != ChainIdUtils.Robinhood();
    }

    /// @dev Etherscan serves at most 10000 records per query, so paging restarts at the last block seen.
    function fetchLogsEtherscan(address emitter, bytes32 topic0, uint256 fromBlock, uint256 toBlock)
        internal returns (VmSafe.EthGetLogs[] memory logs)
    {
        logs = new VmSafe.EthGetLogs[](0);

        for (bool done; !done;) {
            VmSafe.EthGetLogs[] memory page = _fetchEtherscanPage(
                etherscanUrl(block.chainid, emitter, topic0, fromBlock, toBlock, ETHERSCAN_PAGE_SIZE)
            );

            (logs, done, fromBlock) = appendPage(logs, page, ETHERSCAN_PAGE_SIZE, fromBlock);
        }
    }

    function appendPage(
        VmSafe.EthGetLogs[] memory logs,
        VmSafe.EthGetLogs[] memory page,
        uint256                    pageSize,
        uint256                    fromBlock
    ) internal pure returns (VmSafe.EthGetLogs[] memory joined, bool done, uint256 nextFromBlock) {
        if (fromBlock > 0 && logs.length > 0) {
            require(page.length > 0 && page[0].blockNumber == fromBlock, "EventReplay/etherscan-restart-mismatch");
        }

        for (uint256 i = 1; i < page.length; ++i) {
            require(page[i].blockNumber >= page[i - 1].blockNumber, "EventReplay/etherscan-page-unordered");
        }

        if (page.length < pageSize) return (_concat(logs, page, page.length), true, 0);

        nextFromBlock = page[page.length - 1].blockNumber;

        uint256 keep = page.length;

        while (keep > 0 && page[keep - 1].blockNumber == nextFromBlock) --keep;

        require(keep > 0, "EventReplay/etherscan-page-within-one-block");

        return (_concat(logs, page, keep), false, nextFromBlock);
    }

    function etherscanUrl(
        uint256 chainid,
        address emitter,
        bytes32 topic0,
        uint256 fromBlock,
        uint256 toBlock,
        uint256 pageSize
    ) internal pure returns (string memory) {
        return string(
            abi.encodePacked(
                "https://api.etherscan.io/v2/api?",
                "chainid=", VM.toString(chainid),
                "&module=logs",
                "&action=getLogs",
                "&fromBlock=", VM.toString(fromBlock),
                "&toBlock=", VM.toString(toBlock),
                "&address=", VM.toString(emitter),
                "&topic0=", VM.toString(topic0),
                "&page=1",
                "&offset=", VM.toString(pageSize)
            )
        );
    }

    function parseEtherscanLogs(string memory response)
        internal view returns (VmSafe.EthGetLogs[] memory logs)
    {
        uint256 count;

        while (VM.keyExistsJson(response, string(abi.encodePacked(".result[", VM.toString(count), "].address")))) {
            ++count;
        }

        logs = new VmSafe.EthGetLogs[](count);

        for (uint256 i; i < count; ++i) {
            string memory entry = string(abi.encodePacked(".result[", VM.toString(i), "]"));

            logs[i].emitter         = VM.parseJsonAddress(response,      string(abi.encodePacked(entry, ".address")));
            logs[i].topics          = VM.parseJsonBytes32Array(response, string(abi.encodePacked(entry, ".topics")));
            logs[i].data            = VM.parseJsonBytes(response,        string(abi.encodePacked(entry, ".data")));
            logs[i].blockNumber     = uint64(VM.parseJsonUint(response,  string(abi.encodePacked(entry, ".blockNumber"))));
            logs[i].transactionHash = VM.parseJsonBytes32(response,      string(abi.encodePacked(entry, ".transactionHash")));
            logs[i].logIndex        = parseHexQuantity(VM.parseJsonString(response, string(abi.encodePacked(entry, ".logIndex"))));
        }
    }

    function parseHexQuantity(string memory quantity) internal pure returns (uint256) {
        if (keccak256(bytes(quantity)) == keccak256("0x")) return 0;

        return VM.parseUint(quantity);
    }

    function merge(
        VmSafe.EthGetLogs[]          memory onChain,
        SpellRunner.CapturedLog[]    memory captured,
        address                             emitter,
        bytes32                             topic0
    ) internal pure returns (VmSafe.EthGetLogs[] memory) {
        VmSafe.EthGetLogs[] memory matching = filter(captured, emitter, topic0);

        return _concat(onChain, matching, matching.length);
    }

    function merge(
        VmSafe.EthGetLogs[]          memory onChain,
        SpellRunner.CapturedLog[]    memory captured,
        address                             emitter,
        bytes32[]                    memory topic0s
    ) internal pure returns (VmSafe.EthGetLogs[] memory) {
        VmSafe.EthGetLogs[] memory matching = filter(captured, emitter, topic0s);

        return _concat(onChain, matching, matching.length);
    }

    function filter(SpellRunner.CapturedLog[] memory captured, address emitter, bytes32 topic0)
        internal pure returns (VmSafe.EthGetLogs[] memory logs)
    {
        bytes32[] memory topic0s = new bytes32[](1);
        topic0s[0] = topic0;

        return filter(captured, emitter, topic0s);
    }

    function filter(SpellRunner.CapturedLog[] memory captured, address emitter, bytes32[] memory topic0s)
        internal pure returns (VmSafe.EthGetLogs[] memory logs)
    {
        logs = new VmSafe.EthGetLogs[](captured.length);

        uint256 count;

        for (uint256 i; i < captured.length; ++i) {
            if (captured[i].emitter != emitter)              continue;
            if (captured[i].topics.length == 0)              continue;
            if (!_contains(topic0s, captured[i].topics[0]))  continue;

            logs[count].emitter = captured[i].emitter;
            logs[count].topics  = captured[i].topics;
            logs[count].data    = captured[i].data;

            ++count;
        }

        assembly ("memory-safe") { mstore(logs, count) }
    }

    function _fetchEtherscanPage(string memory url) private returns (VmSafe.EthGetLogs[] memory) {
        string[] memory curlCmd = _etherscanCurl(url);

        string memory response;
        bool          statusOk;

        for (uint256 attempt; attempt < 10; ++attempt) {
            if (attempt > 0) VM.sleep(1000);

            response = string(VM.ffi(curlCmd));

            if (!VM.keyExistsJson(response, ".status")) continue;

            string memory status = VM.parseJsonString(response, ".status");

            if (keccak256(bytes(status)) == keccak256(bytes("0"))) {
                if (_isNoRecords(response)) return new VmSafe.EthGetLogs[](0);
                continue;
            }

            statusOk = true;
            break;
        }

        require(
            statusOk,
            string(abi.encodePacked(
                "EventReplay/etherscan-failed chainId=", VM.toString(block.chainid), " response=", response
            ))
        );

        return parseEtherscanLogs(response);
    }

    function _etherscanCurl(string memory url) private view returns (string[] memory cmd) {
        require(VM.envExists("ETHERSCAN_API_KEY"), "EventReplay/missing-etherscan-api-key");

        cmd = new string[](3);
        cmd[0] = "bash";
        cmd[1] = "-c";
        cmd[2] = string.concat(
            "curl -s --request GET --header 'accept: application/json' --url '",
            url,
            "&apikey='\"$ETHERSCAN_API_KEY\""
        );
    }

    function _isNoRecords(string memory response) private pure returns (bool) {
        return keccak256(bytes(VM.parseJsonString(response, ".message"))) == keccak256(bytes("No records found"));
    }

    function _after(VmSafe.EthGetLogs memory a, VmSafe.EthGetLogs memory b) private pure returns (bool) {
        if (a.blockNumber != b.blockNumber) return a.blockNumber > b.blockNumber;

        return a.logIndex > b.logIndex;
    }

    function _contains(bytes32[] memory values, bytes32 value) private pure returns (bool) {
        for (uint256 i; i < values.length; ++i) {
            if (values[i] == value) return true;
        }

        return false;
    }

    function _concat(VmSafe.EthGetLogs[] memory left, VmSafe.EthGetLogs[] memory right, uint256 rightLength)
        private pure returns (VmSafe.EthGetLogs[] memory joined)
    {
        joined = new VmSafe.EthGetLogs[](left.length + rightLength);

        for (uint256 i; i < left.length; ++i) {
            joined[i] = left[i];
        }

        for (uint256 i; i < rightLength; ++i) {
            joined[left.length + i] = right[i];
        }
    }

}
