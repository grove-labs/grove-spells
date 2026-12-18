// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { console } from "forge-std/console.sol";
import { Test }    from "forge-std/Test.sol";
import { VmSafe }  from "forge-std/Vm.sol";

import { IAccessControl } from "openzeppelin-contracts/contracts/access/IAccessControl.sol";

import { ChainId, ChainIdUtils } from "src/libraries/helpers/ChainId.sol";

import { CommonPauTestBase } from "./CommonPauTestBase.sol";
import { EventReplay }       from "./EventReplay.sol";

struct RoleMember {
    string  label;
    address target;
    bytes32 role;
    address account;
}

struct RoleRegistryDelta {
    RoleMember[] granted;
    RoleMember[] revoked;
}

struct RoleChange {
    RoleMember member;
    bool       granted;
    uint256    changedAtBlock;
}

library RoleTestHelpers {

    bytes32 internal constant ROLE_GRANTED = keccak256("RoleGranted(bytes32,address,address)");
    bytes32 internal constant ROLE_REVOKED = keccak256("RoleRevoked(bytes32,address,address)");

    function topics() internal pure returns (bytes32[] memory topic0s) {
        topic0s = new bytes32[](2);
        topic0s[0] = ROLE_GRANTED;
        topic0s[1] = ROLE_REVOKED;
    }

    function replay(RoleMember[] memory members, address target, VmSafe.EthGetLogs[] memory logs)
        internal pure returns (RoleMember[] memory)
    {
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].topics.length < 3) continue;

            bytes32 role    = logs[i].topics[1];
            address account = address(uint160(uint256(logs[i].topics[2])));

            if (logs[i].topics[0] == ROLE_GRANTED) {
                if (!contains(members, target, role, account)) {
                    members = _append(members, RoleMember("", target, role, account));
                }
            } else if (logs[i].topics[0] == ROLE_REVOKED) {
                members = remove(members, target, role, account);
            }
        }

        return members;
    }

    function applyDelta(RoleMember[] memory base, RoleRegistryDelta memory delta)
        internal pure returns (RoleMember[] memory result)
    {
        result = base;

        for (uint256 i; i < delta.revoked.length; ++i) {
            RoleMember memory member = delta.revoked[i];

            require(
                contains(result, member.target, member.role, member.account),
                string(abi.encodePacked("CommonRoleTests/delta-revokes-unregistered-role ", member.label))
            );

            result = remove(result, member.target, member.role, member.account);
        }

        for (uint256 i; i < delta.granted.length; ++i) {
            RoleMember memory member = delta.granted[i];

            require(
                !contains(result, member.target, member.role, member.account),
                string(abi.encodePacked("CommonRoleTests/delta-grants-registered-role ", member.label))
            );

            result = _append(result, member);
        }
    }

    function applyChanges(RoleMember[] memory members, RoleChange[] memory changes, uint256 forkBlock)
        internal pure returns (RoleMember[] memory)
    {
        for (uint256 i; i < changes.length; ++i) {
            RoleMember memory member = changes[i].member;

            bool registered = contains(members, member.target, member.role, member.account);

            if (changes[i].granted) {
                require(
                    registered,
                    string(abi.encodePacked("CommonRoleTests/granted-role-not-registered ", member.label))
                );
            } else {
                require(
                    !registered,
                    string(abi.encodePacked("CommonRoleTests/revoked-role-still-registered ", member.label))
                );
            }

            if (forkBlock >= changes[i].changedAtBlock) continue;

            members = changes[i].granted
                ? remove(members, member.target, member.role, member.account)
                : _append(members, member);
        }

        return members;
    }

    function contains(RoleMember[] memory members, address target, bytes32 role, address account)
        internal pure returns (bool)
    {
        return _indexOf(members, target, role, account) < members.length;
    }

    function remove(RoleMember[] memory members, address target, bytes32 role, address account)
        internal pure returns (RoleMember[] memory result)
    {
        uint256 index = _indexOf(members, target, role, account);

        if (index == members.length) return members;

        result = new RoleMember[](members.length - 1);

        for (uint256 i; i < index; ++i) {
            result[i] = members[i];
        }
        for (uint256 i = index + 1; i < members.length; ++i) {
            result[i - 1] = members[i];
        }
    }

    function _indexOf(RoleMember[] memory members, address target, bytes32 role, address account)
        private pure returns (uint256)
    {
        for (uint256 i; i < members.length; ++i) {
            if (members[i].target == target && members[i].role == role && members[i].account == account) return i;
        }

        return members.length;
    }

    function _append(RoleMember[] memory members, RoleMember memory member)
        private pure returns (RoleMember[] memory result)
    {
        result = new RoleMember[](members.length + 1);

        for (uint256 i; i < members.length; ++i) {
            result[i] = members[i];
        }

        result[members.length] = member;
    }

}

