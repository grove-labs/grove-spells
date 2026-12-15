// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

import { Ethereum }  from "lib/grove-address-registry/src/Ethereum.sol";
import { Avalanche } from "lib/grove-address-registry/src/Avalanche.sol";
import { Base }      from "lib/grove-address-registry/src/Base.sol";
import { Plume }     from "lib/grove-address-registry/src/Plume.sol";
import { Robinhood } from "lib/grove-address-registry/src/Robinhood.sol";

import { ChainId, ChainIdUtils } from "src/libraries/helpers/ChainId.sol";

import { CommonRoleTests, RoleMember } from "./CommonRoleTests.sol";

abstract contract RoleRegistry is CommonRoleTests {

    bytes32 internal constant DEFAULT_ADMIN_ROLE = 0x00;
    bytes32 internal constant RELAYER            = keccak256("RELAYER");
    bytes32 internal constant FREEZER            = keccak256("FREEZER");
    bytes32 internal constant SUBMISSION_ROLE    = keccak256("SUBMISSION_ROLE");
    bytes32 internal constant GUARDIAN_ROLE      = keccak256("GUARDIAN_ROLE");

    address internal constant ETHEREUM_LEGACY_CONTROLLER_1  = 0x3048386E09c72C20FB268a37d2B630D7f2Ee9138;
    address internal constant ETHEREUM_LEGACY_CONTROLLER_2  = 0xB111E07c8B939b0Fe701710b365305F7F23B0edd;
    address internal constant AVALANCHE_LEGACY_CONTROLLER_1 = 0xEc4Cb675AF8C8665903025C2812d1234A1708bb6;
    address internal constant AVALANCHE_LEGACY_CONTROLLER_2 = 0x734266cE1E49b148eF633f2E0358382488064999;

    function _roleTargets() internal view virtual override returns (address[] memory) {
        ChainId chain = ChainIdUtils.fromUint(block.chainid);

        if (chain == ChainIdUtils.Ethereum())  return _roleTargetsEthereum();
        if (chain == ChainIdUtils.Avalanche()) return _roleTargetsAvalanche();
        if (chain == ChainIdUtils.Base())      return _roleTargetsBase();
        if (chain == ChainIdUtils.Plume())     return _roleTargetsPlume();
        if (chain == ChainIdUtils.Robinhood()) return _roleTargetsRobinhood();

        revert("RoleRegistry/no-role-targets-for-chain");
    }

    function _roleMembers() internal view virtual override returns (RoleMember[] memory) {
        ChainId chain = ChainIdUtils.fromUint(block.chainid);

        if (chain == ChainIdUtils.Ethereum())  return _roleMembersEthereum();
        if (chain == ChainIdUtils.Avalanche()) return _roleMembersAvalanche();
        if (chain == ChainIdUtils.Base())      return _roleMembersBase();
        if (chain == ChainIdUtils.Plume())     return _roleMembersPlume();
        if (chain == ChainIdUtils.Robinhood()) return _roleMembersRobinhood();

        revert("RoleRegistry/no-role-members-for-chain");
    }

    function _roleTargetsEthereum() internal pure returns (address[] memory targets) {
        targets = new address[](9);

        targets[0] = Ethereum.ALM_PROXY;
        targets[1] = Ethereum.ALM_RATE_LIMITS;
        targets[2] = Ethereum.ALM_CONTROLLER;
        targets[3] = Ethereum.PAU_PROXY;
        targets[4] = Ethereum.PAU_RATE_LIMITS;
        targets[5] = Ethereum.PAU_ACCESS_CONTROLS;
        targets[6] = Ethereum.PAU_BEACON;
        targets[7] = ETHEREUM_LEGACY_CONTROLLER_1;
        targets[8] = ETHEREUM_LEGACY_CONTROLLER_2;
    }

    function _roleMembersEthereum() internal pure returns (RoleMember[] memory m) {
        m = new RoleMember[](24);

        m[0]  = RoleMember("ALM_PROXY ADMIN GROVE_PROXY",                               Ethereum.ALM_PROXY,           DEFAULT_ADMIN_ROLE, Ethereum.GROVE_PROXY);
        m[1]  = RoleMember("ALM_PROXY CONTROLLER ALM_CONTROLLER",                       Ethereum.ALM_PROXY,           CONTROLLER,         Ethereum.ALM_CONTROLLER);
        m[2]  = RoleMember("ALM_RATE_LIMITS ADMIN GROVE_PROXY",                         Ethereum.ALM_RATE_LIMITS,     DEFAULT_ADMIN_ROLE, Ethereum.GROVE_PROXY);
        m[3]  = RoleMember("ALM_RATE_LIMITS CONTROLLER ALM_CONTROLLER",                 Ethereum.ALM_RATE_LIMITS,     CONTROLLER,         Ethereum.ALM_CONTROLLER);
        m[4]  = RoleMember("ALM_CONTROLLER ADMIN GROVE_PROXY",                          Ethereum.ALM_CONTROLLER,      DEFAULT_ADMIN_ROLE, Ethereum.GROVE_PROXY);
        m[5]  = RoleMember("ALM_CONTROLLER RELAYER ALM_RELAYER",                        Ethereum.ALM_CONTROLLER,      RELAYER,            Ethereum.ALM_RELAYER);
        m[6]  = RoleMember("ALM_CONTROLLER RELAYER GROVE_PRIMARY_RELAYER_OPERATOR",     Ethereum.ALM_CONTROLLER,      RELAYER,            Ethereum.GROVE_PRIMARY_RELAYER_OPERATOR);
        m[7]  = RoleMember("ALM_CONTROLLER RELAYER GROVE_SECONDARY_RELAYER_OPERATOR",   Ethereum.ALM_CONTROLLER,      RELAYER,            Ethereum.GROVE_SECONDARY_RELAYER_OPERATOR);
        m[8]  = RoleMember("ALM_CONTROLLER FREEZER ALM_FREEZER",                        Ethereum.ALM_CONTROLLER,      FREEZER,            Ethereum.ALM_FREEZER);
        m[9]  = RoleMember("PAU_PROXY ADMIN GROVE_PROXY",                               Ethereum.PAU_PROXY,           DEFAULT_ADMIN_ROLE, Ethereum.GROVE_PROXY);
        m[10] = RoleMember("PAU_PROXY CONTROLLER PAU_CONTROLLER",                       Ethereum.PAU_PROXY,           CONTROLLER,         Ethereum.PAU_CONTROLLER);
        m[11] = RoleMember("PAU_RATE_LIMITS ADMIN GROVE_PROXY",                         Ethereum.PAU_RATE_LIMITS,     DEFAULT_ADMIN_ROLE, Ethereum.GROVE_PROXY);
        m[12] = RoleMember("PAU_RATE_LIMITS ADMIN PAS_CONFIGURATOR",                    Ethereum.PAU_RATE_LIMITS,     DEFAULT_ADMIN_ROLE, Ethereum.PAS_CONFIGURATOR);
        m[13] = RoleMember("PAU_RATE_LIMITS CONTROLLER PAU_CONTROLLER",                 Ethereum.PAU_RATE_LIMITS,     CONTROLLER,         Ethereum.PAU_CONTROLLER);
        m[14] = RoleMember("PAU_ACCESS_CONTROLS ADMIN GROVE_PROXY",                     Ethereum.PAU_ACCESS_CONTROLS, DEFAULT_ADMIN_ROLE, Ethereum.GROVE_PROXY);
        m[15] = RoleMember("PAU_ACCESS_CONTROLS ADMIN PAS_CONFIGURATOR",                Ethereum.PAU_ACCESS_CONTROLS, DEFAULT_ADMIN_ROLE, Ethereum.PAS_CONFIGURATOR);
        m[16] = RoleMember("PAU_ACCESS_CONTROLS ALLOCATOR_ROLE PAU_ADMINISTERED_AGENT", Ethereum.PAU_ACCESS_CONTROLS, ALLOCATOR_ROLE,     Ethereum.PAU_ADMINISTERED_AGENT);
        m[17] = RoleMember("PAU_BEACON ADMIN PAUSE_PROXY",                              Ethereum.PAU_BEACON,          DEFAULT_ADMIN_ROLE, Ethereum.PAUSE_PROXY);
        m[18] = RoleMember("LEGACY_CONTROLLER_1 ADMIN GROVE_PROXY",                     ETHEREUM_LEGACY_CONTROLLER_1, DEFAULT_ADMIN_ROLE, Ethereum.GROVE_PROXY);
        m[19] = RoleMember("LEGACY_CONTROLLER_1 RELAYER ALM_RELAYER",                   ETHEREUM_LEGACY_CONTROLLER_1, RELAYER,            Ethereum.ALM_RELAYER);
        m[20] = RoleMember("LEGACY_CONTROLLER_1 FREEZER ALM_FREEZER",                   ETHEREUM_LEGACY_CONTROLLER_1, FREEZER,            Ethereum.ALM_FREEZER);
        m[21] = RoleMember("LEGACY_CONTROLLER_2 ADMIN GROVE_PROXY",                     ETHEREUM_LEGACY_CONTROLLER_2, DEFAULT_ADMIN_ROLE, Ethereum.GROVE_PROXY);
        m[22] = RoleMember("LEGACY_CONTROLLER_2 RELAYER ALM_RELAYER",                   ETHEREUM_LEGACY_CONTROLLER_2, RELAYER,            Ethereum.ALM_RELAYER);
        m[23] = RoleMember("LEGACY_CONTROLLER_2 FREEZER ALM_FREEZER",                   ETHEREUM_LEGACY_CONTROLLER_2, FREEZER,            Ethereum.ALM_FREEZER);
    }

    function _roleTargetsAvalanche() internal pure returns (address[] memory targets) {
        targets = new address[](6);

        targets[0] = Avalanche.ALM_PROXY;
        targets[1] = Avalanche.ALM_RATE_LIMITS;
        targets[2] = Avalanche.ALM_CONTROLLER;
        targets[3] = Avalanche.GROVE_EXECUTOR;
        targets[4] = AVALANCHE_LEGACY_CONTROLLER_1;
        targets[5] = AVALANCHE_LEGACY_CONTROLLER_2;
    }

    function _roleMembersAvalanche() internal pure returns (RoleMember[] memory m) {
        m = new RoleMember[](16);

        m[0]  = RoleMember("ALM_PROXY ADMIN GROVE_EXECUTOR",                          Avalanche.ALM_PROXY,           DEFAULT_ADMIN_ROLE, Avalanche.GROVE_EXECUTOR);
        m[1]  = RoleMember("ALM_PROXY CONTROLLER ALM_CONTROLLER",                     Avalanche.ALM_PROXY,           CONTROLLER,         Avalanche.ALM_CONTROLLER);
        m[2]  = RoleMember("ALM_RATE_LIMITS ADMIN GROVE_EXECUTOR",                    Avalanche.ALM_RATE_LIMITS,     DEFAULT_ADMIN_ROLE, Avalanche.GROVE_EXECUTOR);
        m[3]  = RoleMember("ALM_RATE_LIMITS CONTROLLER ALM_CONTROLLER",               Avalanche.ALM_RATE_LIMITS,     CONTROLLER,         Avalanche.ALM_CONTROLLER);
        m[4]  = RoleMember("ALM_CONTROLLER ADMIN GROVE_EXECUTOR",                     Avalanche.ALM_CONTROLLER,      DEFAULT_ADMIN_ROLE, Avalanche.GROVE_EXECUTOR);
        m[5]  = RoleMember("ALM_CONTROLLER RELAYER ALM_RELAYER",                      Avalanche.ALM_CONTROLLER,      RELAYER,            Avalanche.ALM_RELAYER);
        m[6]  = RoleMember("ALM_CONTROLLER RELAYER GROVE_SECONDARY_RELAYER_OPERATOR", Avalanche.ALM_CONTROLLER,      RELAYER,            Avalanche.GROVE_SECONDARY_RELAYER_OPERATOR);
        m[7]  = RoleMember("ALM_CONTROLLER FREEZER ALM_FREEZER",                      Avalanche.ALM_CONTROLLER,      FREEZER,            Avalanche.ALM_FREEZER);
        m[8]  = RoleMember("GROVE_EXECUTOR ADMIN GROVE_EXECUTOR",                     Avalanche.GROVE_EXECUTOR,      DEFAULT_ADMIN_ROLE, Avalanche.GROVE_EXECUTOR);
        m[9]  = RoleMember("GROVE_EXECUTOR SUBMISSION_ROLE GROVE_CCTP_V2_RECEIVER",   Avalanche.GROVE_EXECUTOR,      SUBMISSION_ROLE,    Avalanche.GROVE_CCTP_V2_RECEIVER);
        m[10] = RoleMember("LEGACY_CONTROLLER_1 ADMIN GROVE_EXECUTOR",                AVALANCHE_LEGACY_CONTROLLER_1, DEFAULT_ADMIN_ROLE, Avalanche.GROVE_EXECUTOR);
        m[11] = RoleMember("LEGACY_CONTROLLER_1 RELAYER ALM_RELAYER",                 AVALANCHE_LEGACY_CONTROLLER_1, RELAYER,            Avalanche.ALM_RELAYER);
        m[12] = RoleMember("LEGACY_CONTROLLER_1 FREEZER ALM_FREEZER",                 AVALANCHE_LEGACY_CONTROLLER_1, FREEZER,            Avalanche.ALM_FREEZER);
        m[13] = RoleMember("LEGACY_CONTROLLER_2 ADMIN GROVE_EXECUTOR",                AVALANCHE_LEGACY_CONTROLLER_2, DEFAULT_ADMIN_ROLE, Avalanche.GROVE_EXECUTOR);
        m[14] = RoleMember("LEGACY_CONTROLLER_2 RELAYER ALM_RELAYER",                 AVALANCHE_LEGACY_CONTROLLER_2, RELAYER,            Avalanche.ALM_RELAYER);
        m[15] = RoleMember("LEGACY_CONTROLLER_2 FREEZER ALM_FREEZER",                 AVALANCHE_LEGACY_CONTROLLER_2, FREEZER,            Avalanche.ALM_FREEZER);
    }

    function _roleTargetsBase() internal pure returns (address[] memory targets) {
        targets = new address[](4);

        targets[0] = Base.ALM_PROXY;
        targets[1] = Base.ALM_RATE_LIMITS;
        targets[2] = Base.ALM_CONTROLLER;
        targets[3] = Base.GROVE_EXECUTOR;
    }

    function _roleMembersBase() internal pure returns (RoleMember[] memory m) {
        m = new RoleMember[](10);

        m[0] = RoleMember("ALM_PROXY ADMIN GROVE_EXECUTOR",                Base.ALM_PROXY,       DEFAULT_ADMIN_ROLE, Base.GROVE_EXECUTOR);
        m[1] = RoleMember("ALM_PROXY CONTROLLER ALM_CONTROLLER",           Base.ALM_PROXY,       CONTROLLER,         Base.ALM_CONTROLLER);
        m[2] = RoleMember("ALM_RATE_LIMITS ADMIN GROVE_EXECUTOR",          Base.ALM_RATE_LIMITS, DEFAULT_ADMIN_ROLE, Base.GROVE_EXECUTOR);
        m[3] = RoleMember("ALM_RATE_LIMITS CONTROLLER ALM_CONTROLLER",     Base.ALM_RATE_LIMITS, CONTROLLER,         Base.ALM_CONTROLLER);
        m[4] = RoleMember("ALM_CONTROLLER ADMIN GROVE_EXECUTOR",           Base.ALM_CONTROLLER,  DEFAULT_ADMIN_ROLE, Base.GROVE_EXECUTOR);
        m[5] = RoleMember("ALM_CONTROLLER RELAYER ALM_RELAYER",            Base.ALM_CONTROLLER,  RELAYER,            Base.ALM_RELAYER);
        m[6] = RoleMember("ALM_CONTROLLER RELAYER ALM_RELAYER_2",          Base.ALM_CONTROLLER,  RELAYER,            Base.ALM_RELAYER_2);
        m[7] = RoleMember("ALM_CONTROLLER FREEZER ALM_FREEZER",            Base.ALM_CONTROLLER,  FREEZER,            Base.ALM_FREEZER);
        m[8] = RoleMember("GROVE_EXECUTOR ADMIN GROVE_EXECUTOR",           Base.GROVE_EXECUTOR,  DEFAULT_ADMIN_ROLE, Base.GROVE_EXECUTOR);
        m[9] = RoleMember("GROVE_EXECUTOR SUBMISSION_ROLE GROVE_RECEIVER", Base.GROVE_EXECUTOR,  SUBMISSION_ROLE,    Base.GROVE_RECEIVER);
    }

    function _roleTargetsPlume() internal pure returns (address[] memory targets) {
        targets = new address[](4);

        targets[0] = Plume.ALM_PROXY;
        targets[1] = Plume.ALM_RATE_LIMITS;
        targets[2] = Plume.ALM_CONTROLLER;
        targets[3] = Plume.GROVE_EXECUTOR;
    }

    function _roleMembersPlume() internal pure returns (RoleMember[] memory m) {
        m = new RoleMember[](9);

        m[0] = RoleMember("ALM_PROXY ADMIN GROVE_EXECUTOR",                Plume.ALM_PROXY,       DEFAULT_ADMIN_ROLE, Plume.GROVE_EXECUTOR);
        m[1] = RoleMember("ALM_PROXY CONTROLLER ALM_CONTROLLER",           Plume.ALM_PROXY,       CONTROLLER,         Plume.ALM_CONTROLLER);
        m[2] = RoleMember("ALM_RATE_LIMITS ADMIN GROVE_EXECUTOR",          Plume.ALM_RATE_LIMITS, DEFAULT_ADMIN_ROLE, Plume.GROVE_EXECUTOR);
        m[3] = RoleMember("ALM_RATE_LIMITS CONTROLLER ALM_CONTROLLER",     Plume.ALM_RATE_LIMITS, CONTROLLER,         Plume.ALM_CONTROLLER);
        m[4] = RoleMember("ALM_CONTROLLER ADMIN GROVE_EXECUTOR",           Plume.ALM_CONTROLLER,  DEFAULT_ADMIN_ROLE, Plume.GROVE_EXECUTOR);
        m[5] = RoleMember("ALM_CONTROLLER RELAYER ALM_RELAYER",            Plume.ALM_CONTROLLER,  RELAYER,            Plume.ALM_RELAYER);
        m[6] = RoleMember("ALM_CONTROLLER FREEZER ALM_FREEZER",            Plume.ALM_CONTROLLER,  FREEZER,            Plume.ALM_FREEZER);
        m[7] = RoleMember("GROVE_EXECUTOR ADMIN GROVE_EXECUTOR",           Plume.GROVE_EXECUTOR,  DEFAULT_ADMIN_ROLE, Plume.GROVE_EXECUTOR);
        m[8] = RoleMember("GROVE_EXECUTOR SUBMISSION_ROLE GROVE_RECEIVER", Plume.GROVE_EXECUTOR,  SUBMISSION_ROLE,    Plume.GROVE_RECEIVER);
    }

    function _roleTargetsRobinhood() internal pure returns (address[] memory targets) {
        targets = new address[](4);

        targets[0] = Robinhood.ALM_PROXY;
        targets[1] = Robinhood.ALM_RATE_LIMITS;
        targets[2] = Robinhood.ALM_CONTROLLER;
        targets[3] = Robinhood.GROVE_EXECUTOR;
    }

    function _roleMembersRobinhood() internal pure returns (RoleMember[] memory m) {
        m = new RoleMember[](11);

        m[0]  = RoleMember("ALM_PROXY ADMIN GROVE_EXECUTOR",                          Robinhood.ALM_PROXY,       DEFAULT_ADMIN_ROLE, Robinhood.GROVE_EXECUTOR);
        m[1]  = RoleMember("ALM_PROXY CONTROLLER ALM_CONTROLLER",                     Robinhood.ALM_PROXY,       CONTROLLER,         Robinhood.ALM_CONTROLLER);
        m[2]  = RoleMember("ALM_RATE_LIMITS ADMIN GROVE_EXECUTOR",                    Robinhood.ALM_RATE_LIMITS, DEFAULT_ADMIN_ROLE, Robinhood.GROVE_EXECUTOR);
        m[3]  = RoleMember("ALM_RATE_LIMITS CONTROLLER ALM_CONTROLLER",               Robinhood.ALM_RATE_LIMITS, CONTROLLER,         Robinhood.ALM_CONTROLLER);
        m[4]  = RoleMember("ALM_CONTROLLER ADMIN GROVE_EXECUTOR",                     Robinhood.ALM_CONTROLLER,  DEFAULT_ADMIN_ROLE, Robinhood.GROVE_EXECUTOR);
        m[5]  = RoleMember("ALM_CONTROLLER RELAYER ALM_RELAYER",                      Robinhood.ALM_CONTROLLER,  RELAYER,            Robinhood.ALM_RELAYER);
        m[6]  = RoleMember("ALM_CONTROLLER RELAYER GROVE_SECONDARY_RELAYER_OPERATOR", Robinhood.ALM_CONTROLLER,  RELAYER,            Robinhood.GROVE_SECONDARY_RELAYER_OPERATOR);
        m[7]  = RoleMember("ALM_CONTROLLER FREEZER ALM_FREEZER",                      Robinhood.ALM_CONTROLLER,  FREEZER,            Robinhood.ALM_FREEZER);
        m[8]  = RoleMember("GROVE_EXECUTOR ADMIN GROVE_EXECUTOR",                     Robinhood.GROVE_EXECUTOR,  DEFAULT_ADMIN_ROLE, Robinhood.GROVE_EXECUTOR);
        m[9]  = RoleMember("GROVE_EXECUTOR SUBMISSION_ROLE GROVE_RECEIVER",           Robinhood.GROVE_EXECUTOR,  SUBMISSION_ROLE,    Robinhood.GROVE_RECEIVER);
        m[10] = RoleMember("GROVE_EXECUTOR GUARDIAN_ROLE ALM_FREEZER",                Robinhood.GROVE_EXECUTOR,  GUARDIAN_ROLE,      Robinhood.ALM_FREEZER);
    }

}
