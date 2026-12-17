// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.34;

import { Ethereum } from "lib/grove-address-registry/src/Ethereum.sol";

import { MainnetController } from "lib/grove-alm-controller/src/MainnetController.sol";
import { RateLimitHelpers }  from "lib/grove-alm-controller/src/RateLimitHelpers.sol";

import { GrovePayloadEthereum } from "src/libraries/payloads/GrovePayloadEthereum.sol";

interface IERC20Like {
    function transfer(address recipient, uint256 amount) external returns (bool);
}

interface IRateLimitsLike {
    function setRateLimitData(bytes32 key, uint256 maxAmount, uint256 slope) external;
}

/**
 * @title  December 17, 2026 Grove Ethereum Proposal
 * @author Grove Labs
 */
contract GroveEthereum_20261217 is GrovePayloadEthereum {

    function _execute() internal override {
        // [Ethereum] Item 1: transfer the December 2026 grant to the Grove Foundation.
        //   Forum : https://forum.skyeco.com/t/december-17-2026-proposed-changes-to-grove-for-upcoming-spell/28566
        _transferDecemberGrantToGroveFoundation();

        // [Ethereum] Item 2: lower the Uniswap v3 AUSD/USDC swap rate limits for USDC and AUSD.
        //   Forum : https://forum.skyeco.com/t/december-17-2026-proposed-changes-to-grove-for-upcoming-spell/28566
        _lowerUniswapV3AusdUsdcSwapRateLimits();
    }

    function _transferDecemberGrantToGroveFoundation() internal {
        require(IERC20Like(Ethereum.USDS).transfer(Ethereum.GROVE_FOUNDATION, 800_000e18));
    }

    function _lowerUniswapV3AusdUsdcSwapRateLimits() internal {
        bytes32 usdcSwapKey = RateLimitHelpers.makeAssetDestinationKey(
            MainnetController(Ethereum.ALM_CONTROLLER).LIMIT_UNISWAP_V3_SWAP(),
            Ethereum.USDC,
            Ethereum.UNISWAP_V3_AUSD_USDC
        );
        bytes32 ausdSwapKey = RateLimitHelpers.makeAssetDestinationKey(
            MainnetController(Ethereum.ALM_CONTROLLER).LIMIT_UNISWAP_V3_SWAP(),
            Ethereum.AUSD,
            Ethereum.UNISWAP_V3_AUSD_USDC
        );

        IRateLimitsLike(Ethereum.ALM_RATE_LIMITS).setRateLimitData({
            key       : usdcSwapKey,
            maxAmount : 5_000_000e6,                    // BEFORE: 5_000_000e6
            slope     : 10_000_000e6 / uint256(1 days)  // BEFORE: 100_000_000e6 / 1 days
        });
        IRateLimitsLike(Ethereum.ALM_RATE_LIMITS).setRateLimitData({
            key       : ausdSwapKey,
            maxAmount : 5_000_000e6,                    // BEFORE: 5_000_000e6
            slope     : 10_000_000e6 / uint256(1 days)  // BEFORE: 100_000_000e6 / 1 days
        });
    }

}
