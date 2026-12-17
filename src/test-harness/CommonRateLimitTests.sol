// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { console } from "forge-std/console.sol";
import { VmSafe }  from "forge-std/Vm.sol";

import { IERC20 } from "forge-std/interfaces/IERC20.sol";

import { IRateLimits } from "grove-alm-controller/src/interfaces/IRateLimits.sol";

import { ChainId, ChainIdUtils } from "src/libraries/helpers/ChainId.sol";

import { CommonALMTestBase } from "./CommonALMTestBase.sol";
import { CommonPauTestBase } from "./CommonPauTestBase.sol";

/// @dev The kind of integration a rate limit key belongs to; the E2E runners dispatch on it.
enum Category {
    AAVE,
    BASIN,
    CCTP,
    CENTRIFUGE,
    CORE,
    CURVE_LP,
    ERC4626,
    ETHENA,
    LAYERZERO,
    PSM,
    TRANSFER_ASSET,
    UNISWAP_V3
}

/// @dev A single onboarded integration and the rate limit keys that govern it. Entry keys
/// move funds in, exit keys move them out; an integration may use fewer than four.
/// 'asset' is the token the limits are denominated in, whose decimals scale the sanity
/// bounds. Zero means the denomination is not a single token, in which case 18 is assumed.
struct RateLimitIntegration {
    string   label;
    Category category;
    address  integration;
    address  asset;
    bytes32  entryId;
    bytes32  entryId2;
    bytes32  exitId;
    bytes32  exitId2;
    bytes    extraData;
}

struct RateLimitRegistryDelta {
    RateLimitIntegration[] added;
    bytes32[]              removedKeys;
}

/// @dev A key that was zeroed on chain outside a spell. It must be live on forks before
/// 'retiredAtBlock', the block of the event that zeroed it, and not live from then on.
struct RetiredRateLimit {
    bytes32 key;
    uint256 retiredAtBlock;
    string  label;
}

