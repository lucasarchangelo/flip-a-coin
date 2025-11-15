// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Test.sol";
import "../src/FlipACoinGame.sol";
import "../src/CoinToken.sol";
import "../src/mocks/MockVRFCoordinatorV2.sol";

contract FlipACoinGameSimpleTest is Test {
    FlipACoinGame public game;
    CoinToken public coinToken;
    MockVRFCoordinatorV2 public vrfCoordinator;
    
    address public owner;
    address public player1;
    address public player2;
    
    uint64 public subscriptionId;
    bytes32 public keyHash = keccak256("test-key-hash");
    uint32 public callbackGasLimit = 100000;
    uint16 public requestConfirmations = 3;
    
    // Allow test contract to receive ETH
    receive() external payable {}
    
    function setUp() public {
        owner = address(this);
        player1 = makeAddr("player1");
        player2 = makeAddr("player2");
        
        // Deploy contracts
        coinToken = new CoinToken(owner);
        vrfCoordinator = new MockVRFCoordinatorV2();
        game = new FlipACoinGame(owner, address(coinToken));
        
        // Grant necessary roles to the game contract so it can mint/burn/upgrade NFTs
        coinToken.grantRole(coinToken.MINTER_ROLE(), address(game));
        coinToken.grantRole(coinToken.BURNER_ROLE(), address(game));
        coinToken.grantRole(coinToken.UPGRADER_ROLE(), address(game));
        
        // Create VRF subscription
        subscriptionId = vrfCoordinator.createSubscription(owner);
        
        // Configure VRF
        game.configureVRF(
            address(vrfCoordinator),
            keyHash,
            callbackGasLimit,
            requestConfirmations,
            subscriptionId
        );
        
        // Add game contract as consumer
        vrfCoordinator.addConsumer(subscriptionId, address(game));
        
        // Configure season 1
        game.configureSeason(1, 0.01 ether, 5, 500); // ticketPrice: 0.01 ether, winnerLevel: 5, ownerPercent: 5% (500 basis points)
        
        // Fund players
        vm.deal(player1, 10 ether);
        vm.deal(player2, 10 ether);
    }
    
    function testBasicGameFlow() public {
        vm.startPrank(player1);
        
        // Start game with new NFT
        uint256 gameId = game.flipACoin{value: 0.01 ether}(0, FlipACoinGame.CoinOutcome.HEADS);
        
        assertEq(gameId, 0);
        assertEq(game.totalGames(), 1);
        assertEq(game.pendingGames(), 1);
        
        // Check game state
        FlipACoinGame.GameRequest memory gameRequest = game.getGame(gameId);
        assertEq(gameRequest.player, player1);
        assertEq(gameRequest.tokenIds.length, 1);
        assertEq(gameRequest.tokenIds[0], 0);
        assertEq(uint256(gameRequest.playerGuesses[0]), uint256(FlipACoinGame.CoinOutcome.HEADS));
        assertEq(uint256(gameRequest.state), uint256(FlipACoinGame.GameState.PENDING));
        
        vm.stopPrank();
    }
    
    function testGameWithExistingNFT() public {
        // Mint NFT to player1 using the game contract (since it owns the CoinToken)
        vm.startPrank(address(game));
        coinToken.mint(player1, 1);
        vm.stopPrank();
        
        vm.startPrank(player1);
        
        // Approve game contract to transfer NFT
        coinToken.approve(address(game), 1);
        
        // Start game with existing NFT
        uint256 gameId = game.flipACoin{value: 0.01 ether}(1, FlipACoinGame.CoinOutcome.TAILS);
        
        assertEq(gameId, 0);
        assertEq(coinToken.ownerOf(1), address(game)); // NFT transferred to game
        
        vm.stopPrank();
    }
    
    function testInsufficientFee() public {
        vm.startPrank(player1);
        
        vm.expectRevert(FlipACoinGame.FlipACoinGame__InsufficientEntryFee.selector);
        game.flipACoin{value: 0.005 ether}(0, FlipACoinGame.CoinOutcome.HEADS);
        
        vm.stopPrank();
    }
    
    function testTokenNotOwned() public {
        // Mint NFT to player2 using the game contract
        vm.startPrank(address(game));
        coinToken.mint(player2, 1);
        vm.stopPrank();
        
        vm.startPrank(player1);
        
        vm.expectRevert(FlipACoinGame.FlipACoinGame__TokenNotOwnedByPlayer.selector);
        game.flipACoin{value: 0.01 ether}(1, FlipACoinGame.CoinOutcome.HEADS);
        
        vm.stopPrank();
    }
    
    function testPauseUnpause() public {
        // Pause the game
        game.pause();
        assertTrue(game.paused());
        
        vm.startPrank(player1);
        
        // Should not be able to start game when paused
        vm.expectRevert();
        game.flipACoin{value: 0.01 ether}(0, FlipACoinGame.CoinOutcome.HEADS);
        
        vm.stopPrank();
        
        // Unpause
        game.unpause();
        assertFalse(game.paused());
        
        vm.startPrank(player1);
        
        // Should work now
        game.flipACoin{value: 0.01 ether}(0, FlipACoinGame.CoinOutcome.HEADS);
        
        vm.stopPrank();
    }
    
    function testOnlyOwnerFunctions() public {
        vm.startPrank(player1);
        
        // Should not be able to configure VRF
        vm.expectRevert();
        game.configureVRF(address(vrfCoordinator), keyHash, callbackGasLimit, requestConfirmations, subscriptionId);
        
        // Should not be able to pause
        vm.expectRevert();
        game.pause();
        
        
        vm.stopPrank();
    }
    
    
    
    function testGameStats() public {
        vm.startPrank(player1);
        
        // Start a game
        game.flipACoin{value: 0.01 ether}(0, FlipACoinGame.CoinOutcome.HEADS);
        
        // Check stats
        (uint256 totalGames, uint256 pendingGames, uint256 completedGames) = game.getGameStats();
        assertEq(totalGames, 1);
        assertEq(pendingGames, 1);
        assertEq(completedGames, 0);
        
        vm.stopPrank();
    }
    
    function testPlayerGames() public {
        vm.startPrank(player1);
        
        // Start multiple games
        uint256 gameId1 = game.flipACoin{value: 0.01 ether}(0, FlipACoinGame.CoinOutcome.HEADS);
        uint256 gameId2 = game.flipACoin{value: 0.01 ether}(0, FlipACoinGame.CoinOutcome.TAILS);
        
        assertEq(gameId1, 0);
        assertEq(gameId2, 1);
        
        // Check player games (now returns requestIds)
        uint256[] memory playerGames = game.getPlayerGames(player1);
        assertEq(playerGames.length, 2);
        // Note: requestIds are generated by VRF, so we can't predict exact values
        // Just verify we have 2 games
        assertTrue(playerGames[0] > 0);
        assertTrue(playerGames[1] > 0);
        
        vm.stopPrank();
    }
    
    function testMultiBetGame() public {
        // Create some NFTs first
        vm.startPrank(address(game));
        uint256 tokenId1 = coinToken.mint(player1, 1);
        uint256 tokenId2 = coinToken.mint(player1, 1);
        vm.stopPrank();
        
        vm.startPrank(player1);
        
        // Approve the game contract to transfer NFTs
        coinToken.approve(address(game), tokenId1);
        coinToken.approve(address(game), tokenId2);
        
        // Start a multi-bet game: 2 new NFTs + 2 existing NFTs
        uint256[] memory tokenIds = new uint256[](4);
        FlipACoinGame.CoinOutcome[] memory guesses = new FlipACoinGame.CoinOutcome[](4);
        
        tokenIds[0] = 0; // New NFT
        tokenIds[1] = tokenId1; // Existing NFT
        tokenIds[2] = 0; // New NFT
        tokenIds[3] = tokenId2; // Existing NFT
        
        guesses[0] = FlipACoinGame.CoinOutcome.HEADS;
        guesses[1] = FlipACoinGame.CoinOutcome.TAILS;
        guesses[2] = FlipACoinGame.CoinOutcome.HEADS;
        guesses[3] = FlipACoinGame.CoinOutcome.TAILS;
        
        // Calculate required fee (4 bets * 0.01 ether)
        uint256 requiredFee = 0.04 ether;
        
        uint256 gameId = game.flipACoinMulti{value: requiredFee}(tokenIds, guesses);
        
        // Check game state
        FlipACoinGame.GameRequest memory gameRequest = game.getGame(gameId);
        assertEq(gameRequest.tokenIds.length, 4);
        assertEq(gameRequest.playerGuesses.length, 4);
        assertEq(gameRequest.tokenIds[0], 0);
        assertEq(gameRequest.tokenIds[1], tokenId1);
        assertEq(gameRequest.tokenIds[2], 0);
        assertEq(gameRequest.tokenIds[3], tokenId2);
        
        // Check that existing NFTs were transferred to the game contract
        assertEq(coinToken.ownerOf(tokenId1), address(game));
        assertEq(coinToken.ownerOf(tokenId2), address(game));
        
        vm.stopPrank();
    }
    
    function testMultiBetValidation() public {
        vm.startPrank(player1);
        
        // Test empty arrays
        uint256[] memory emptyTokenIds = new uint256[](0);
        FlipACoinGame.CoinOutcome[] memory emptyGuesses = new FlipACoinGame.CoinOutcome[](0);
        
        vm.expectRevert(FlipACoinGame.FlipACoinGame__InvalidBetArrays.selector);
        game.flipACoinMulti{value: 0.01 ether}(emptyTokenIds, emptyGuesses);
        
        // Test mismatched array lengths
        uint256[] memory tokenIds = new uint256[](2);
        FlipACoinGame.CoinOutcome[] memory guesses = new FlipACoinGame.CoinOutcome[](1);
        
        tokenIds[0] = 0;
        tokenIds[1] = 0;
        guesses[0] = FlipACoinGame.CoinOutcome.HEADS;
        
        vm.expectRevert(FlipACoinGame.FlipACoinGame__InvalidBetArrays.selector);
        game.flipACoinMulti{value: 0.02 ether}(tokenIds, guesses);
        
        // Test too many bets
        uint256[] memory tooManyTokenIds = new uint256[](11);
        FlipACoinGame.CoinOutcome[] memory tooManyGuesses = new FlipACoinGame.CoinOutcome[](11);
        
        for (uint256 i = 0; i < 11; i++) {
            tooManyTokenIds[i] = 0;
            tooManyGuesses[i] = FlipACoinGame.CoinOutcome.HEADS;
        }
        
        vm.expectRevert(FlipACoinGame.FlipACoinGame__TooManyBets.selector);
        game.flipACoinMulti{value: 0.11 ether}(tooManyTokenIds, tooManyGuesses);
        
        vm.stopPrank();
    }
}
