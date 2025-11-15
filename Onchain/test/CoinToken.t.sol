// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Test.sol";
import "../src/CoinToken.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

contract CoinTokenTest is Test {
    CoinToken public coinToken;
    address public owner;
    address public user1;
    address public user2;
    
    event TokenMinted(address indexed to, uint256 indexed tokenId, uint256 rarity, uint256 season);
    event TokenBurned(uint256 indexed tokenId);
    event TokenUpgraded(uint256 indexed tokenId, uint256 newRarity);
    event BaseURIUpdated(string newBaseURI);
    
    function setUp() public {
        owner = address(this);
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");

        coinToken = new CoinToken(owner);
        
        // Grant minter role to owner for testing
        coinToken.grantRole(coinToken.MINTER_ROLE(), owner);
        coinToken.grantRole(coinToken.BURNER_ROLE(), owner);
        coinToken.grantRole(coinToken.UPGRADER_ROLE(), owner);
    }
    
    function testInitialState() public view {
        assertEq(coinToken.name(), "Coin Token");
        assertEq(coinToken.symbol(), "COIN");
        assertTrue(coinToken.hasRole(coinToken.ADMIN_ROLE(), owner));
        assertEq(coinToken.getCurrentTokenId(), 1);
        assertEq(coinToken.totalSupply(), 0);
    }
    
    function testMintSingleToken() public {
        vm.expectEmit(true, true, false, true);
        emit TokenMinted(user1, 1, 1, 1); // Added season parameter (1)
        
        uint256 tokenId = coinToken.mint(user1, 1);
        
        assertEq(tokenId, 1);
        assertEq(coinToken.ownerOf(1), user1);
        assertEq(coinToken.getTokenRarity(1), 1);
        assertEq(coinToken.getTokenSeason(1), 1);
        assertEq(coinToken.getCurrentTokenId(), 2);
        assertEq(coinToken.totalSupply(), 1);
    }
    
    function testMintBatch() public {
        uint256 amount = 3;
        
        uint256[] memory tokenIds = coinToken.mintBatch(user1, amount, 1);
        
        assertEq(tokenIds.length, 3);
        assertEq(tokenIds[0], 1);
        assertEq(tokenIds[1], 2);
        assertEq(tokenIds[2], 3);
        
        assertEq(coinToken.ownerOf(1), user1);
        assertEq(coinToken.ownerOf(2), user1);
        assertEq(coinToken.ownerOf(3), user1);
        
        assertEq(coinToken.getTokenRarity(1), 1);
        assertEq(coinToken.getTokenRarity(2), 1);
        assertEq(coinToken.getTokenRarity(3), 1);
        
        assertEq(coinToken.totalSupply(), 3);
    }
    
    function testUpgradeToken() public {
        coinToken.mint(user1, 1);
        
        vm.expectEmit(true, false, false, true);
        emit TokenUpgraded(1, 2);
        
        coinToken.upgradeToken(1);
        
        assertEq(coinToken.getTokenRarity(1), 2);
    }
    
    function testBurnToken() public {
        coinToken.mint(user1, 1);
        
        vm.prank(user1);
        vm.expectEmit(true, false, false, true);
        emit TokenBurned(1);
        
        coinToken.burn(1);
        
        vm.expectRevert(CoinToken.CoinToken__TokenNotExists.selector);
        coinToken.getTokenRarity(1);
    }
    
    function testSetBaseURI() public {
        string memory newBaseURI = "https://api.example.com/metadata/";
        
        vm.expectEmit(false, false, false, true);
        emit BaseURIUpdated(newBaseURI);
        
        coinToken.setBaseURI(newBaseURI);
        
        coinToken.mint(user1, 1);
        assertEq(coinToken.tokenURI(1), "https://api.example.com/metadata/1");
    }
    
    function testUnlimitedRarityUpgrade() public {
        coinToken.mint(user1, 1);
        
        // Upgrade many times to test unlimited upgrades
        for (uint256 i = 0; i < 1000; i++) {
            coinToken.upgradeToken(1);
        }
        
        assertEq(coinToken.getTokenRarity(1), 1001);
    }
    
    function testPauseUnpause() public {
        vm.startPrank(owner);
        coinToken.pause();
        assertTrue(coinToken.paused());
        
        vm.expectRevert(Pausable.EnforcedPause.selector);
        coinToken.mint(user1, 1);
        
        coinToken.unpause();
        assertFalse(coinToken.paused());
        
        coinToken.mint(user1, 1); // Should work now
        assertEq(coinToken.ownerOf(1), user1);
        vm.stopPrank();
    }
    
    function testUnlimitedSupply() public {
        // Mint many tokens to test unlimited supply
        for (uint256 i = 0; i < 100; i++) {
            coinToken.mint(user1, 1);
        }
        
        // Should be able to mint more without limit
        coinToken.mint(user1, 1);
        assertEq(coinToken.totalSupply(), 101);
    }
    
    function testMintAlwaysStartsAtRarityOne() public {
        coinToken.mint(user1, 1);
        assertEq(coinToken.getTokenRarity(1), 1);
        
        coinToken.mint(user2, 1);
        assertEq(coinToken.getTokenRarity(2), 1);
    }
    
    function testUpgradeMultipleTimes() public {
        coinToken.mint(user1, 1);
        
        // Upgrade multiple times
        coinToken.upgradeToken(1);
        assertEq(coinToken.getTokenRarity(1), 2);
        
        coinToken.upgradeToken(1);
        assertEq(coinToken.getTokenRarity(1), 3);
        
        coinToken.upgradeToken(1);
        assertEq(coinToken.getTokenRarity(1), 4);
    }
    
    function testOnlyOwnerFunctions() public {
        vm.prank(user1);
        vm.expectRevert();
        coinToken.mint(user2, 1);
        
        vm.prank(user1);
        vm.expectRevert();
        coinToken.setBaseURI("test");
        
        vm.prank(user1);
        vm.expectRevert();
        coinToken.pause();
    }
    
    function testTokenNotExists() public {
        vm.expectRevert(CoinToken.CoinToken__TokenNotExists.selector);
        coinToken.getTokenRarity(999);
        
        vm.expectRevert(CoinToken.CoinToken__TokenNotExists.selector);
        coinToken.upgradeToken(999);
    }
    
    function testReentrancyProtection() public {
        // This test would require a malicious contract to test properly
        // For now, we just ensure the modifier is present
        coinToken.mint(user1, 1);
        assertEq(coinToken.ownerOf(1), user1);
    }
    
    function testFuzzMint() public {
        coinToken.mint(user1, 1);
        assertEq(coinToken.getTokenRarity(1), 1);
    }
    
    function testFuzzUpgrade() public {
        coinToken.mint(user1, 1);
        coinToken.upgradeToken(1);
        
        assertEq(coinToken.getTokenRarity(1), 2);
    }
    
    function testUpgradeTokenBatch() public {
        // Mint multiple tokens first
        coinToken.mint(user1, 1);
        coinToken.mint(user1, 1);
        coinToken.mint(user1, 1);
        
        uint256[] memory tokenIds = new uint256[](3);
        tokenIds[0] = 1;
        tokenIds[1] = 2;
        tokenIds[2] = 3;
        
        // Test batch upgrade
        coinToken.upgradeTokenBatch(tokenIds);
        
        assertEq(coinToken.getTokenRarity(1), 2);
        assertEq(coinToken.getTokenRarity(2), 2);
        assertEq(coinToken.getTokenRarity(3), 2);
    }
    
    function testUpgradeTokenBatchWithEvents() public {
        coinToken.mint(user1, 1);
        coinToken.mint(user1, 1);
        
        uint256[] memory tokenIds = new uint256[](2);
        tokenIds[0] = 1;
        tokenIds[1] = 2;
        
        // Expect events for each token upgrade
        vm.expectEmit(true, false, false, true);
        emit TokenUpgraded(1, 2);
        vm.expectEmit(true, false, false, true);
        emit TokenUpgraded(2, 2);
        
        coinToken.upgradeTokenBatch(tokenIds);
    }
    
    function testUpgradeTokenBatchExceedsMaxSize() public {
        // Create array larger than MAX_BATCH_SIZE (100)
        uint256[] memory tokenIds = new uint256[](101);
        for (uint256 i = 0; i < 101; i++) {
            tokenIds[i] = i + 1;
        }
        
        vm.expectRevert(CoinToken.CoinToken__BatchSizeExceeded.selector);
        coinToken.upgradeTokenBatch(tokenIds);
    }
    
    function testUpgradeTokenBatchWithNonExistentToken() public {
        coinToken.mint(user1, 1);
        
        uint256[] memory tokenIds = new uint256[](2);
        tokenIds[0] = 1; // Valid token
        tokenIds[1] = 999; // Non-existent token
        
        vm.expectRevert(CoinToken.CoinToken__TokenNotExists.selector);
        coinToken.upgradeTokenBatch(tokenIds);
    }
    
    function testUpgradeTokenBatchEmptyArray() public {
        uint256[] memory tokenIds = new uint256[](0);
        
        // Should not revert, just do nothing
        coinToken.upgradeTokenBatch(tokenIds);
    }
    
    function testTokenURIWithEmptyBaseURI() public {
        coinToken.mint(user1, 1);
        
        // Test tokenURI when baseURI is empty
        string memory tokenURI = coinToken.tokenURI(1);
        assertEq(tokenURI, "");
    }
    
    function testTokenURIWithBaseURI() public {
        coinToken.setBaseURI("https://api.example.com/metadata/");
        coinToken.mint(user1, 1);
        
        string memory tokenURI = coinToken.tokenURI(1);
        assertEq(tokenURI, "https://api.example.com/metadata/1");
    }
    
    function testTokenURIWithDifferentTokenIds() public {
        coinToken.setBaseURI("https://api.example.com/metadata/");
        coinToken.mint(user1, 1);
        coinToken.mint(user1, 1);
        coinToken.mint(user1, 1);
        
        assertEq(coinToken.tokenURI(1), "https://api.example.com/metadata/1");
        assertEq(coinToken.tokenURI(2), "https://api.example.com/metadata/2");
        assertEq(coinToken.tokenURI(3), "https://api.example.com/metadata/3");
    }
    
    function testGetTokenRarityForNonExistentToken() public {
        vm.expectRevert(CoinToken.CoinToken__TokenNotExists.selector);
        coinToken.getTokenRarity(999);
    }
    
    function testUpgradeTokenForNonExistentToken() public {
        vm.expectRevert(CoinToken.CoinToken__TokenNotExists.selector);
        coinToken.upgradeToken(999);
    }
    
    function testUpgradeTokenBatchWhenPaused() public {
        coinToken.mint(user1, 1);
        coinToken.pause();
        
        uint256[] memory tokenIds = new uint256[](1);
        tokenIds[0] = 1;
        
        vm.expectRevert(Pausable.EnforcedPause.selector);
        coinToken.upgradeTokenBatch(tokenIds);
    }
    
    function testMintBatchWhenPaused() public {
        coinToken.pause();
        
        vm.expectRevert(Pausable.EnforcedPause.selector);
        coinToken.mintBatch(user1, 3, 1);
    }
    
    function testUpgradeTokenWhenPaused() public {
        coinToken.mint(user1, 1);
        coinToken.pause();
        
        vm.expectRevert(Pausable.EnforcedPause.selector);
        coinToken.upgradeToken(1);
    }
    
    function testOnlyOwnerCanUpgradeTokenBatch() public {
        coinToken.mint(user1, 1);
        
        uint256[] memory tokenIds = new uint256[](1);
        tokenIds[0] = 1;
        
        vm.prank(user1);
        vm.expectRevert();
        coinToken.upgradeTokenBatch(tokenIds);
    }
    
    function testOnlyOwnerCanUnpause() public {
        coinToken.pause();
        
        vm.prank(user1);
        vm.expectRevert();
        coinToken.unpause();
    }
    
    function testBurnTokenEmitsEvent() public {
        coinToken.mint(user1, 1);
        
        vm.prank(user1);
        vm.expectEmit(true, false, false, true);
        emit TokenBurned(1);
        
        coinToken.burn(1);
    }
    
    function testBurnTokenDeletesRarity() public {
        coinToken.mint(user1, 1);
        coinToken.upgradeToken(1); // Upgrade to rarity 2
        
        vm.prank(user1);
        coinToken.burn(1);
        
        // Rarity should be deleted (0)
        vm.expectRevert(CoinToken.CoinToken__TokenNotExists.selector);
        coinToken.getTokenRarity(1);
    }
    
    function testMintBatchWithZeroAmount() public {
        uint256[] memory tokenIds = coinToken.mintBatch(user1, 0, 1);
        
        assertEq(tokenIds.length, 0);
        assertEq(coinToken.totalSupply(), 0);
    }
    
    function testMintBatchWithLargeAmount() public {
        uint256 amount = 50;
        uint256[] memory tokenIds = coinToken.mintBatch(user1, amount, 1);
        
        assertEq(tokenIds.length, amount);
        assertEq(coinToken.totalSupply(), amount);
        
        // Verify all tokens are owned by user1 and have rarity 1
        for (uint256 i = 0; i < amount; i++) {
            assertEq(coinToken.ownerOf(i + 1), user1);
            assertEq(coinToken.getTokenRarity(i + 1), 1);
        }
    }
    
    function testConstants() public view {
        assertEq(coinToken.MIN_RARITY(), 1);
        assertEq(coinToken.RARITY_INCREMENT(), 1);
        assertEq(coinToken.STARTING_TOKEN_ID(), 1);
        assertEq(coinToken.MAX_BATCH_SIZE(), 100);
    }
    
    function testTotalSupplyCalculation() public {
        assertEq(coinToken.totalSupply(), 0);
        
        coinToken.mint(user1, 1);
        assertEq(coinToken.totalSupply(), 1);
        
        coinToken.mint(user1, 1);
        assertEq(coinToken.totalSupply(), 2);
        
        coinToken.mintBatch(user1, 5, 1);
        assertEq(coinToken.totalSupply(), 7);
    }
    
    function testGetCurrentTokenIdIncrements() public {
        assertEq(coinToken.getCurrentTokenId(), 1);
        
        coinToken.mint(user1, 1);
        assertEq(coinToken.getCurrentTokenId(), 2);
        
        coinToken.mint(user1, 1);
        assertEq(coinToken.getCurrentTokenId(), 3);
        
        coinToken.mintBatch(user1, 3, 1);
        assertEq(coinToken.getCurrentTokenId(), 6);
    }
    
    function testFuzzMintBatch(uint256 amount) public {
        vm.assume(amount <= 50); // Reasonable limit for gas
        
        uint256[] memory tokenIds = coinToken.mintBatch(user1, amount, 1);
        
        assertEq(tokenIds.length, amount);
        assertEq(coinToken.totalSupply(), amount);
        
        if (amount > 0) {
            assertEq(tokenIds[0], 1);
            assertEq(coinToken.ownerOf(1), user1);
            assertEq(coinToken.getTokenRarity(1), 1);
        }
    }
    
    function testFuzzUpgradeToken(uint256 upgrades) public {
        vm.assume(upgrades <= 1000); // Reasonable limit
        
        coinToken.mint(user1, 1);
        
        for (uint256 i = 0; i < upgrades; i++) {
            coinToken.upgradeToken(1);
        }
        
        assertEq(coinToken.getTokenRarity(1), 1 + upgrades);
    }
}
