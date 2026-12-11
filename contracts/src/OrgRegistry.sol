// SPDX-License-Identifier: UNLICENSED
// Copyright (c) 2024-present The Wayfinder Trust — FlowFabric
// All Rights Reserved. Proprietary and Confidential.

pragma solidity ^0.8.24;

/**
 * @title OrgRegistry
 * @notice On-chain company registry for FlowFabric contribution ownership.
 * @dev An org is the address that self-registers. The default policy is a
 *      published split of 10000 bps. Membership is the "with the company"
 *      relationship used by the same rule as flow_ownership.py and
 *      flow-ownership.ts: a member contribution carries the company leg,
 *      a non-member contribution does not.
 */
contract OrgRegistry {
    uint256 public constant BPS_DENOMINATOR = 10000;

    struct Policy {
        uint256 contributorBps;
        uint256 companyBps;
        bool set;
    }

    mapping(address => Policy) private _policy;
    mapping(address => mapping(address => bool)) private _isMember;
    mapping(address => address[]) private _members;
    mapping(address => bool) public isRegistered;
    address[] private _orgs;

    event OrgRegistered(address indexed org, uint256 contributorBps, uint256 companyBps);
    event PolicyUpdated(address indexed org, uint256 contributorBps, uint256 companyBps);
    event MemberAdded(address indexed org, address indexed member);
    event MemberRemoved(address indexed org, address indexed member);

    function registerOrg(uint256 contributorBps, uint256 companyBps) external {
        require(!isRegistered[msg.sender], "OrgRegistry: already registered");
        _requireSum(contributorBps, companyBps);
        isRegistered[msg.sender] = true;
        _policy[msg.sender] = Policy(contributorBps, companyBps, true);
        _orgs.push(msg.sender);
        emit OrgRegistered(msg.sender, contributorBps, companyBps);
    }

    function setPolicy(uint256 contributorBps, uint256 companyBps) external {
        require(isRegistered[msg.sender], "OrgRegistry: not registered");
        _requireSum(contributorBps, companyBps);
        _policy[msg.sender] = Policy(contributorBps, companyBps, true);
        emit PolicyUpdated(msg.sender, contributorBps, companyBps);
    }

    function addMember(address member) external {
        require(isRegistered[msg.sender], "OrgRegistry: not registered");
        require(!_isMember[msg.sender][member], "OrgRegistry: already a member");
        _isMember[msg.sender][member] = true;
        _members[msg.sender].push(member);
        emit MemberAdded(msg.sender, member);
    }

    function removeMember(address member) external {
        require(isRegistered[msg.sender], "OrgRegistry: not registered");
        require(_isMember[msg.sender][member], "OrgRegistry: not a member");
        _isMember[msg.sender][member] = false;
        address[] storage list = _members[msg.sender];
        uint256 last = list.length - 1;
        for (uint256 i = 0; i < list.length; i++) {
            if (list[i] == member) {
                list[i] = list[last];
                list.pop();
                break;
            }
        }
        emit MemberRemoved(msg.sender, member);
    }

    function policyOf(address org) external view returns (uint256 contributorBps, uint256 companyBps, bool set) {
        Policy storage p = _policy[org];
        return (p.contributorBps, p.companyBps, p.set);
    }

    function isMember(address org, address member) external view returns (bool) {
        return _isMember[org][member];
    }

    function membersOf(address org) external view returns (address[] memory) {
        return _members[org];
    }

    function orgCount() external view returns (uint256) {
        return _orgs.length;
    }

    /**
     * @notice The ownership split for one contributor against one org.
     * @dev Same rule as the off-chain twins. A registered org with a set
     *      policy gives a member the company leg. A non-member, or an org
     *      with no policy, gets the whole contributor leg and no company leg.
     */
    function splitOf(address org, address contributor)
        external
        view
        returns (uint256 contributorBps, uint256 companyBps)
    {
        Policy storage p = _policy[org];
        if (!isRegistered[org] || !p.set || !_isMember[org][contributor]) {
            return (BPS_DENOMINATOR, 0);
        }
        return (p.contributorBps, p.companyBps);
    }

    function _requireSum(uint256 contributorBps, uint256 companyBps) private pure {
        require(contributorBps + companyBps == BPS_DENOMINATOR, "OrgRegistry: bps must sum to 10000");
    }
}
