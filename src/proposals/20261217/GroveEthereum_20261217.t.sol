// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.34;

import { IERC20 } from "forge-std/interfaces/IERC20.sol";

import { Ethereum } from "lib/grove-address-registry/src/Ethereum.sol";

import { MainnetController } from "lib/grove-alm-controller/src/MainnetController.sol";
import { RateLimitHelpers }  from "lib/grove-alm-controller/src/RateLimitHelpers.sol";

import { makeAddressKey, makeAddressAddressKey } from "diamond-pau/libraries/RateLimitHelpers.sol";

import { ChainIdUtils }               from "src/libraries/helpers/ChainId.sol";
import { GroveLiquidityLayerHelpers } from "src/libraries/helpers/GroveLiquidityLayerHelpers.sol";

import { IRateLimitsLike } from "src/test-harness/CommonTestBase.sol";
import { GroveTestBase }   from "src/test-harness/GroveTestBase.sol";

contract GroveEthereum_20261217_Test is GroveTestBase {

    address internal constant PAYLOAD_ETHEREUM = 0x8Ed8e56E73B456728FAD04D8DeC67cB83A1C0102;

    constructor() {
        id = "20261217";
    }

    function setUp() public {
        setupDomains("2026-12-09T18:02:00Z");

        chainData[ChainIdUtils.Ethereum()].payload = PAYLOAD_ETHEREUM;
    }

    function test_ETHEREUM_transferDecemberGrantToGroveFoundation() public onChain(ChainIdUtils.Ethereum()) {
        IERC20 usds = IERC20(Ethereum.USDS);

        uint256 subProxyUsdsStart   = usds.balanceOf(Ethereum.GROVE_PROXY);
        uint256 foundationUsdsStart = usds.balanceOf(Ethereum.GROVE_FOUNDATION);

        assertGe(subProxyUsdsStart, 800_000e18, "grove-proxy-insufficient-usds-balance");

        uint256[] memory expectedAmounts = new uint256[](1);
        expectedAmounts[0] = 800_000e18;

        uint256 logsBefore = _getRecordedLogsLength();

        executeAllPayloadsAndBridges();

        _assertErc20TransferEvents({
            token           : Ethereum.USDS,
            from            : Ethereum.GROVE_PROXY,
            to              : Ethereum.GROVE_FOUNDATION,
            logsBefore      : logsBefore,
            expectedAmounts : expectedAmounts
        });

        assertEq(usds.balanceOf(Ethereum.GROVE_PROXY),      subProxyUsdsStart - 800_000e18,   "grove-proxy-usds-not-decreased");
        assertEq(usds.balanceOf(Ethereum.GROVE_FOUNDATION), foundationUsdsStart + 800_000e18, "foundation-usds-not-increased");
    }

    function test_ETHEREUM_lowerUniswapV3AusdUsdcSwapRateLimits() public onChain(ChainIdUtils.Ethereum()) {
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

        _assertRateLimit(usdcSwapKey, 5_000_000e6, 100_000_000e6 / uint256(1 days));
        _assertRateLimit(ausdSwapKey, 5_000_000e6, 100_000_000e6 / uint256(1 days));

        executeAllPayloadsAndBridges();

        _assertRateLimit(usdcSwapKey, 5_000_000e6, 10_000_000e6 / uint256(1 days));
        _assertRateLimit(ausdSwapKey, 5_000_000e6, 10_000_000e6 / uint256(1 days));
    }

    function test_ETHEREUM_uniswapV3AusdUsdcLpRateLimitsUnchanged() public onChain(ChainIdUtils.Ethereum()) {
        _assertUniswapV3AusdUsdcLpRateLimits();

        executeAllPayloadsAndBridges();

        _assertUniswapV3AusdUsdcLpRateLimits();
    }

    function test_ETHEREUM_pauUniswapV3AusdUsdcRateLimitsUnchanged() public onChain(ChainIdUtils.Ethereum()) {
        IRateLimitsLike pauRateLimits = IRateLimitsLike(Ethereum.PAU_RATE_LIMITS);

        bytes32 usdcSwapKey = makeAddressAddressKey(GroveLiquidityLayerHelpers.LIMIT_UNISWAP_V3_SWAP, Ethereum.USDC, Ethereum.UNISWAP_V3_AUSD_USDC);
        bytes32 ausdSwapKey = makeAddressAddressKey(GroveLiquidityLayerHelpers.LIMIT_UNISWAP_V3_SWAP, Ethereum.AUSD, Ethereum.UNISWAP_V3_AUSD_USDC);

        bytes memory usdcSwapBefore = abi.encode(pauRateLimits.getRateLimitData(usdcSwapKey));
        bytes memory ausdSwapBefore = abi.encode(pauRateLimits.getRateLimitData(ausdSwapKey));

        _assertPauUniswapV3AusdUsdcLpRateLimits();

        executeAllPayloadsAndBridges();

        assertEq(abi.encode(pauRateLimits.getRateLimitData(usdcSwapKey)), usdcSwapBefore, "pau-usdc-swap-rate-limit-changed");
        assertEq(abi.encode(pauRateLimits.getRateLimitData(ausdSwapKey)), ausdSwapBefore, "pau-ausd-swap-rate-limit-changed");

        _assertPauUniswapV3AusdUsdcLpRateLimits();
    }

    function _assertUniswapV3AusdUsdcLpRateLimits() internal view {
        MainnetController controller = MainnetController(Ethereum.ALM_CONTROLLER);

        address[2] memory tokens = [Ethereum.USDC, Ethereum.AUSD];

        for (uint256 i; i < tokens.length; ++i) {
            _assertRateLimit(
                RateLimitHelpers.makeAssetDestinationKey(controller.LIMIT_UNISWAP_V3_DEPOSIT(), tokens[i], Ethereum.UNISWAP_V3_AUSD_USDC),
                25_000_000e6,
                25_000_000e6 / uint256(1 days)
            );
            _assertUnlimitedRateLimit(
                RateLimitHelpers.makeAssetDestinationKey(controller.LIMIT_UNISWAP_V3_WITHDRAW(), tokens[i], Ethereum.UNISWAP_V3_AUSD_USDC)
            );
        }
    }

    function _assertPauUniswapV3AusdUsdcLpRateLimits() internal view {
        address pool = Ethereum.UNISWAP_V3_AUSD_USDC;

        address[2] memory tokens = [Ethereum.USDC, Ethereum.AUSD];

        for (uint256 i; i < tokens.length; ++i) {
            _assertPauRateLimit(
                makeAddressAddressKey(GroveLiquidityLayerHelpers.LIMIT_UNISWAP_V3_DEPOSIT, tokens[i], pool),
                25_000_000e6,
                25_000_000e6 / uint256(1 days)
            );
            _assertPauUnlimitedRateLimit(makeAddressAddressKey(GroveLiquidityLayerHelpers.LIMIT_UNISWAP_V3_WITHDRAW, tokens[i], pool));
        }

        _assertPauRateLimit(makeAddressKey(GroveLiquidityLayerHelpers.LIMIT_UNISWAP_V3_DEPOSIT, pool), 25_000_000e18, 25_000_000e18 / uint256(1 days));
        _assertPauUnlimitedRateLimit(makeAddressKey(GroveLiquidityLayerHelpers.LIMIT_UNISWAP_V3_WITHDRAW, pool));
    }

}
