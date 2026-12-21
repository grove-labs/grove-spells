// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.34;

import { Vm }     from "forge-std/Vm.sol";
import { IERC20 } from "forge-std/interfaces/IERC20.sol";

import { RecordedLogs } from "xchain-helpers/testing/utils/RecordedLogs.sol";

import { Avalanche } from "lib/grove-address-registry/src/Avalanche.sol";
import { Ethereum }  from "lib/grove-address-registry/src/Ethereum.sol";

import { IALMProxy } from "lib/grove-alm-controller/src/interfaces/IALMProxy.sol";

import { ChainIdUtils } from "src/libraries/helpers/ChainId.sol";

import { GroveTestBase } from "src/test-harness/GroveTestBase.sol";

interface ISafeLike {
    function getOwners() external view returns (address[] memory);
    function getThreshold() external view returns (uint256);
    function VERSION() external view returns (string memory);
}

contract GroveEthereum_20270114_Test is GroveTestBase {

    address internal constant AVALANCHE_GROVE_FOUNDATION = 0xE3EC4CC359E68c9dCE15Bf667b1aD37Df54a5a42;

    bytes32 internal constant ROLE_GRANTED_EVENT  = keccak256("RoleGranted(bytes32,address,address)");
    bytes32 internal constant ROLE_REVOKED_EVENT  = keccak256("RoleRevoked(bytes32,address,address)");
    bytes32 internal constant SAFE_RECEIVED_EVENT = keccak256("SafeReceived(address,uint256)");

    constructor() {
        id = "20270114";
    }

    function setUp() public {
        setupDomains("2026-12-17T10:11:59Z");
        deployPayloads();
    }

    function test_ETHEREUM_treasuryDistributionToGroveFoundation() public onChain(ChainIdUtils.Ethereum()) {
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

    function test_AVALANCHE_transferAlmProxyAvaxToGroveFoundation() public onChain(ChainIdUtils.Avalanche()) {
        IALMProxy almProxy = IALMProxy(Avalanche.ALM_PROXY);

        bytes32 controllerRole = almProxy.CONTROLLER();

        assertEq(controllerRole, keccak256("CONTROLLER"), "controller-role-mismatch");

        assertGt(AVALANCHE_GROVE_FOUNDATION.code.length,                   0,       "foundation-safe-not-deployed");
        assertEq(ISafeLike(AVALANCHE_GROVE_FOUNDATION).VERSION(),          "1.4.1", "foundation-safe-version");
        assertEq(ISafeLike(AVALANCHE_GROVE_FOUNDATION).getThreshold(),     4,       "foundation-safe-threshold");
        assertEq(ISafeLike(AVALANCHE_GROVE_FOUNDATION).getOwners().length, 7,       "foundation-safe-owner-count");

        assertTrue(almProxy.hasRole(bytes32(0), Avalanche.GROVE_EXECUTOR),      "executor-not-admin");
        assertFalse(almProxy.hasRole(controllerRole, Avalanche.GROVE_EXECUTOR), "executor-controller-before");
        assertTrue(almProxy.hasRole(controllerRole, Avalanche.ALM_CONTROLLER),  "alm-controller-not-controller-before");

        uint256 almProxyBalanceBefore   = Avalanche.ALM_PROXY.balance;
        uint256 foundationBalanceBefore = AVALANCHE_GROVE_FOUNDATION.balance;

        assertGe(almProxyBalanceBefore, 480_481.63e18, "alm-proxy-avax-balance-decreased");

        uint256 logsBefore = _getRecordedLogsLength();

        executeAllPayloadsAndBridges();

        assertEq(Avalanche.ALM_PROXY.balance,        0,                                               "alm-proxy-avax-not-sent");
        assertEq(AVALANCHE_GROVE_FOUNDATION.balance, foundationBalanceBefore + almProxyBalanceBefore, "foundation-avax-not-received");

        assertFalse(almProxy.hasRole(controllerRole, Avalanche.GROVE_EXECUTOR), "executor-controller-not-revoked");
        assertTrue(almProxy.hasRole(controllerRole, Avalanche.ALM_CONTROLLER),  "alm-controller-lost-controller");

        assertEq(
            _countAlmProxyRoleEvents(logsBefore, ROLE_GRANTED_EVENT, controllerRole, Avalanche.GROVE_EXECUTOR, Avalanche.GROVE_EXECUTOR),
            1,
            "role-granted-event-missing"
        );
        assertEq(
            _countAlmProxyRoleEvents(logsBefore, ROLE_REVOKED_EVENT, controllerRole, Avalanche.GROVE_EXECUTOR, Avalanche.GROVE_EXECUTOR),
            1,
            "role-revoked-event-missing"
        );
        assertEq(
            _countSafeReceivedEvents(logsBefore, AVALANCHE_GROVE_FOUNDATION, Avalanche.ALM_PROXY, almProxyBalanceBefore),
            1,
            "safe-received-event-missing"
        );
    }

    function _countAlmProxyRoleEvents(
        uint256 logsBefore,
        bytes32 eventSignature,
        bytes32 role,
        address account,
        address sender
    ) internal returns (uint256 count) {
        Vm.Log[] memory logs = RecordedLogs.getLogs();

        for (uint256 i = logsBefore; i < logs.length; ++i) {
            if (logs[i].emitter != Avalanche.ALM_PROXY || logs[i].topics.length != 4) continue;
            if (logs[i].topics[0] != eventSignature)                                  continue;
            if (logs[i].topics[1] != role)                                            continue;
            if (logs[i].topics[2] != bytes32(uint256(uint160(account))))              continue;
            if (logs[i].topics[3] != bytes32(uint256(uint160(sender))))               continue;

            ++count;
        }
    }

    function _countSafeReceivedEvents(
        uint256 logsBefore,
        address safe,
        address sender,
        uint256 value
    ) internal returns (uint256 count) {
        Vm.Log[] memory logs = RecordedLogs.getLogs();

        for (uint256 i = logsBefore; i < logs.length; ++i) {
            if (logs[i].emitter != safe || logs[i].topics.length != 2)   continue;
            if (logs[i].topics[0] != SAFE_RECEIVED_EVENT)                continue;
            if (logs[i].topics[1] != bytes32(uint256(uint160(sender))))  continue;
            if (abi.decode(logs[i].data, (uint256)) != value)            continue;

            ++count;
        }
    }

    function test_AVALANCHE_cctpV2ActionsSetEvents() public onChain(ChainIdUtils.Avalanche()) {
        vm.skip(true);
        // TODO: once PAYLOAD_AVALANCHE is set, assert ActionsSetQueued/ActionsSetExecuted from the relayed set.
    }

}
