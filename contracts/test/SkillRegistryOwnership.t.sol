// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/SkillRegistry.sol";

/// Contribution-ownership tagging on SkillRegistry (Plan B, P0).
contract SkillRegistryOwnershipTest is Test {
    SkillRegistry reg;
    address creator  = address(0xB);
    address org      = address(0x0A11CE);
    address stranger = address(0xC);
    bytes32 skillId;
    bytes32 parentId = keccak256("parent-flow");

    function setUp() public {
        reg = new SkillRegistry();
        string[] memory t = new string[](1); t[0] = "x";
        vm.prank(creator);
        skillId = reg.registerSkill("QmA", "A", "test", t, t, t, 0, SkillRegistry.LicenseType.OPEN);
    }

    function test_DefaultsArePublic() public view {
        assertEq(reg.owningOrgOf(skillId), address(0));
        assertEq(reg.parentSkillOf(skillId), bytes32(0));
        (, , bool set) = reg.flowPolicyOf(skillId);
        assertFalse(set);
    }

    function test_TagOwnershipCreatorOnly() public {
        vm.prank(stranger);
        vm.expectRevert("SkillRegistry: not creator");
        reg.tagOwnership(skillId, org, parentId);
    }

    function test_TagOwnershipSets() public {
        vm.prank(creator);
        reg.tagOwnership(skillId, org, parentId);
        assertEq(reg.owningOrgOf(skillId), org);
        assertEq(reg.parentSkillOf(skillId), parentId);
    }

    function test_TagOwnershipOnceOnly() public {
        vm.startPrank(creator);
        reg.tagOwnership(skillId, org, parentId);
        vm.expectRevert("SkillRegistry: ownership already tagged");
        reg.tagOwnership(skillId, org, parentId);
        vm.stopPrank();
    }

    function test_TagUnknownSkillReverts() public {
        vm.prank(creator);
        vm.expectRevert("SkillRegistry: unknown skill");
        reg.tagOwnership(keccak256("nope"), org, parentId);
    }

    function test_SetFlowPolicy() public {
        vm.prank(creator);
        reg.setFlowPolicy(skillId, 7000, 3000);
        (uint256 c, uint256 k, bool set) = reg.flowPolicyOf(skillId);
        assertEq(c, 7000);
        assertEq(k, 3000);
        assertTrue(set);
    }

    function test_SetFlowPolicyBadSumReverts() public {
        vm.prank(creator);
        vm.expectRevert("SkillRegistry: bps must total 10000");
        reg.setFlowPolicy(skillId, 7000, 2000);
    }

    function test_SetFlowPolicyCreatorOnly() public {
        vm.prank(stranger);
        vm.expectRevert("SkillRegistry: not creator");
        reg.setFlowPolicy(skillId, 7000, 3000);
    }
}
