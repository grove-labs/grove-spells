// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { Test }   from "forge-std/Test.sol";
import { VmSafe } from "forge-std/Vm.sol";

import { RoleMember, RoleRegistryDelta, RoleTestHelpers } from "./CommonRoleTests.sol";

contract RoleTestHelpersTest is Test {

    address constant TARGET = address(0x1000);
    address constant OTHER  = address(0x2000);
    address constant ALICE  = address(0xA11CE);
    address constant BOB    = address(0xB0B);

    bytes32 constant ROLE = keccak256("RELAYER");

    function test_replayGrantsAndRevokesInOrder() public pure {
        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](5);
        logs[0] = _roleLog(RoleTestHelpers.ROLE_GRANTED, bytes32(0), ALICE);
        logs[1] = _roleLog(RoleTestHelpers.ROLE_GRANTED, ROLE,       ALICE);
        logs[2] = _roleLog(RoleTestHelpers.ROLE_GRANTED, ROLE,       BOB);
        logs[3] = _roleLog(RoleTestHelpers.ROLE_REVOKED, ROLE,       ALICE);
        logs[4] = _roleLog(RoleTestHelpers.ROLE_REVOKED, bytes32(0), BOB);

        RoleMember[] memory members = RoleTestHelpers.replay(new RoleMember[](0), TARGET, logs);

        assertEq(members.length, 2);
        assertTrue(RoleTestHelpers.contains(members, TARGET, bytes32(0), ALICE));
        assertTrue(RoleTestHelpers.contains(members, TARGET, ROLE,       BOB));
        assertFalse(RoleTestHelpers.contains(members, TARGET, ROLE,      ALICE));
    }

    function test_replayGrantThenRevokeInOneTransactionLeavesNoMember() public pure {
        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](2);
        logs[0] = _roleLog(RoleTestHelpers.ROLE_GRANTED, ROLE, ALICE);
        logs[1] = _roleLog(RoleTestHelpers.ROLE_REVOKED, ROLE, ALICE);

        assertEq(RoleTestHelpers.replay(new RoleMember[](0), TARGET, logs).length, 0);
    }

    function test_replayKeepsMembersOfOtherTargets() public pure {
        RoleMember[] memory members = new RoleMember[](1);
        members[0] = RoleMember("", OTHER, ROLE, ALICE);

        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](2);
        logs[0] = _roleLog(RoleTestHelpers.ROLE_GRANTED, ROLE, ALICE);
        logs[1] = _roleLog(RoleTestHelpers.ROLE_GRANTED, ROLE, ALICE);

        members = RoleTestHelpers.replay(members, TARGET, logs);

        assertEq(members.length, 2);
        assertTrue(RoleTestHelpers.contains(members, OTHER,  ROLE, ALICE));
        assertTrue(RoleTestHelpers.contains(members, TARGET, ROLE, ALICE));
    }

    function test_replayIgnoresOtherEvents() public pure {
        VmSafe.EthGetLogs[] memory logs = new VmSafe.EthGetLogs[](2);
        logs[0] = _roleLog(keccak256("RoleAdminChanged(bytes32,bytes32,bytes32)"), ROLE, ALICE);
        logs[1].topics = new bytes32[](1);
        logs[1].topics[0] = RoleTestHelpers.ROLE_GRANTED;

        assertEq(RoleTestHelpers.replay(new RoleMember[](0), TARGET, logs).length, 0);
    }

    function test_applyDeltaGrantsAndRevokes() public pure {
        RoleRegistryDelta memory delta;
        delta.granted    = new RoleMember[](1);
        delta.granted[0] = RoleMember("TARGET RELAYER OTHER", TARGET, ROLE, OTHER);
        delta.revoked    = new RoleMember[](1);
        delta.revoked[0] = RoleMember("TARGET RELAYER ALICE", TARGET, ROLE, ALICE);

        RoleMember[] memory result = RoleTestHelpers.applyDelta(_base(), delta);

        assertEq(result.length, 2);
        assertEq(result[0].label, "TARGET RELAYER BOB");
        assertEq(result[1].label, "TARGET RELAYER OTHER");
    }

    function test_applyDeltaLeavesBaseUnchanged() public pure {
        RoleMember[] memory base = _base();

        RoleRegistryDelta memory delta;
        delta.revoked    = new RoleMember[](1);
        delta.revoked[0] = RoleMember("TARGET RELAYER ALICE", TARGET, ROLE, ALICE);

        RoleTestHelpers.applyDelta(base, delta);

        assertEq(base.length, 2);
        assertEq(base[0].account, ALICE);
        assertEq(base[1].account, BOB);
    }

    function test_applyDeltaRevokeThenGrantSameMember() public pure {
        RoleRegistryDelta memory delta;
        delta.revoked    = new RoleMember[](1);
        delta.revoked[0] = RoleMember("TARGET RELAYER ALICE", TARGET, ROLE, ALICE);
        delta.granted    = new RoleMember[](1);
        delta.granted[0] = RoleMember("TARGET RELAYER ALICE", TARGET, ROLE, ALICE);

        RoleMember[] memory result = RoleTestHelpers.applyDelta(_base(), delta);

        assertEq(result.length, 2);
        assertTrue(RoleTestHelpers.contains(result, TARGET, ROLE, ALICE));
    }

    function test_applyDeltaRevertsOnRevokingUnregisteredRole() public {
        RoleRegistryDelta memory delta;
        delta.revoked    = new RoleMember[](1);
        delta.revoked[0] = RoleMember("OTHER RELAYER ALICE", OTHER, ROLE, ALICE);

        vm.expectRevert(bytes("CommonRoleTests/delta-revokes-unregistered-role OTHER RELAYER ALICE"));
        this.applyDelta(_base(), delta);
    }

    function test_applyDeltaRevertsOnGrantingRegisteredRole() public {
        RoleRegistryDelta memory delta;
        delta.granted    = new RoleMember[](1);
        delta.granted[0] = RoleMember("TARGET RELAYER BOB", TARGET, ROLE, BOB);

        vm.expectRevert(bytes("CommonRoleTests/delta-grants-registered-role TARGET RELAYER BOB"));
        this.applyDelta(_base(), delta);
    }

    function applyDelta(RoleMember[] memory base, RoleRegistryDelta memory delta)
        external pure returns (RoleMember[] memory)
    {
        return RoleTestHelpers.applyDelta(base, delta);
    }

    function _base() private pure returns (RoleMember[] memory base) {
        base = new RoleMember[](2);
        base[0] = RoleMember("TARGET RELAYER ALICE", TARGET, ROLE, ALICE);
        base[1] = RoleMember("TARGET RELAYER BOB",   TARGET, ROLE, BOB);
    }

    function _roleLog(bytes32 topic0, bytes32 role, address account)
        private pure returns (VmSafe.EthGetLogs memory log)
    {
        log.emitter   = TARGET;
        log.topics    = new bytes32[](4);
        log.topics[0] = topic0;
        log.topics[1] = role;
        log.topics[2] = bytes32(uint256(uint160(account)));
        log.topics[3] = bytes32(uint256(uint160(OTHER)));
    }

}
