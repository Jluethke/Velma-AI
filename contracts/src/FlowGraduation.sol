// SPDX-License-Identifier: UNLICENSED
// Copyright (c) 2024-present The Wayfinder Trust — FlowFabric
// All Rights Reserved. Proprietary and Confidential.

pragma solidity ^0.8.24;

import "./OrgRegistry.sol";
import "./SkillRegistry.sol";
import "./Marketplace.sol";

/**
 * @title FlowGraduation
 * @notice Writes a flow's royalty split from the same rule as the off-chain twins.
 * @dev Policy is the flow override if set, otherwise the owning org's default.
 *      A member contribution carries the company leg. A non-member, a public
 *      flow, or a missing policy carries none. The contributor leg is split
 *      by weight. The last contributor absorbs rounding dust.
 */
contract FlowGraduation {
    uint256 public constant BPS = 10000;

    OrgRegistry public immutable orgRegistry;
    SkillRegistry public immutable skillRegistry;
    Marketplace public immutable marketplace;

    event FlowGraduated(
        bytes32 indexed skillId,
        address indexed owningOrg,
        uint256 companyBps,
        uint256 contributorCount
    );

    constructor(address _orgRegistry, address _skillRegistry, address _marketplace) {
        require(_orgRegistry != address(0), "FlowGraduation: zero org");
        require(_skillRegistry != address(0), "FlowGraduation: zero skill");
        require(_marketplace != address(0), "FlowGraduation: zero market");
        orgRegistry = OrgRegistry(_orgRegistry);
        skillRegistry = SkillRegistry(_skillRegistry);
        marketplace = Marketplace(_marketplace);
    }

    /**
     * @notice Graduate one flow: read policy and membership, write Marketplace splits.
     * @param skillId       The flow.
     * @param contributors  Provenance contributors, same order as weights.
     * @param weights       Positive provenance weights.
     */
    function graduate(
        bytes32 skillId,
        address[] calldata contributors,
        uint256[] calldata weights
    ) external {
        uint256 n = contributors.length;
        require(n == weights.length && n > 0, "FlowGraduation: bad weights");

        uint256 totalWeight;
        for (uint256 i = 0; i < n; i++) {
            require(weights[i] > 0, "FlowGraduation: zero weight");
            require(contributors[i] != address(0), "FlowGraduation: zero contributor");
            totalWeight += weights[i];
        }

        address owningOrg = skillRegistry.owningOrgOf(skillId);
        (uint256 policyCompany, bool policySet) = _resolvePolicy(skillId, owningOrg);

        uint256 companyBps;
        if (owningOrg != address(0) && policySet && _anyMember(owningOrg, contributors)) {
            companyBps = policyCompany;
        }
        uint256 contributorLeg = BPS - companyBps;

        address[] memory payees = new address[](n + 1);
        uint256[] memory bps = new uint256[](n + 1);
        uint256 count;
        uint256 assigned;
        for (uint256 i = 0; i < n; i++) {
            uint256 share = (i + 1 == n)
                ? contributorLeg - assigned
                : (contributorLeg * weights[i]) / totalWeight;
            if (i + 1 != n) assigned += share;
            if (share == 0) continue;
            payees[count] = contributors[i];
            bps[count] = share;
            count++;
        }
        if (companyBps > 0) {
            payees[count] = owningOrg;
            bps[count] = companyBps;
            count++;
        }

        address[] memory outPayees = new address[](count);
        uint256[] memory outBps = new uint256[](count);
        for (uint256 i = 0; i < count; i++) {
            outPayees[i] = payees[i];
            outBps[i] = bps[i];
        }
        marketplace.setSplits(skillId, outPayees, outBps);
        emit FlowGraduated(skillId, owningOrg, companyBps, n);
    }

    function _resolvePolicy(bytes32 skillId, address owningOrg)
        internal
        view
        returns (uint256 companyBps, bool set)
    {
        (uint256 flowContributor, uint256 flowCompany, bool flowSet) = skillRegistry.flowPolicyOf(skillId);
        if (flowSet) {
            require(flowContributor + flowCompany == BPS, "FlowGraduation: bad flow policy");
            return (flowCompany, true);
        }
        if (owningOrg == address(0)) return (0, false);
        (uint256 orgContributor, uint256 orgCompany, bool orgSet) = orgRegistry.policyOf(owningOrg);
        if (!orgSet) return (0, false);
        require(orgContributor + orgCompany == BPS, "FlowGraduation: bad org policy");
        return (orgCompany, true);
    }

    function _anyMember(address owningOrg, address[] calldata contributors) internal view returns (bool) {
        for (uint256 i = 0; i < contributors.length; i++) {
            if (orgRegistry.isMember(owningOrg, contributors[i])) return true;
        }
        return false;
    }
}