abstract contract RoleChecks is Test {

    function _expectedRoleAdmin(address, bytes32) internal view virtual returns (bytes32) {
        return bytes32(0);
    }

    function _registeredTargets(address[] memory targets, RoleMember[] memory members)
        internal pure returns (address[] memory registered)
    {
        registered = new address[](targets.length);

        uint256 count;

        for (uint256 i; i < targets.length; ++i) {
            for (uint256 j; j < members.length; ++j) {
                if (members[j].target != targets[i]) continue;

                registered[count++] = targets[i];
                break;
            }
        }

        assembly ("memory-safe") { mstore(registered, count) }
    }

    function _checkRoles(string memory phase, RoleMember[] memory expected, RoleMember[] memory live) internal {
        console.log("Role coverage:", phase);

        uint256 notLive;

        for (uint256 i; i < expected.length; ++i) {
            RoleMember memory member = expected[i];

            require(
                IAccessControl(member.target).hasRole(member.role, member.account) ==
                    RoleTestHelpers.contains(live, member.target, member.role, member.account),
                string(abi.encodePacked("CommonRoleTests/replay-disagrees-with-hasRole ", member.label))
            );

            require(
                IAccessControl(member.target).getRoleAdmin(member.role) == _expectedRoleAdmin(member.target, member.role),
                string(abi.encodePacked("CommonRoleTests/unexpected-role-admin ", member.label))
            );

            if (!RoleTestHelpers.contains(live, member.target, member.role, member.account)) {
                console.log("Registered role is not live:", member.label);
                ++notLive;
                continue;
            }

            live = RoleTestHelpers.remove(live, member.target, member.role, member.account);
        }

        for (uint256 i; i < live.length; ++i) {
            console.log(
                string(abi.encodePacked(
                    "Unregistered role: target ", vm.toString(live[i].target),
                    " role ",                     vm.toString(live[i].role),
                    " account ",                  vm.toString(live[i].account)
                ))
            );

            require(
                IAccessControl(live[i].target).hasRole(live[i].role, live[i].account),
                "CommonRoleTests/replay-disagrees-with-hasRole"
            );
        }

        assertEq(live.length, 0, "CommonRoleTests/roles-not-registered");
        assertEq(notLive,     0, "CommonRoleTests/registered-roles-not-live");
    }

}

abstract contract CommonRoleTests is CommonPauTestBase, RoleChecks {

    function _roleTargets() internal view virtual returns (address[] memory);
    function _roleMembers() internal view virtual returns (RoleMember[] memory);
    function _roleChanges() internal view virtual returns (RoleChange[] memory);

    function _roleDelta() internal view virtual returns (RoleRegistryDelta memory delta) {}

    function test_ETHEREUM_RolesRegistered() public onChain(ChainIdUtils.Ethereum()) {
        _testRolesPrePost();
    }

    function test_AVALANCHE_RolesRegistered() public onChain(ChainIdUtils.Avalanche()) {
        _testRolesPrePost();
    }

    function test_BASE_RolesRegistered() public onChain(ChainIdUtils.Base()) {
        _testRolesPrePost();
    }

    function test_PLUME_RolesRegistered() public onChain(ChainIdUtils.Plume()) {
        _testRolesPrePost();
    }

    function test_ROBINHOOD_RolesRegistered() public onChain(ChainIdUtils.Robinhood()) {
        _testRolesPrePost();
    }

    function _testRolesPrePost() internal {
        ChainId chain = ChainIdUtils.fromUint(block.chainid);

        address[]    memory targets = _roleTargets();
        RoleMember[] memory base    = RoleTestHelpers.applyChanges(_roleMembers(), _roleChanges(), block.number);

        VmSafe.EthGetLogs[][] memory onChainLogs = new VmSafe.EthGetLogs[][](targets.length);

        for (uint256 i; i < targets.length; ++i) {
            onChainLogs[i] = EventReplay.fetchLogs(targets[i], RoleTestHelpers.topics(), 0);
        }

        _checkRoles("pre-execution", base, _liveRoles(_registeredTargets(targets, base), onChainLogs, chain, targets));

        executeAllPayloadsAndBridges();

        RoleMember[] memory expected = RoleTestHelpers.applyDelta(base, _roleDelta());

        _checkRoles("post-execution", expected, _liveRoles(targets, onChainLogs, chain, targets));
    }

    function _liveRoles(
        address[]             memory checked,
        VmSafe.EthGetLogs[][] memory onChainLogs,
        ChainId                      chain,
        address[]             memory targets
    ) internal view returns (RoleMember[] memory live) {
        live = new RoleMember[](0);

        for (uint256 i; i < targets.length; ++i) {
            if (!_containsAddress(checked, targets[i])) continue;

            live = RoleTestHelpers.replay(
                live,
                targets[i],
                EventReplay.merge(onChainLogs[i], executionLogs[chain], targets[i], RoleTestHelpers.topics())
            );
        }
    }

    function _containsAddress(address[] memory values, address value) private pure returns (bool) {
        for (uint256 i; i < values.length; ++i) {
            if (values[i] == value) return true;
        }

        return false;
    }

}