library RateLimitTestHelpers {

    VmSafe private constant VM = VmSafe(address(uint160(uint256(keccak256("hevm cheat code")))));

    function applyEvent(bytes32[] memory keys, bytes32 key, uint256 maxAmount)
        internal pure returns (bytes32[] memory)
    {
        return maxAmount == 0 ? removeKey(keys, key) : _appendKey(keys, key);
    }

    function replay(VmSafe.EthGetLogs[] memory logs)
        internal pure returns (bytes32[] memory keys)
    {
        keys = new bytes32[](0);

        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].topics.length < 2) continue;

            ( uint256 maxAmount,,, ) = abi.decode(logs[i].data, (uint256, uint256, uint256, uint256));

            keys = applyEvent(keys, logs[i].topics[1], maxAmount);
        }
    }

    function applyDelta(RateLimitIntegration[] memory base, RateLimitRegistryDelta memory delta)
        internal pure returns (RateLimitIntegration[] memory result)
    {
        for (uint256 i; i < delta.removedKeys.length; ++i) {
            require(
                registers(base, delta.removedKeys[i]),
                string(abi.encodePacked(
                    "CommonRateLimitTests/delta-removes-unregistered-key ", VM.toString(delta.removedKeys[i])
                ))
            );
        }

        for (uint256 i; i < delta.added.length; ++i) {
            require(
                !registers(base, delta.added[i].entryId) && !registers(base, delta.added[i].entryId2) &&
                !registers(base, delta.added[i].exitId)  && !registers(base, delta.added[i].exitId2),
                string(abi.encodePacked("CommonRateLimitTests/delta-adds-registered-key ", delta.added[i].label))
            );
        }

        result = new RateLimitIntegration[](base.length + delta.added.length);

        uint256 count;

        for (uint256 i; i < base.length; ++i) {
            RateLimitIntegration memory entry = RateLimitIntegration({
                label       : base[i].label,
                category    : base[i].category,
                integration : base[i].integration,
                asset       : base[i].asset,
                entryId     : _dropRemoved(base[i].entryId,  delta.removedKeys),
                entryId2    : _dropRemoved(base[i].entryId2, delta.removedKeys),
                exitId      : _dropRemoved(base[i].exitId,   delta.removedKeys),
                exitId2     : _dropRemoved(base[i].exitId2,  delta.removedKeys),
                extraData   : base[i].extraData
            });

            if (
                entry.entryId == bytes32(0) && entry.entryId2 == bytes32(0) &&
                entry.exitId  == bytes32(0) && entry.exitId2  == bytes32(0)
            ) continue;

            result[count++] = entry;
        }

        for (uint256 i; i < delta.added.length; ++i) {
            result[count++] = delta.added[i];
        }

        assembly ("memory-safe") { mstore(result, count) }
    }

    function applyRetired(bytes32[] memory live, RetiredRateLimit[] memory retired, uint256 forkBlock)
        internal pure returns (bytes32[] memory)
    {
        for (uint256 i; i < retired.length; ++i) {
            bool isLive = containsKey(live, retired[i].key);

            if (forkBlock < retired[i].retiredAtBlock) {
                require(
                    isLive,
                    string(abi.encodePacked("CommonRateLimitTests/retired-rate-limit-not-live ", retired[i].label))
                );

                live = removeKey(live, retired[i].key);
            } else {
                require(
                    !isLive,
                    string(abi.encodePacked("CommonRateLimitTests/retired-rate-limit-still-live ", retired[i].label))
                );
            }
        }

        return live;
    }

    function registers(RateLimitIntegration[] memory integrations, bytes32 key) internal pure returns (bool) {
        if (key == bytes32(0)) return false;

        for (uint256 i; i < integrations.length; ++i) {
            if (
                integrations[i].entryId == key || integrations[i].entryId2 == key ||
                integrations[i].exitId  == key || integrations[i].exitId2  == key
            ) return true;
        }

        return false;
    }

    function containsKey(bytes32[] memory keys, bytes32 key) internal pure returns (bool) {
        for (uint256 i; i < keys.length; ++i) {
            if (keys[i] == key) return true;
        }

        return false;
    }

    function removeKey(bytes32[] memory keys, bytes32 key)
        internal pure returns (bytes32[] memory)
    {
        for (uint256 i; i < keys.length; ++i) {
            if (keys[i] != key) continue;

            bytes32[] memory result = new bytes32[](keys.length - 1);

            for (uint256 j; j < i; ++j) {
                result[j] = keys[j];
            }
            for (uint256 j = i + 1; j < keys.length; ++j) {
                result[j - 1] = keys[j];
            }

            return result;
        }

        return keys;
    }

    function checkValue(uint256 maxAmount, uint256 slope, uint256 unit)
        internal pure returns (string memory problem)
    {
        if (maxAmount == type(uint256).max) return "";

        if (maxAmount / unit > 1e10) return "max-amount-over-10b";
        if (maxAmount / unit == 0)   return "max-amount-under-one-unit";

        if (slope == 0 || slope == type(uint256).max) return "";

        if (slope * 1 days / unit > 1e10) return "slope-over-10b-per-day";
        if (slope * 1 days / unit == 0)   return "slope-under-one-unit-per-day";

        return "";
    }

    function _dropRemoved(bytes32 key, bytes32[] memory removedKeys) private pure returns (bytes32) {
        return containsKey(removedKeys, key) ? bytes32(0) : key;
    }

    function _appendKey(bytes32[] memory keys, bytes32 key)
        private pure returns (bytes32[] memory)
    {
        for (uint256 i; i < keys.length; ++i) {
            if (keys[i] == key) return keys;
        }

        bytes32[] memory result = new bytes32[](keys.length + 1);

        for (uint256 i; i < keys.length; ++i) {
            result[i] = keys[i];
        }

        result[keys.length] = key;
        return result;
    }

}

