// SPDX-License-Identifier: UNLICENSED
// Copyright (c) 2024-present The Wayfinder Trust — FlowFabric
// All Rights Reserved. Proprietary and Confidential.

pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/OrgRegistry.sol";

contract OrgRegistryTest is Test {
    OrgRegistry public registry;

    address org = address(0xA11);
    address other = address(0xB22);
    address memberA = address(0xC33);
    address memberB = address(0xD44);
    address outsider = address(0xE55);

    function setUp() public {
        registry = new OrgRegistry();
    }

    function test_RegisterOrgSetsPolicyAndRegistered() public {
        vm.prank(org);
        registry.registerOrg(7000, 3000);

        (uint256 contributorBps, uint256 companyBps, bool set) = registry.policyOf(org);
        assertEq(contributorBps, 7000);
        assertEq(companyBps, 3000);
        assertTrue(set);
        assertTrue(registry.isRegistered(org));
        assertEq(registry.orgCount(), 1);
    }

    function test_SumNot10000RevertsOnRegisterAndSetPolicy() public {
        vm.prank(org);
        vm.expectRevert(bytes("OrgRegistry: bps must sum to 10000"));
        registry.registerOrg(7000, 2000);

        vm.prank(org);
        registry.registerOrg(7000, 3000);

        vm.prank(org);
        vm.expectRevert(bytes("OrgRegistry: bps must sum to 10000"));
        registry.setPolicy(1000, 1000);
    }

    function test_SecondRegisterReverts() public {
        vm.startPrank(org);
        registry.registerOrg(5000, 5000);
        vm.expectRevert(bytes("OrgRegistry: already registered"));
        registry.registerOrg(6000, 4000);
        vm.stopPrank();
    }

    function test_SetPolicyByUnregisteredReverts() public {
        vm.prank(other);
        vm.expectRevert(bytes("OrgRegistry: not registered"));
        registry.setPolicy(5000, 5000);
    }

    function test_AddMemberThenIsMember() public {
        vm.startPrank(org);
        registry.registerOrg(5000, 5000);
        registry.addMember(memberA);
        vm.stopPrank();
        assertTrue(registry.isMember(org, memberA));
    }

    function test_RemoveMemberClearsFlagAndList() public {
        vm.startPrank(org);
        registry.registerOrg(5000, 5000);
        registry.addMember(memberA);
        registry.addMember(memberB);
        registry.removeMember(memberA);
        vm.stopPrank();

        assertFalse(registry.isMember(org, memberA));
        assertTrue(registry.isMember(org, memberB));
        address[] memory members = registry.membersOf(org);
        assertEq(members.length, 1);
        assertEq(members[0], memberB);
    }

    function test_MembersOfReturnsEveryMember() public {
        vm.startPrank(org);
        registry.registerOrg(5000, 5000);
        registry.addMember(memberA);
        registry.addMember(memberB);
        registry.addMember(outsider);
        vm.stopPrank();

        address[] memory members = registry.membersOf(org);
        assertEq(members.length, 3);
        assertEq(members[0], memberA);
        assertEq(members[1], memberB);
        assertEq(members[2], outsider);
    }

    function test_OrgCountIncrementsPerOrg() public {
        vm.prank(org);
        registry.registerOrg(8000, 2000);
        vm.prank(other);
        registry.registerOrg(5000, 5000);
        assertEq(registry.orgCount(), 2);
    }

    function test_MemberCarriesCompanyLegNonMemberDoesNot() public {
        vm.startPrank(org);
        registry.registerOrg(7000, 3000);
        registry.addMember(memberA);
        vm.stopPrank();

        (uint256 memberContributor, uint256 memberCompany) = registry.splitOf(org, memberA);
        assertEq(memberContributor, 7000);
        assertEq(memberCompany, 3000);

        (uint256 outsiderContributor, uint256 outsiderCompany) = registry.splitOf(org, outsider);
        assertEq(outsiderContributor, 10000);
        assertEq(outsiderCompany, 0);
    }
}
