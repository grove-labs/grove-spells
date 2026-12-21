// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { Vm, VmSafe } from "forge-std/Vm.sol";

import { AccessControl } from "openzeppelin-contracts/contracts/access/AccessControl.sol";

import { ChainId, ChainIdUtils } from "src/libraries/helpers/ChainId.sol";

import { RoleChecks, RoleMember, RoleTestHelpers } from "./CommonRoleTests.sol";
import { EventReplay }                             from "./EventReplay.sol";
import { SpellRunner }                             from "./SpellRunner.sol";

contract AccessControlMock is AccessControl {

    function grant(bytes32 role, address account) external {
        _grantRole(role, account);
    }

    function revoke(bytes32 role, address account) external {
        _revokeRole(role, account);
    }

    function setRoleAdmin(bytes32 role, bytes32 adminRole) external {
        _setRoleAdmin(role, adminRole);
    }

}

contract RoleChecksTest is RoleChecks, SpellRunner {

    address constant ALICE = address(0xA11CE);
    address constant BOB   = address(0xB0B);

    bytes32 constant ROLE       = keccak256("RELAYER");
    bytes32 constant ADMIN_ROLE = keccak256("MANAGER_ADMIN_ROLE");

    AccessControlMock target;

    mapping(address => mapping(bytes32 => bytes32)) expectedAdmin;

    function setUp() public {
        target = new AccessControlMock();
        target.grant(ROLE, ALICE);
        target.grant(ROLE, BOB);
    }

    function test_checkRolesPassesWhenRegistryMatchesLiveRoles() public {
        this.checkRoles(_members(ALICE, BOB), _members(ALICE, BOB));
    }

    function test_checkRolesRevertsOnUnregisteredLiveRole() public {
        vm.expectRevert(bytes("CommonRoleTests/roles-not-registered: 1 != 0"));
        this.checkRoles(_members(ALICE), _members(ALICE, BOB));
    }

    function test_checkRolesRevertsOnRegisteredRoleNoLongerLive() public {
        target.revoke(ROLE, BOB);

        vm.expectRevert(bytes("CommonRoleTests/registered-roles-not-live: 1 != 0"));
        this.checkRoles(_members(ALICE, BOB), _members(ALICE));
    }

    function test_checkRolesRevertsWhenReplayOfRegisteredRoleDisagreesWithHasRole() public {
        target.revoke(ROLE, BOB);

        vm.expectRevert(bytes("CommonRoleTests/replay-disagrees-with-hasRole TARGET RELAYER BOB"));
        this.checkRoles(_members(ALICE, BOB), _members(ALICE, BOB));
    }

    function test_checkRolesRevertsWhenReplayOfUnregisteredRoleDisagreesWithHasRole() public {
        target.revoke(ROLE, BOB);

        vm.expectRevert(bytes("CommonRoleTests/replay-disagrees-with-hasRole"));
        this.checkRoles(_members(ALICE), _members(ALICE, BOB));
    }

    function test_checkRolesRevertsOnUnexpectedRoleAdmin() public {
        target.setRoleAdmin(ROLE, ADMIN_ROLE);

        vm.expectRevert(bytes("CommonRoleTests/unexpected-role-admin TARGET RELAYER ALICE"));
        this.checkRoles(_members(ALICE, BOB), _members(ALICE, BOB));
    }

    function test_checkRolesAcceptsOverriddenRoleAdmin() public {
        target.setRoleAdmin(ROLE, ADMIN_ROLE);
        expectedAdmin[address(target)][ROLE] = ADMIN_ROLE;

        this.checkRoles(_members(ALICE, BOB), _members(ALICE, BOB));
    }

    function test_registeredTargetsDropsOnlyTargetsWithoutMembers() public {
        AccessControlMock other = new AccessControlMock();
        AccessControlMock empty = new AccessControlMock();

        address[] memory targets = new address[](3);
        targets[0] = address(target);
        targets[1] = address(empty);
        targets[2] = address(other);

        RoleMember[] memory members = new RoleMember[](2);
        members[0] = RoleMember("OTHER RELAYER ALICE",  address(other),  ROLE, ALICE);
        members[1] = RoleMember("TARGET RELAYER ALICE", address(target), ROLE, ALICE);

        address[] memory registered = _registeredTargets(targets, members);

        assertEq(registered.length, 2);
        assertEq(registered[0], address(target));
        assertEq(registered[1], address(other));
    }

    function test_preExecutionCheckCountsRoleGrantedByPreviousSpell() public {
        AccessControlMock previous = new AccessControlMock();
        ChainId           chain    = ChainIdUtils.Ethereum();

        vm.recordLogs();
        previous.grant(ROLE, ALICE);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        for (uint256 i; i < logs.length; ++i) {
            CapturedLog storage captured = executionLogs[chain].push();

            captured.emitter = logs[i].emitter;
            captured.topics  = logs[i].topics;
            captured.data    = logs[i].data;
        }

        RoleMember[] memory expected = new RoleMember[](1);
        expected[0] = RoleMember("PREVIOUS RELAYER ALICE", address(previous), ROLE, ALICE);

        RoleMember[] memory live = RoleTestHelpers.replay(
            new RoleMember[](0),
            address(previous),
            EventReplay.merge(new VmSafe.EthGetLogs[](0), executionLogs[chain], address(previous), RoleTestHelpers.topics())
        );

        assertEq(live.length, 1);

        this.checkRoles(expected, live);
    }

    function checkRoles(RoleMember[] memory expected, RoleMember[] memory live) external {
        _checkRoles("unit", expected, live);
    }

    function _expectedRoleAdmin(address target_, bytes32 role) internal view override returns (bytes32) {
        bytes32 admin = expectedAdmin[target_][role];

        return admin == bytes32(0) ? super._expectedRoleAdmin(target_, role) : admin;
    }

    function _members(address account) private view returns (RoleMember[] memory members) {
        members = new RoleMember[](1);
        members[0] = _member(account);
    }

    function _members(address a, address b) private view returns (RoleMember[] memory members) {
        members = new RoleMember[](2);
        members[0] = _member(a);
        members[1] = _member(b);
    }

    function _member(address account) private view returns (RoleMember memory) {
        return RoleMember(account == ALICE ? "TARGET RELAYER ALICE" : "TARGET RELAYER BOB", address(target), ROLE, account);
    }

}