/// @dev Discovers the rate limit keys that are live on chain by replaying every
/// RateLimitDataSet event, rather than trusting a hardcoded list. Both the legacy ALM
/// controller and the PAU diamond declare an identical event, so one topic covers both.
abstract contract CommonRateLimitTests is CommonALMTestBase, CommonPauTestBase {

    bytes32 internal constant RATE_LIMIT_DATA_SET =
        keccak256("RateLimitDataSet(bytes32,uint256,uint256,uint256,uint256)");

    uint256 internal constant ETHERSCAN_PAGE_SIZE = 1000;

    function _almIntegrations() internal view virtual returns (RateLimitIntegration[] memory);
    function _pauIntegrations() internal view virtual returns (RateLimitIntegration[] memory);

    function _almRetiredRateLimits() internal view virtual returns (RetiredRateLimit[] memory);
    function _pauRetiredRateLimits() internal view virtual returns (RetiredRateLimit[] memory);

    function _almRateLimitDelta() internal view virtual returns (RateLimitRegistryDelta memory delta) {}
    function _pauRateLimitDelta() internal view virtual returns (RateLimitRegistryDelta memory delta) {}

    function test_ETHEREUM_AlmRateLimitsRegistered() public onChain(ChainIdUtils.Ethereum()) {
        _testRateLimitsPrePost(address(_getGroveLiquidityLayerContext(ChainIdUtils.Ethereum()).rateLimits), false);
    }

    function test_ETHEREUM_PauRateLimitsRegistered() public onChain(ChainIdUtils.Ethereum()) {
        _testRateLimitsPrePost(address(_getPauContext(ChainIdUtils.Ethereum()).rateLimits), true);
    }

    function test_AVALANCHE_RateLimitsRegistered() public onChain(ChainIdUtils.Avalanche()) {
        _testRateLimitsPrePost(address(_getGroveLiquidityLayerContext(ChainIdUtils.Avalanche()).rateLimits), false);
    }

    function test_BASE_RateLimitsRegistered() public onChain(ChainIdUtils.Base()) {
        _testRateLimitsPrePost(address(_getGroveLiquidityLayerContext(ChainIdUtils.Base()).rateLimits), false);
    }

    function test_PLUME_RateLimitsRegistered() public onChain(ChainIdUtils.Plume()) {
        _testRateLimitsPrePost(address(_getGroveLiquidityLayerContext(ChainIdUtils.Plume()).rateLimits), false);
    }

    function test_ROBINHOOD_RateLimitsRegistered() public onChain(ChainIdUtils.Robinhood()) {
        _testRateLimitsPrePost(address(_getGroveLiquidityLayerContext(ChainIdUtils.Robinhood()).rateLimits), false);
    }

    function _testRateLimitsPrePost(address rateLimits, bool pau) internal {
        ChainId chain = ChainIdUtils.fromUint(block.chainid);

        RateLimitIntegration[] memory base    = pau ? _pauIntegrations()      : _almIntegrations();
        RetiredRateLimit[]     memory retired = pau ? _pauRetiredRateLimits() : _almRetiredRateLimits();

        uint256 forkBlock = block.number;

        VmSafe.EthGetLogs[] memory onChainLogs = _fetchRateLimitLogs(rateLimits);

        _testRateLimits(
            "pre-execution",
            rateLimits,
            base,
            RateLimitTestHelpers.applyRetired(_liveRateLimitKeys(onChainLogs, chain, rateLimits), retired, forkBlock)
        );

        executeAllPayloadsAndBridges();

        RateLimitIntegration[] memory expected = RateLimitTestHelpers.applyDelta(
            base,
            pau ? _pauRateLimitDelta() : _almRateLimitDelta()
        );

        _testRateLimits(
            "post-execution",
            rateLimits,
            expected,
            RateLimitTestHelpers.applyRetired(_liveRateLimitKeys(onChainLogs, chain, rateLimits), retired, forkBlock)
        );
    }

    /// @dev The last event per key wins, and a zero maxAmount offboards the key.
    function _liveRateLimitKeys(VmSafe.EthGetLogs[] memory onChainLogs, ChainId chain, address rateLimits)
        internal view returns (bytes32[] memory keys)
    {
        keys = RateLimitTestHelpers.replay(onChainLogs);

        CapturedLog[] storage captured = executionLogs[chain];

        for (uint256 i; i < captured.length; ++i) {
            if (captured[i].emitter != rateLimits)            continue;
            if (captured[i].topics.length < 2)                continue;
            if (captured[i].topics[0] != RATE_LIMIT_DATA_SET) continue;

            ( uint256 maxAmount,,, ) = abi.decode(captured[i].data, (uint256, uint256, uint256, uint256));

            keys = RateLimitTestHelpers.applyEvent(keys, captured[i].topics[1], maxAmount);
        }
    }

    /// @dev Asserts the registry and the live set match, then that each registered limit
    /// holds a plausible value.
    function _testRateLimits(
        string                 memory phase,
        address                       rateLimits,
        RateLimitIntegration[] memory integrations,
        bytes32[]              memory live
    ) internal {
        console.log("Rate limit coverage:", phase);

        _checkRateLimitCoverage(integrations, live);

        for (uint256 i; i < integrations.length; ++i) {
            _checkRateLimitValues(rateLimits, integrations[i]);
        }
    }

    /// @dev Etherscan v2 does not support every chain Grove deploys to, so chains it does
    /// not index are read straight from the fork RPC instead. Grove already applies the
    /// same split for block-by-timestamp lookups in SpellRunner.
    function _fetchRateLimitLogs(address rateLimits) internal returns (VmSafe.EthGetLogs[] memory logs) {
        ChainId chain = ChainIdUtils.fromUint(block.chainid);

        if (_etherscanSupportsChain(chain)) {
            return _fetchLogsEtherscan(rateLimits);
        }

        bytes32[] memory topics = new bytes32[](1);
        topics[0] = RATE_LIMIT_DATA_SET;

        return vm.eth_getLogs(0, block.number, rateLimits, topics);
    }

    function _etherscanSupportsChain(ChainId chain) internal pure returns (bool) {
        return chain != ChainIdUtils.Plume() && chain != ChainIdUtils.Robinhood();
    }

    /// @dev Pages through the Etherscan log API. Bounded at the forked block because the
    /// API reports up to the chain head, which runs ahead of the fork and would surface
    /// keys the forked state does not have.
    function _fetchLogsEtherscan(address rateLimits) internal returns (VmSafe.EthGetLogs[] memory logs) {
        logs = new VmSafe.EthGetLogs[](0);

        for (uint256 page = 1;; ++page) {
            VmSafe.EthGetLogs[] memory pageLogs = _fetchLogsEtherscanPage(rateLimits, page);

            logs = _concat(logs, pageLogs);

            if (pageLogs.length < ETHERSCAN_PAGE_SIZE) break;
        }
    }

    function _fetchLogsEtherscanPage(address rateLimits, uint256 page)
        internal returns (VmSafe.EthGetLogs[] memory logs)
    {
        string memory chainId = vm.toString(block.chainid);

        string memory url = string(
            abi.encodePacked(
                "https://api.etherscan.io/v2/api?",
                "chainid=", chainId,
                "&module=logs",
                "&action=getLogs",
                "&fromBlock=0",
                "&toBlock=", vm.toString(block.number),
                "&address=", vm.toString(rateLimits),
                "&topic0=", vm.toString(RATE_LIMIT_DATA_SET),
                "&page=", vm.toString(page),
                "&offset=", vm.toString(ETHERSCAN_PAGE_SIZE),
                "&apikey=", vm.envString("ETHERSCAN_API_KEY")
            )
        );

        string[] memory curlCmd = new string[](8);
        curlCmd[0] = "curl";
        curlCmd[1] = "-s";
        curlCmd[2] = "--request";
        curlCmd[3] = "GET";
        curlCmd[4] = "--url";
        curlCmd[5] = url;
        curlCmd[6] = "--header";
        curlCmd[7] = "accept: application/json";

        string memory response;
        bool          statusOk;

        // Etherscan free tier is limited to 5 calls/second and test contracts run
        // in parallel, so back off and retry on a failed status before failing hard
        for (uint256 attempt; attempt < 10; ++attempt) {
            if (attempt > 0) vm.sleep(1000);

            response = string(vm.ffi(curlCmd));

            if (!vm.keyExistsJson(response, ".status")) continue;

            string memory status = vm.parseJsonString(response, ".status");

            // An empty page reports status "0" with "No records found", which is terminal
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
                "CommonRateLimitTests/etherscan-failed chainId=", chainId, " response=", response
            ))
        );

        return _parseEtherscanLogs(response);
    }

    function _isNoRecords(string memory response) private view returns (bool) {
        return keccak256(bytes(vm.parseJsonString(response, ".message"))) == keccak256(bytes("No records found"));
    }

    function _parseEtherscanLogs(string memory response)
        private view returns (VmSafe.EthGetLogs[] memory logs)
    {
        uint256 count;

        while (vm.keyExistsJson(response, string(abi.encodePacked(".result[", vm.toString(count), "].address")))) {
            ++count;
        }

        logs = new VmSafe.EthGetLogs[](count);

        for (uint256 i; i < count; ++i) {
            string memory entry = string(abi.encodePacked(".result[", vm.toString(i), "]"));

            logs[i].topics = vm.parseJsonBytes32Array(response, string(abi.encodePacked(entry, ".topics")));
            logs[i].data   = vm.parseJsonBytes(response,        string(abi.encodePacked(entry, ".data")));
        }
    }

    /// @dev Rate limit keys are the hash of a limit name over its arguments. Both
    /// controllers encode identically, so the same helpers reproduce ALM and PAU keys.
    /// Numeric arguments are declared narrower than uint256 on chain (uint16 Centrifuge
    /// ids, uint32 CCTP domains and LayerZero endpoint ids) but abi.encode pads them all
    /// to a word, so one uint256 overload reproduces every numeric shape.
    function _limitKey(string memory name) internal pure returns (bytes32) {
        return keccak256(bytes(name));
    }

    function _limitKey(string memory name, address a) internal pure returns (bytes32) {
        return keccak256(abi.encode(_limitKey(name), a));
    }

    function _limitKey(string memory name, address a, address b) internal pure returns (bytes32) {
        return keccak256(abi.encode(_limitKey(name), a, b));
    }

    function _limitKey(string memory name, address a, uint256 n) internal pure returns (bytes32) {
        return keccak256(abi.encode(_limitKey(name), a, n));
    }

    function _limitKey(string memory name, uint256 n) internal pure returns (bytes32) {
        return keccak256(abi.encode(_limitKey(name), n));
    }

    /// @dev Asserts the registry and the live set are the same set, in both directions.
    /// A live key missing from the registry means an onboarding went unregistered. A
    /// registered key that is not live means the registry kept an entry an offboarding
    /// removed, which also catches a truncated log fetch silently shrinking the live set.
    function _checkRateLimitCoverage(
        RateLimitIntegration[] memory integrations,
        bytes32[]             memory discovered
    ) internal {
        uint256 notLive;

        for (uint256 i; i < integrations.length; ++i) {
            bytes32[4] memory keys = [
                integrations[i].entryId,
                integrations[i].entryId2,
                integrations[i].exitId,
                integrations[i].exitId2
            ];

            require(
                keys[0] != bytes32(0) || keys[1] != bytes32(0) ||
                keys[2] != bytes32(0) || keys[3] != bytes32(0),
                string(abi.encodePacked(
                    "CommonRateLimitTests/integration-has-no-keys ", integrations[i].label
                ))
            );

            for (uint256 j; j < keys.length; ++j) {
                if (keys[j] == bytes32(0)) continue;

                if (!RateLimitTestHelpers.containsKey(discovered, keys[j])) {
                    console.log("Registered rate limit is not live:", integrations[i].label);
                    ++notLive;
                    continue;
                }

                discovered = RateLimitTestHelpers.removeKey(discovered, keys[j]);
            }
        }

        for (uint256 i; i < discovered.length; ++i) {
            console.log("Unregistered rate limit key:", vm.toString(discovered[i]));
        }

        assertEq(discovered.length, 0, "CommonRateLimitTests/rate-limit-keys-not-covered");
        assertEq(notLive,           0, "CommonRateLimitTests/registered-rate-limits-not-live");
    }

    /// @dev Rejects limits that are implausible in either direction, which catches a
    /// misplaced decimal in a spell. Unlimited caps are exempt, while zero and unlimited
    /// slopes skip only the slope checks.
    function _checkRateLimitValue(address rateLimits, bytes32 key, address asset)
        private view returns (string memory problem)
    {
        if (key == bytes32(0)) return "";

        IRateLimits.RateLimitData memory data = IRateLimits(rateLimits).getRateLimitData(key);

        return RateLimitTestHelpers.checkValue(
            data.maxAmount,
            data.slope,
            10 ** _assetDecimals(asset)
        );
    }

    function _checkRateLimitValues(address rateLimits, RateLimitIntegration memory integration) private view {
        _requireSaneValue(rateLimits, integration, integration.entryId);
        _requireSaneValue(rateLimits, integration, integration.entryId2);
        _requireSaneValue(rateLimits, integration, integration.exitId);
        _requireSaneValue(rateLimits, integration, integration.exitId2);
    }

    function _requireSaneValue(
        address                     rateLimits,
        RateLimitIntegration memory integration,
        bytes32                     key
    ) private view {
        string memory problem = _checkRateLimitValue(rateLimits, key, integration.asset);

        require(
            bytes(problem).length == 0,
            string(abi.encodePacked("CommonRateLimitTests/", problem, " ", integration.label))
        );
    }

    /// @dev Limits denominated in something other than a single token record a zero asset
    /// and fall back to 18, which is the convention the controllers use for those.
    function _assetDecimals(address asset) private view returns (uint8) {
        if (asset == address(0)) return 18;

        try IERC20(asset).decimals() returns (uint8 assetDecimals) {
            return assetDecimals;
        } catch {
            revert(string(abi.encodePacked(
                "CommonRateLimitTests/asset-has-no-decimals ", vm.toString(asset)
            )));
        }
    }

    function _concat(VmSafe.EthGetLogs[] memory left, VmSafe.EthGetLogs[] memory right)
        private pure returns (VmSafe.EthGetLogs[] memory joined)
    {
        joined = new VmSafe.EthGetLogs[](left.length + right.length);

        for (uint256 i; i < left.length; ++i) {
            joined[i] = left[i];
        }

        for (uint256 i; i < right.length; ++i) {
            joined[left.length + i] = right[i];
        }
    }

}
