// SPDX-License-Identifier: UNLICENSED
// Copyright (c) 2024-present The Wayfinder Trust — FlowFabric
// All Rights Reserved. Proprietary and Confidential.

pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/TrustToken.sol";
import "../src/NodeRegistry.sol";
import "../src/SkillRegistry.sol";
import "../src/PriceOracle.sol";
import "../src/Marketplace.sol";
import "../src/CommunityPool.sol";
import "../src/OrgRegistry.sol";
import "../src/FlowGraduation.sol";

contract FlowGraduationTest is Test {
    TrustToken token;
    SkillRegistry skillReg;
    Marketplace marketplace;
    OrgRegistry orgReg;
    FlowGraduation graduation;

    address admin = address(0xA11);
    address creator = address(0xB22);
    address buyer = address(0xC33);
    address treasury = address(0xD44);
    address org = address(0x0101);
    address memberA = address(0x0A);
    address memberB = address(0x0B);
    address outsider = address(0x0C);

    uint256 constant PRICE = 1000e18;
    bytes32 parentId;

    function setUp() public {
        vm.startPrank(admin);
        token = new TrustToken(admin, admin, treasury);
        NodeRegistry nodeReg = new NodeRegistry(address(token));
        skillReg = new SkillRegistry();
        CommunityPool communityPool = new CommunityPool(address(token));
        PriceOracle priceOracle = new PriceOracle(admin, 1e16);
        marketplace = new Marketplace(
            address(token),
            address(skillReg),
            address(nodeReg),
            treasury,
            address(communityPool),
            address(priceOracle)
        );
        orgReg = new OrgRegistry();
        graduation = new FlowGraduation(address(orgReg), address(skillReg), address(marketplace));
        communityPool.grantRole(communityPool.DEPOSITOR_ROLE(), address(marketplace));
        communityPool.grantRole(communityPool.EARNER_ROLE(), address(marketplace));
        marketplace.grantRole(marketplace.SPLITTER_ROLE(), address(graduation));
        token.mint(buyer, 10_000e18);
        vm.stopPrank();

        vm.startPrank(org);
        orgReg.registerOrg(7000, 3000);
        orgReg.addMember(memberA);
        orgReg.addMember(memberB);
        vm.stopPrank();

        string[] memory t = new string[](1);
        t[0] = "x";
        vm.prank(creator);
        parentId = skillReg.registerSkill(
            "QmParent", "Parent", "test", t, t, t, PRICE, SkillRegistry.LicenseType.COMMERCIAL
        );
    }

    function _register(string memory cid) internal returns (bytes32 id) {
        string[] memory t = new string[](1);
        t[0] = "x";
        vm.prank(creator);
        id = skillReg.registerSkill(cid, cid, "test", t, t, t, PRICE, SkillRegistry.LicenseType.COMMERCIAL);
    }

    function _tag(bytes32 id) internal {
        vm.prank(creator);
        skillReg.tagOwnership(id, org, parentId);
    }

    function test_MemberSplitPaysExactShares() public {
        bytes32 id = _register("QmMember");
        _tag(id);

        address[] memory who = new address[](2);
        who[0] = memberA;
        who[1] = memberB;
        uint256[] memory w = new uint256[](2);
        w[0] = 3;
        w[1] = 1;
        graduation.graduate(id, who, w);

        Marketplace.Payee[] memory splits = marketplace.splitsOf(id);
        assertEq(splits.length, 3);
        assertEq(splits[0].payee, memberA);
        assertEq(splits[0].bps, 5250);
        assertEq(splits[1].payee, memberB);
        assertEq(splits[1].bps, 1750);
        assertEq(splits[2].payee, org);
        assertEq(splits[2].bps, 3000);

        vm.startPrank(buyer);
        token.approve(address(marketplace), PRICE);
        marketplace.purchaseSkill(id);
        vm.stopPrank();

        uint256 creatorLeg = PRICE * marketplace.CREATOR_FEE_BPS() / 10000;
        assertEq(creatorLeg, 700e18);
        assertEq(marketplace.splitRoyalties(id, memberA), 3675e17);
        assertEq(marketplace.splitRoyalties(id, memberB), 1225e17);
        assertEq(marketplace.splitRoyalties(id, org), 210e18);
        assertEq(marketplace.creatorRoyalties(id), 0);

        uint256 aAmt = marketplace.splitRoyalties(id, memberA);
        uint256 bAmt = marketplace.splitRoyalties(id, memberB);
        uint256 oAmt = marketplace.splitRoyalties(id, org);
        vm.prank(memberA);
        marketplace.claimSplitRoyalties(id);
        vm.prank(memberB);
        marketplace.claimSplitRoyalties(id);
        vm.prank(org);
        marketplace.claimSplitRoyalties(id);
        assertEq(token.balanceOf(memberA), aAmt);
        assertEq(token.balanceOf(memberB), bAmt);
        assertEq(token.balanceOf(org), oAmt);
    }

    function test_NonMemberGetsNoCompanyLeg() public {
        bytes32 id = _register("QmOutsider");
        _tag(id);

        address[] memory who = new address[](1);
        who[0] = outsider;
        uint256[] memory w = new uint256[](1);
        w[0] = 1;
        graduation.graduate(id, who, w);

        Marketplace.Payee[] memory splits = marketplace.splitsOf(id);
        assertEq(splits.length, 1);
        assertEq(splits[0].payee, outsider);
        assertEq(splits[0].bps, 10000);
    }

    function test_PublicFlowHasNoCompanyLeg() public {
        bytes32 id = _register("QmPublic");
        address[] memory who = new address[](1);
        who[0] = memberA;
        uint256[] memory w = new uint256[](1);
        w[0] = 1;
        graduation.graduate(id, who, w);

        Marketplace.Payee[] memory splits = marketplace.splitsOf(id);
        assertEq(splits.length, 1);
        assertEq(splits[0].payee, memberA);
        assertEq(splits[0].bps, 10000);
        assertEq(skillReg.owningOrgOf(id), address(0));
    }

    function test_WeightLengthMismatchReverts() public {
        bytes32 id = _register("QmBad");
        _tag(id);
        address[] memory who = new address[](2);
        who[0] = memberA;
        who[1] = memberB;
        uint256[] memory w = new uint256[](1);
        w[0] = 1;
        vm.expectRevert(bytes("FlowGraduation: bad weights"));
        graduation.graduate(id, who, w);
    }
}
