// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.34;

import { Avalanche } from "lib/grove-address-registry/src/Avalanche.sol";

import { GrovePayloadAvalanche } from "src/libraries/payloads/GrovePayloadAvalanche.sol";

interface IALMProxyLike {
    function CONTROLLER() external view returns (bytes32);
    function doCallWithValue(address target, bytes calldata data, uint256 value) external payable returns (bytes memory result);
    function grantRole(bytes32 role, address account) external;
    function revokeRole(bytes32 role, address account) external;
}

/**
 * @title  January 14, 2027 Grove Avalanche Proposal
 * @author Grove Labs
 */
contract GroveAvalanche_20270114 is GrovePayloadAvalanche {

    address internal constant GROVE_FOUNDATION = 0xE3EC4CC359E68c9dCE15Bf667b1aD37Df54a5a42;

    function execute() external {
        // [Avalanche] Item 2: transfer the AVAX held by the ALM Proxy to the Grove Foundation Multisig.
        //   Forum : https://forum.skyeco.com/t/january-14-2027-proposed-changes-to-grove-for-upcoming-spell/28621
        _transferAlmProxyAvaxToGroveFoundation();
    }

    function _transferAlmProxyAvaxToGroveFoundation() internal {
        IALMProxyLike almProxy = IALMProxyLike(Avalanche.ALM_PROXY);

        almProxy.grantRole(almProxy.CONTROLLER(), Avalanche.GROVE_EXECUTOR);

        almProxy.doCallWithValue({
            target : GROVE_FOUNDATION,
            data   : "",
            value  : Avalanche.ALM_PROXY.balance
        });

        almProxy.revokeRole(almProxy.CONTROLLER(), Avalanche.GROVE_EXECUTOR);
    }

}
