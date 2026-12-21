// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { console } from "forge-std/console.sol";

import { IERC20 }   from "forge-std/interfaces/IERC20.sol";
import { IERC4626 } from "forge-std/interfaces/IERC4626.sol";

import { MainnetController } from "grove-alm-controller/src/MainnetController.sol";

import { ChainIdUtils } from "src/libraries/helpers/ChainId.sol";

import { Category, RateLimitIntegration, RateLimitTestHelpers } from "./CommonRateLimitTests.sol";
import { GroveLiquidityLayerContext }                           from "./CommonALMTestBase.sol";
import { RateLimitRegistry }                                    from "./RateLimitRegistry.sol";

abstract contract RateLimitE2ETests is RateLimitRegistry {

    uint256 internal constant E2E_UNITS = 1000;

    uint256 internal constant SHARE_DUST = 2;

    uint256 internal constant ASSET_DUST = 2;

    function test_ETHEREUM_AlmIntegrationsOperational() public onChain(ChainIdUtils.Ethereum()) {
        _testIntegrationsOperationalPrePost();
    }

    function test_AVALANCHE_IntegrationsOperational() public onChain(ChainIdUtils.Avalanche()) {
        _testIntegrationsOperationalPrePost();
    }

    function test_BASE_IntegrationsOperational() public onChain(ChainIdUtils.Base()) {
        _testIntegrationsOperationalPrePost();
    }

    function test_PLUME_IntegrationsOperational() public onChain(ChainIdUtils.Plume()) {
        _testIntegrationsOperationalPrePost();
    }

    function test_ROBINHOOD_IntegrationsOperational() public onChain(ChainIdUtils.Robinhood()) {
        _testIntegrationsOperationalPrePost();
    }

    function _testIntegrationsOperationalPrePost() internal {
        RateLimitIntegration[] memory base = _almIntegrations();

        console.log("E2E:", "pre-execution");

        _testIntegrationsOperational(base);

        executeAllPayloadsAndBridges();

        console.log("E2E:", "post-execution");

        _testIntegrationsOperational(RateLimitTestHelpers.applyDelta(base, _almRateLimitDelta()));
    }

    function _testIntegrationsOperational(RateLimitIntegration[] memory integrations) internal {
        uint256 failures;

        for (uint256 i; i < integrations.length; ++i) {
            uint256 snapshot = vm.snapshotState();

            try this.runIntegration(integrations[i]) {}
            catch Error(string memory reason) {
                console.log("E2E failed:", integrations[i].label, reason);
                ++failures;
            }
            catch (bytes memory data) {
                console.log("E2E failed:", integrations[i].label, vm.toString(data));
                ++failures;
            }

            vm.revertToState(snapshot);
        }

        assertEq(failures, 0, "RateLimitE2ETests/integrations-not-operational");
    }

    function runIntegration(RateLimitIntegration memory integration) external {
        require(msg.sender == address(this), "RateLimitE2ETests/internal-only");

        _runIntegration(integration);
    }

    function _runIntegration(RateLimitIntegration memory integration) internal {
        if (integration.category == Category.ERC4626) {
            _testERC4626Operational(integration);
            return;
        }

        console.log("No E2E runner yet:", integration.label);
    }

    function _testERC4626Operational(RateLimitIntegration memory integration) private {
        if (integration.entryId == bytes32(0)) {
            _testERC4626ExitOnly(integration);
            return;
        }

        GroveLiquidityLayerContext memory ctx = _getGroveLiquidityLayerContext();

        IERC4626 vault = IERC4626(integration.integration);
        IERC20   asset = IERC20(integration.asset);

        uint256 amount = _entryAmount(ctx, integration, vault);

        uint256 startingShares = vault.balanceOf(address(ctx.proxy));
        uint256 startingAssets = vault.convertToAssets(startingShares);

        uint256 entryLimit = ctx.rateLimits.getCurrentRateLimit(integration.entryId);

        // deal2 on a proxied token with no findable balance slot overwrites its implementation.
        if (asset.balanceOf(address(ctx.proxy)) < amount) {
            deal2(address(asset), address(ctx.proxy), amount);
        }

        uint256 assetsBefore = asset.balanceOf(address(ctx.proxy));

        vm.prank(ctx.relayer);
        uint256 shares = MainnetController(ctx.controller).depositERC4626(address(vault), amount);

        if (entryLimit != type(uint256).max) {
            assertEq(
                ctx.rateLimits.getCurrentRateLimit(integration.entryId),
                entryLimit - amount,
                string(abi.encodePacked("entry limit not debited ", integration.label))
            );
        }

        assertEq(
            asset.balanceOf(address(ctx.proxy)),
            assetsBefore - amount,
            string(abi.encodePacked("assets not pulled in ", integration.label))
        );

        assertGt(
            vault.convertToAssets(vault.balanceOf(address(ctx.proxy))),
            startingAssets,
            string(abi.encodePacked("position did not grow ", integration.label))
        );

        // sUSDe exits through a cooldown, so it has no 4626 withdraw key.
        if (integration.exitId == bytes32(0)) return;

        // A deposit rounds shares down, so exit on what it minted.
        uint256 exitAmount = vault.previewRedeem(shares);

        vm.prank(ctx.relayer);
        MainnetController(ctx.controller).withdrawERC4626(address(vault), exitAmount);

        assertEq(
            asset.balanceOf(address(ctx.proxy)),
            assetsBefore - amount + exitAmount,
            string(abi.encodePacked("assets not returned ", integration.label))
        );

        assertApproxEqAbs(
            exitAmount,
            amount,
            ASSET_DUST,
            string(abi.encodePacked("round trip lost value ", integration.label))
        );

        assertGe(
            vault.balanceOf(address(ctx.proxy)) + SHARE_DUST,
            startingShares,
            string(abi.encodePacked("shares lost ", integration.label))
        );
    }

    function _testERC4626ExitOnly(RateLimitIntegration memory integration) private {
        GroveLiquidityLayerContext memory ctx = _getGroveLiquidityLayerContext();

        IERC4626 vault = IERC4626(integration.integration);
        IERC20   asset = IERC20(integration.asset);

        uint256 amount = E2E_UNITS * 10 ** asset.decimals();

        vm.prank(ctx.relayer);
        vm.expectRevert("RateLimits/zero-maxAmount");
        MainnetController(ctx.controller).depositERC4626(address(vault), amount);

        if (vault.convertToAssets(vault.balanceOf(address(ctx.proxy))) == 0) {
            if (asset.balanceOf(address(ctx.proxy)) < amount) {
                deal2(address(asset), address(ctx.proxy), amount);
            }

            vm.startPrank(address(ctx.proxy));
            asset.approve(address(vault), amount);
            vault.deposit(amount, address(ctx.proxy));
            vm.stopPrank();
        }

        uint256 exitAmount  = vault.convertToAssets(vault.balanceOf(address(ctx.proxy)));
        uint256 maxWithdraw = vault.maxWithdraw(address(ctx.proxy));

        if (exitAmount > amount)                         exitAmount = amount;
        if (exitAmount > maxWithdraw && maxWithdraw > 0) exitAmount = maxWithdraw;

        require(exitAmount > 0, string(abi.encodePacked("nothing to withdraw ", integration.label)));

        uint256 assetsBefore = asset.balanceOf(address(ctx.proxy));

        vm.prank(ctx.relayer);
        MainnetController(ctx.controller).withdrawERC4626(address(vault), exitAmount);

        assertEq(
            asset.balanceOf(address(ctx.proxy)),
            assetsBefore + exitAmount,
            string(abi.encodePacked("assets not returned ", integration.label))
        );

        console.log("E2E exit-only, withdrew:", integration.label, exitAmount);
    }

    /// @dev Morpho Vault V2 reports a zero maxDeposit even with room, so zero means unknown.
    function _entryAmount(
        GroveLiquidityLayerContext memory ctx,
        RateLimitIntegration       memory integration,
        IERC4626                          vault
    ) private view returns (uint256 amount) {
        amount = E2E_UNITS * 10 ** IERC20(integration.asset).decimals();

        uint256 limit = ctx.rateLimits.getCurrentRateLimit(integration.entryId);
        uint256 cap   = vault.maxDeposit(address(ctx.proxy));

        if (limit < amount)            amount = limit;
        if (cap   < amount && cap > 0) amount = cap;

        require(amount > 0, string(abi.encodePacked("no capacity ", integration.label)));
    }

}
