// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { StdChains } from "forge-std/StdChains.sol";

import { Ethereum } from "grove-address-registry/Ethereum.sol";
import { Base }     from "grove-address-registry/Base.sol";

import { IRateLimits } from "grove-alm-controller/src/interfaces/IRateLimits.sol";

import { IExecutor } from "lib/grove-gov-relay/src/interfaces/IExecutor.sol";

import { Domain, DomainHelpers } from "xchain-helpers/testing/Domain.sol";
import { RecordedLogs }  from "xchain-helpers/testing/utils/RecordedLogs.sol";

import { ChainId, ChainIdUtils } from "src/libraries/helpers/ChainId.sol";

import { RateLimitTestHelpers } from "./CommonRateLimitTests.sol";
import { SpellRunner }          from "./SpellRunner.sol";

contract MockRateLimitPayload {

    address public immutable rateLimits;
    bytes32 public immutable key;

    constructor(address rateLimits_, bytes32 key_) {
        rateLimits = rateLimits_;
        key        = key_;
    }

    function isExecutable() external pure returns (bool) {
        return true;
    }

    function execute() external {
        IRateLimits(rateLimits).setRateLimitData(key, 1_000_000e6, uint256(1_000_000e6) / 1 days);
    }

}

contract PreviousSpellCaptureTest is SpellRunner {

    using DomainHelpers for Domain;
    using DomainHelpers for StdChains.Chain;

    bytes32 internal constant RATE_LIMIT_DATA_SET =
        keccak256("RateLimitDataSet(bytes32,uint256,uint256,uint256,uint256)");

    bytes32 internal constant KEY = keccak256("PREVIOUS_SPELL_CAPTURE_PROBE");

    function setUp() public {
        chainData[ChainIdUtils.Ethereum()].domain = getChain("mainnet").createFork(26646332);
        chainData[ChainIdUtils.Base()].domain     = getChain("base").createFork(71376122);
        chainData[ChainIdUtils.Base()].executor   = IExecutor(Base.GROVE_EXECUTOR);

        RecordedLogs.init();

        chainData[ChainIdUtils.Ethereum()].domain.selectFork();
        address mainnetPayload = address(new MockRateLimitPayload(Ethereum.ALM_RATE_LIMITS, KEY));
        executePreviousMainnetPayload(mainnetPayload, mainnetPayload.codehash);

        chainData[ChainIdUtils.Base()].domain.selectFork();
        address basePayload = address(new MockRateLimitPayload(Base.ALM_RATE_LIMITS, KEY));
        executePreviousForeignPayload(ChainIdUtils.Base(), basePayload, basePayload.codehash);
    }

    function test_previousMainnetSpellKeyVisibleToPreExecutionReplay() public view {
        assertTrue(RateLimitTestHelpers.containsKey(
            _capturedKeys(ChainIdUtils.Ethereum(), Ethereum.ALM_RATE_LIMITS),
            KEY
        ));
    }

    function test_previousForeignSpellKeyVisibleToPreExecutionReplay() public view {
        assertTrue(RateLimitTestHelpers.containsKey(
            _capturedKeys(ChainIdUtils.Base(), Base.ALM_RATE_LIMITS),
            KEY
        ));
    }

    function test_previousSpellLogsStayOnTheirChain() public view {
        assertFalse(RateLimitTestHelpers.containsKey(
            _capturedKeys(ChainIdUtils.Ethereum(), Base.ALM_RATE_LIMITS),
            KEY
        ));
    }

    function _capturedKeys(ChainId chain, address rateLimits) internal view returns (bytes32[] memory keys) {
        CapturedLog[] storage captured = executionLogs[chain];

        for (uint256 i; i < captured.length; ++i) {
            if (captured[i].emitter != rateLimits)            continue;
            if (captured[i].topics.length < 2)                continue;
            if (captured[i].topics[0] != RATE_LIMIT_DATA_SET) continue;

            ( uint256 maxAmount,,, ) = abi.decode(captured[i].data, (uint256, uint256, uint256, uint256));

            keys = RateLimitTestHelpers.applyEvent(keys, captured[i].topics[1], maxAmount);
        }
    }

}
