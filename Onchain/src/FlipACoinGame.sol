// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import "./CoinToken.sol";
import "./interfaces/IVRFCoordinatorV2.sol";

/**
 * @title FlipACoinGame
 * @dev Game contract that allows users to flip coins and bet NFTs
 * @notice Users can bet existing NFTs or create new ones through coin flips
 */
contract FlipACoinGame is Ownable, Pausable, ReentrancyGuard, IERC721Receiver, IVRFConsumerBaseV2 {
    /// @dev Coin outcomes
    enum CoinOutcome {
        HEADS,
        TAILS
    }

    /// @dev Game states
    enum GameState {
        PENDING,
        COMPLETED,
        FAILED
    }

    /// @dev Game request structure
    struct GameRequest {
        uint256 gameId;
        address player;
        uint256[] tokenIds; // 0 means mint new NFT, >0 means bet existing NFT
        CoinOutcome[] playerGuesses; // Corresponding guesses for each token
        GameState state;
        uint256 timestamp;
    }

    /// @dev Season configuration structure
    struct SeasonConfig {
        uint256 ticketPrice;
        uint256 winnerLevel;
        uint256 ownerPercent; // in basis points (e.g., 500 = 5%)
        bool isActive;
        uint256 startTime;
    }

    /// @dev Constants
    uint256 public constant MAX_BETS_PER_GAME = 10; // Maximum number of bets per game

    /// @dev State variables
    CoinToken public immutable coinToken;
    IVRFCoordinatorV2 public vrfCoordinator;
    bytes32 public keyHash;
    uint32 public callbackGasLimit;
    uint16 public requestConfirmations;
    uint64 public subscriptionId;

    /// @dev Game tracking
    mapping(uint256 => GameRequest) public gameRequests; // requestId => GameRequest
    mapping(uint256 => uint256) public gameIdToRequestId; // gameId => requestId
    mapping(address => uint256[]) public playerGames; // player => requestId[]
    uint256 public totalGames;
    uint256 public pendingGames;

    /// @dev Season system
    uint256 public currentSeason;
    uint256 public prizePool;
    mapping(uint256 => SeasonConfig) public seasons; // season => SeasonConfig

    /// @dev Events
    event GameStarted(
        address indexed player,
        uint256 indexed gameId,
        uint256[] tokenIds,
        CoinOutcome[] guesses,
        uint256 requestId
    );
    event GameCompleted(
        address indexed player,
        uint256 indexed gameId,
        bool[] results,
        uint256[] tokenIds,
        CoinOutcome[] outcomes
    );
    event NFTCreated(address indexed player, uint256 indexed tokenId);
    event NFTUpgraded(address indexed player, uint256 indexed tokenId, uint256 newRarity);
    event NFTBurned(address indexed player, uint256 indexed tokenId);
    event VRFConfigUpdated(
        address vrfCoordinator,
        bytes32 keyHash,
        uint32 callbackGasLimit,
        uint16 requestConfirmations,
        uint64 subscriptionId
    );
    event SeasonStarted(
        uint256 indexed season,
        uint256 ticketPrice,
        uint256 winnerLevel,
        uint256 ownerPercent
    );
    event WinnerFound(
        address indexed winner,
        uint256 indexed tokenId,
        uint256 rarity,
        uint256 prizeAmount,
        uint256 newSeason
    );
    event PrizePoolUpdated(uint256 newAmount);
    event OwnerPaymentSent(address indexed owner, uint256 amount);

    /// @dev Custom errors
    error FlipACoinGame__InvalidTokenId();
    error FlipACoinGame__TokenNotOwnedByPlayer();
    error FlipACoinGame__GameNotFound();
    error FlipACoinGame__GameNotPending();
    error FlipACoinGame__InsufficientEntryFee();
    error FlipACoinGame__VRFNotConfigured();
    error FlipACoinGame__InvalidCoinOutcome();
    error FlipACoinGame__InvalidBetArrays();
    error FlipACoinGame__TooManyBets();
    error FlipACoinGame__InvalidSeason();
    error FlipACoinGame__SeasonNotConfigured();
    error FlipACoinGame__SeasonAlreadyStarted();
    error FlipACoinGame__NoPrizePool();

    /**
     * @dev Constructor initializes the game contract
     * @param initialOwner The address that will own the contract
     * @param _coinToken Address of the CoinToken NFT contract
     */
    constructor(
        address initialOwner,
        address _coinToken
    ) Ownable(initialOwner) {
        coinToken = CoinToken(_coinToken);
        currentSeason = 1; // Start with season 1
    }

    /**
     * @dev Configure VRF parameters
     * @param _vrfCoordinator Address of the VRF coordinator
     * @param _keyHash Key hash for VRF
     * @param _callbackGasLimit Gas limit for callback
     * @param _requestConfirmations Number of confirmations required
     * @param _subscriptionId VRF subscription ID
     */
    function configureVRF(
        address _vrfCoordinator,
        bytes32 _keyHash,
        uint32 _callbackGasLimit,
        uint16 _requestConfirmations,
        uint64 _subscriptionId
    ) external onlyOwner {
        vrfCoordinator = IVRFCoordinatorV2(_vrfCoordinator);
        keyHash = _keyHash;
        callbackGasLimit = _callbackGasLimit;
        requestConfirmations = _requestConfirmations;
        subscriptionId = _subscriptionId;

        emit VRFConfigUpdated(
            _vrfCoordinator,
            _keyHash,
            _callbackGasLimit,
            _requestConfirmations,
            _subscriptionId
        );
    }

    /**
     * @dev Configure a season (only for seasons that haven't started)
     * @param season The season number to configure
     * @param ticketPrice The price per bet for this season
     * @param winnerLevel The rarity level needed to win the prize
     * @param ownerPercent The owner's percentage in basis points (e.g., 500 = 5%)
     */
    function configureSeason(
        uint256 season,
        uint256 ticketPrice,
        uint256 winnerLevel,
        uint256 ownerPercent
    ) external onlyOwner {
        if (seasons[season].isActive) {
            revert FlipACoinGame__SeasonAlreadyStarted();
        }
        
        bool shouldActivate = (season == 1 && currentSeason == 1);
        
        seasons[season] = SeasonConfig({
            ticketPrice: ticketPrice,
            winnerLevel: winnerLevel,
            ownerPercent: ownerPercent,
            isActive: shouldActivate, // Activate season 1 automatically if it's the current season
            startTime: shouldActivate ? block.timestamp : 0
        });
        
        // If configuring season 1 and it's the current season, activate it automatically
        if (shouldActivate) {
            emit SeasonStarted(1, ticketPrice, winnerLevel, ownerPercent);
        }
    }

    /**
     * @dev Start a coin flip game
     * @param tokenId Token ID to bet (0 for new NFT)
     * @param guess Player's guess (HEADS or TAILS)
     * @return gameId The ID of the created game
     */
    function flipACoin(
        uint256 tokenId,
        CoinOutcome guess
    ) external payable whenNotPaused nonReentrant returns (uint256) {
        // Check if season is configured and active
        SeasonConfig memory seasonConfig = seasons[currentSeason];
        if (!seasonConfig.isActive) {
            revert FlipACoinGame__SeasonNotConfigured();
        }

        uint256 ticketPrice = seasonConfig.ticketPrice;
        if (msg.value < ticketPrice) {
            revert FlipACoinGame__InsufficientEntryFee();
        }

        if (address(vrfCoordinator) == address(0)) {
            revert FlipACoinGame__VRFNotConfigured();
        }

        // Validate token ownership and season if betting existing NFT
        if (tokenId > 0) {
            if (coinToken.ownerOf(tokenId) != msg.sender) {
                revert FlipACoinGame__TokenNotOwnedByPlayer();
            }

            // Validate NFT is from current season
            if (coinToken.getTokenSeason(tokenId) != currentSeason) {
                revert FlipACoinGame__InvalidSeason();
            }

            // Transfer NFT to this contract
            coinToken.transferFrom(msg.sender, address(this), tokenId);
        }

        // Calculate owner percentage and send directly
        uint256 ownerAmount = (ticketPrice * seasonConfig.ownerPercent) / 10000;
        if (ownerAmount > 0) {
            address ownerAddress = owner();
            (bool success, ) = payable(ownerAddress).call{value: ownerAmount}("");
            require(success, "Owner payment failed");
            emit OwnerPaymentSent(ownerAddress, ownerAmount);
        }

        // Add remaining to prize pool
        uint256 prizeAmount = ticketPrice - ownerAmount;
        prizePool += prizeAmount;
        emit PrizePoolUpdated(prizePool);

        // Create game request
        uint256 gameId = totalGames++;
        uint256 requestId = _requestRandomness(1);

        // Create arrays for storage
        uint256[] memory storedTokenIds = new uint256[](1);
        CoinOutcome[] memory storedGuesses = new CoinOutcome[](1);
        storedTokenIds[0] = tokenId;
        storedGuesses[0] = guess;

        gameRequests[requestId] = GameRequest({
            gameId: gameId,
            player: msg.sender,
            tokenIds: storedTokenIds,
            playerGuesses: storedGuesses,
            state: GameState.PENDING,
            timestamp: block.timestamp
        });

        gameIdToRequestId[gameId] = requestId;
        playerGames[msg.sender].push(requestId);
        pendingGames++;

        emit GameStarted(msg.sender, gameId, storedTokenIds, storedGuesses, requestId);

        return gameId;
    }

    /**
     * @dev Start a new coin flip game with multiple bets
     * @param tokenIds Array of token IDs to bet (0 means mint new NFT, >0 means bet existing NFT)
     * @param guesses Array of player's guesses (HEADS or TAILS) corresponding to each token
     * @return gameId The ID of the created game
     */
    function flipACoinMulti(
        uint256[] calldata tokenIds,
        CoinOutcome[] calldata guesses
    ) external payable whenNotPaused nonReentrant returns (uint256) {
        // Validate input arrays
        if (tokenIds.length == 0 || tokenIds.length != guesses.length) {
            revert FlipACoinGame__InvalidBetArrays();
        }
        
        if (tokenIds.length > MAX_BETS_PER_GAME) {
            revert FlipACoinGame__TooManyBets();
        }

        // Check if season is configured and active
        SeasonConfig memory seasonConfig = seasons[currentSeason];
        if (!seasonConfig.isActive) {
            revert FlipACoinGame__SeasonNotConfigured();
        }

        uint256 ticketPrice = seasonConfig.ticketPrice;
        uint256 requiredFee = ticketPrice * tokenIds.length;
        if (msg.value < requiredFee) {
            revert FlipACoinGame__InsufficientEntryFee();
        }

        if (address(vrfCoordinator) == address(0)) {
            revert FlipACoinGame__VRFNotConfigured();
        }

        // Validate and collect existing NFTs
        for (uint256 i = 0; i < tokenIds.length; i++) {
            uint256 tokenId = tokenIds[i];
            
            if (tokenId > 0) {
                // Validate token ownership
                if (coinToken.ownerOf(tokenId) != msg.sender) {
                    revert FlipACoinGame__TokenNotOwnedByPlayer();
                }

                // Validate NFT is from current season
                if (coinToken.getTokenSeason(tokenId) != currentSeason) {
                    revert FlipACoinGame__InvalidSeason();
                }

                // Transfer NFT to this contract
                coinToken.transferFrom(msg.sender, address(this), tokenId);
            }
        }

        // Calculate owner percentage and send directly for all bets
        uint256 totalOwnerAmount = (requiredFee * seasonConfig.ownerPercent) / 10000;
        if (totalOwnerAmount > 0) {
            address ownerAddress = owner();
            (bool success, ) = payable(ownerAddress).call{value: totalOwnerAmount}("");
            require(success, "Owner payment failed");
            emit OwnerPaymentSent(ownerAddress, totalOwnerAmount);
        }

        // Add remaining to prize pool
        uint256 totalPrizeAmount = requiredFee - totalOwnerAmount;
        prizePool += totalPrizeAmount;
        emit PrizePoolUpdated(prizePool);

        // Create game request
        uint256 gameId = totalGames++;
        uint256 requestId = _requestRandomness(uint32(tokenIds.length));

        // Create arrays for storage
        uint256[] memory storedTokenIds = new uint256[](tokenIds.length);
        CoinOutcome[] memory storedGuesses = new CoinOutcome[](guesses.length);
        
        for (uint256 i = 0; i < tokenIds.length; i++) {
            storedTokenIds[i] = tokenIds[i];
            storedGuesses[i] = guesses[i];
        }

        gameRequests[requestId] = GameRequest({
            gameId: gameId,
            player: msg.sender,
            tokenIds: storedTokenIds,
            playerGuesses: storedGuesses,
            state: GameState.PENDING,
            timestamp: block.timestamp
        });

        gameIdToRequestId[gameId] = requestId;
        playerGames[msg.sender].push(requestId);
        pendingGames++;

        emit GameStarted(msg.sender, gameId, storedTokenIds, storedGuesses, requestId);

        return gameId;
    }

    /**
     * @dev Fulfill random words from VRF (called by VRF coordinator)
     * @param requestId The request ID from VRF
     * @param randomWords Array of random words
     */
    function fulfillRandomWords(
        uint256 requestId,
        uint256[] memory randomWords
    ) external {
        GameRequest storage game = gameRequests[requestId];
        if (game.player == address(0)) {
            revert FlipACoinGame__GameNotFound();
        }

        if (game.state != GameState.PENDING) {
            revert FlipACoinGame__GameNotPending();
        }

        // Process each bet in the game
        uint256 numBets = game.tokenIds.length;
        bool[] memory results = new bool[](numBets);
        CoinOutcome[] memory outcomes = new CoinOutcome[](numBets);
        
        for (uint256 i = 0; i < numBets; i++) {
            // Generate different random outcome for each bet
            uint256 randomIndex = i < randomWords.length ? i : 0;
            CoinOutcome result = CoinOutcome(randomWords[randomIndex] % 2);
            outcomes[i] = result;
            
            bool won = (game.playerGuesses[i] == result);
            results[i] = won;
            
            // Process individual bet outcome
            if (won) {
                _processWin(game, i);
            } else {
                _processLoss(game, i);
            }
        }

        game.state = GameState.COMPLETED;
        pendingGames--;

        emit GameCompleted(game.player, game.gameId, results, game.tokenIds, outcomes);
    }

    /**
     * @dev Process a winning bet
     * @param game The game request
     * @param betIndex The index of the bet to process
     */
    function _processWin(GameRequest storage game, uint256 betIndex) internal {
        uint256 tokenId = game.tokenIds[betIndex];
        SeasonConfig memory seasonConfig = seasons[currentSeason];
        
        uint256 winningTokenId;
        uint256 winningRarity;
        bool isWinner = false;
        
        if (tokenId == 0) {
            // Mint new NFT with current season
            uint256 newTokenId = coinToken.mint(game.player, currentSeason);
            emit NFTCreated(game.player, newTokenId);
            
            // Check if new NFT reaches winner level (new NFTs start at rarity 1)
            if (seasonConfig.winnerLevel == 1) {
                winningTokenId = newTokenId;
                winningRarity = 1;
                isWinner = true;
            }
        } else {
            // Upgrade existing NFT
            coinToken.upgradeToken(tokenId);
            uint256 newRarity = coinToken.getTokenRarity(tokenId);
            
            // Transfer NFT back to player
            coinToken.transferFrom(address(this), game.player, tokenId);
            
            emit NFTUpgraded(game.player, tokenId, newRarity);
            
            // Check if this token reached the winner level
            if (newRarity >= seasonConfig.winnerLevel) {
                winningTokenId = tokenId;
                winningRarity = newRarity;
                isWinner = true;
            }
        }
        
        // Handle winner after if/else (single call point)
        if (isWinner) {
            _handleWinner(game.player, winningTokenId, winningRarity);
        }
    }

    /**
     * @dev Handle winner - transfer prize pool and start new season
     * @param winner The address of the winner
     * @param tokenId The token ID that reached the winner level
     * @param rarity The rarity level of the winning token
     */
    function _handleWinner(address winner, uint256 tokenId, uint256 rarity) internal {
        uint256 prizeAmount = prizePool;
        
        if (prizeAmount == 0) {
            revert FlipACoinGame__NoPrizePool();
        }
        
        // Reset prize pool before transfer
        prizePool = 0;
        
        // Transfer prize to winner
        (bool success, ) = payable(winner).call{value: prizeAmount}("");
        require(success, "Prize transfer failed");
        
        // Start new season
        uint256 newSeason = currentSeason + 1;
        startNewSeason(newSeason);
        
        emit WinnerFound(winner, tokenId, rarity, prizeAmount, newSeason);
    }

    /**
     * @dev Start a new season (internal function called when winner is found)
     * @param newSeason The new season number
     */
    function startNewSeason(uint256 newSeason) internal {
        SeasonConfig storage newSeasonConfig = seasons[newSeason];
        
        // Check if season is configured
        if (newSeasonConfig.ticketPrice == 0) {
            revert FlipACoinGame__SeasonNotConfigured();
        }
        
        // Mark current season as inactive (if needed for tracking)
        // Update to new season
        currentSeason = newSeason;
        
        // Activate the new season
        newSeasonConfig.isActive = true;
        newSeasonConfig.startTime = block.timestamp;
        
        emit SeasonStarted(
            newSeason,
            newSeasonConfig.ticketPrice,
            newSeasonConfig.winnerLevel,
            newSeasonConfig.ownerPercent
        );
    }

    /**
     * @dev Process a losing bet
     * @param game The game request
     * @param betIndex The index of the bet to process
     */
    function _processLoss(GameRequest storage game, uint256 betIndex) internal {
        uint256 tokenId = game.tokenIds[betIndex];
        
        if (tokenId > 0) {
            // Burn the NFT
            coinToken.burn(tokenId);
            emit NFTBurned(game.player, tokenId);
        }
        // If tokenId == 0, nothing to burn (no NFT was created)
    }

    /**
     * @dev Request randomness from VRF
     * @param numWords Number of random words to request
     * @return requestId The request ID
     */
    function _requestRandomness(uint32 numWords) internal returns (uint256) {
        return vrfCoordinator.requestRandomWords(
            keyHash,
            subscriptionId,
            requestConfirmations,
            callbackGasLimit,
            numWords
        );
    }


    /**
     * @dev Get player's game history (requestIds)
     * @param player The player address
     * @return requestIds Array of VRF request IDs
     */
    function getPlayerGames(address player) external view returns (uint256[] memory) {
        return playerGames[player];
    }

    /**
     * @dev Get player's game history with game details
     * @param player The player address
     * @return games Array of game request details
     */
    function getPlayerGameDetails(address player) external view returns (GameRequest[] memory) {
        uint256[] memory requestIds = playerGames[player];
        GameRequest[] memory games = new GameRequest[](requestIds.length);
        
        for (uint256 i = 0; i < requestIds.length; i++) {
            games[i] = gameRequests[requestIds[i]];
        }
        
        return games;
    }

    /**
     * @dev Get game details by game ID
     * @param gameId The game ID
     * @return game The game request details
     */
    function getGame(uint256 gameId) external view returns (GameRequest memory) {
        uint256 requestId = gameIdToRequestId[gameId];
        return gameRequests[requestId];
    }

    /**
     * @dev Get game details by request ID
     * @param requestId The VRF request ID
     * @return game The game request details
     */
    function getGameByRequestId(uint256 requestId) external view returns (GameRequest memory) {
        return gameRequests[requestId];
    }

    /**
     * @dev Get request ID by game ID
     * @param gameId The game ID
     * @return requestId The VRF request ID
     */
    function getRequestIdByGameId(uint256 gameId) external view returns (uint256) {
        return gameIdToRequestId[gameId];
    }

    /**
     * @dev Get game statistics
     * @return _totalGames Total number of games
     * @return _pendingGames Number of pending games
     * @return _completedGames Number of completed games
     */
    function getGameStats() external view returns (uint256 _totalGames, uint256 _pendingGames, uint256 _completedGames) {
        _totalGames = totalGames;
        _pendingGames = pendingGames;
        _completedGames = totalGames - pendingGames;
    }

    /**
     * @dev Pause the contract
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @dev Unpause the contract
     */
    function unpause() external onlyOwner {
        _unpause();
    }



    /**
     * @dev Required by IERC721Receiver
     */
    function onERC721Received(
        address,
        address,
        uint256,
        bytes calldata
    ) external pure override returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }

    /**
     * @dev Receive function to accept ETH
     */
    receive() external payable {}
}
