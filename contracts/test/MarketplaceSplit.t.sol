// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/TrustToken.sol";
import "../src/NodeRegistry.sol";
import "../src/SkillRegistry.sol";
import "../src/PriceOracle.sol";
import "../src/Marketplace.sol";
import "../src/CommunityPool.sol";

/// Marketplace royalty-split router (Plan B, P0): a corporate flow's creator leg is
/// distributed across the contributor(s) + owning company; a flow with no split falls
/// back to the single-creator path unchanged.
contract MarketplaceSplitTest is Test {
    TrustToken    token;
    NodeRegistry  nodeReg;
    SkillRegistry skillReg;
    CommunityPool communityPool;
    Marketplace   marketplace;

    address admin       = address(0xA);
    address creator     = address(0xB);
    address buyer       = address(0xC);
    address treasury    = address(0xD);
    address contributor = address(0x111);
    address company     = address(0x222);

    bytes32 corpSkillId; // split flow, price 1000 TRUST
    bytes32 soloSkillId; // no split, price 1000 TRUST

    uint256 constant PRICE = 1000 * 1e18;

    function setUp() public {
        vm.startPrank(admin);
        token         = new TrustToken(admin, admin, treasury);
        nodeReg       = new NodeRegistry(address(token));
        skillReg      = new SkillRegistry();
        communityPool = new CommunityPool(address(token));
        PriceOracle priceOracle = new PriceOracle(admin, 1e16);
        marketplace   = new Marketplace(
            address(token), address(skillReg), address(nodeReg), treasury, address(communityPool), address(priceOracle)
        );
        communityPool.grantRole(communityPool.DEPOSITOR_ROLE(), address(marketplace));
        communityPool.grantRole(communityPool.EARNER_ROLE(),    address(marketplace));
        marketplace.grantRole(marketplace.SPLITTER_ROLE(), admin);
        token.mint(buyer, 10_000 * 1e18);
        vm.stopPrank();

        string[] memory t = new string[](1); t[0] = "x";
        vm.startPrank(creator);
        corpSkillId = skillReg.registerSkill("QmCorp", "Corp", "test", t, t, t, PRICE, SkillRegistry.LicenseType.COMMERCIAL);
        soloSkillId = skillReg.registerSkill("QmSolo", "Solo", "test", t, t, t, PRICE, SkillRegistry.LicenseType.COMMERCIAL);
        vm.stopPrank();
    }

    function _splits70_30() internal pure returns (address[] memory p, uint256[] memory b) {
        p = new address[](2); p[0] = address(0x111); p[1] = address(0x222);
        b = new uint256[](2); b[0] = 7000;           b[1] = 3000;
    }

    function _buy(bytes32 id) internal {
        vm.startPrank(buyer);
        token.approve(address(marketplace), PRICE);
        marketplace.purchaseSkill(id);
        vm.stopPrank();
    }

    function test_SetSplitsBadSumReverts() public {
        address[] memory p = new address[](2); p[0] = contributor; p[1] = company;
        uint256[] memory b = new uint256[](2); b[0] = 7000;        b[1] = 2000; // 9000
        vm.prank(admin);
        vm.expectRevert("Marketplace: splits must total 10000");
        marketplace.setSplits(corpSkillId, p, b);
    }

    function test_SetSplitsRoleGuarded() public {
        address[] memory p = new address[](1); p[0] = contributor;
        uint256[] memory b = new uint256[](1); b[0] = 10000;
        vm.prank(buyer);
        vm.expectRevert(); // AccessControlUnauthorizedAccount
        marketplace.setSplits(corpSkillId, p, b);
    }

    function test_SplitDistributesCreatorLeg() public {
        (address[] memory p, uint256[] memory b) = _splits70_30();
        vm.prank(admin);
        marketplace.setSplits(corpSkillId, p, b);
        _buy(corpSkillId);

        uint256 creatorLeg = PRICE * 7000 / 10000;        // 700 TRUST
        uint256 cShare     = creatorLeg * 7000 / 10000;    // 490
        assertEq(marketplace.splitRoyalties(corpSkillId, contributor), cShare);
        assertEq(marketplace.splitRoyalties(corpSkillId, company),     creatorLeg - cShare); // 210
        // single-creator bucket is untouched for a split flow
        assertEq(marketplace.creatorRoyalties(corpSkillId), 0);
    }

    function test_ClaimSplitRoyalties() public {
        (address[] memory p, uint256[] memory b) = _splits70_30();
        vm.prank(admin);
        marketplace.setSplits(corpSkillId, p, b);
        _buy(corpSkillId);

        uint256 amt = marketplace.splitRoyalties(corpSkillId, contributor);
        assertGt(amt, 0);
        vm.prank(contributor);
        marketplace.claimSplitRoyalties(corpSkillId);
        assertEq(token.balanceOf(contributor), amt);
        assertEq(marketplace.splitRoyalties(corpSkillId, contributor), 0);
    }

    function test_NoSplitFallsBackToSingleCreator() public {
        _buy(soloSkillId);
        uint256 creatorLeg = PRICE * 7000 / 10000; // 700
        assertEq(marketplace.creatorRoyalties(soloSkillId), creatorLeg);

        vm.prank(creator);
        marketplace.claimRoyalties(soloSkillId);
        assertEq(token.balanceOf(creator), creatorLeg);
    }
}
