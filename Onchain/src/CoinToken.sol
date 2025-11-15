// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/token/ERC721/extensions/ERC721Burnable.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

/**
 * @title CoinToken
 * @dev ERC-721 token representing coins in the Flip A Coin game
 * @notice This contract implements a mintable, burnable NFT with auto-incrementing token IDs
 */
contract CoinToken is
    ERC721,
    ERC721Burnable,
    AccessControl,
    Pausable,
    ReentrancyGuard
{
    /// @dev Constants
    uint256 public constant MIN_RARITY = 1;
    uint256 public constant RARITY_INCREMENT = 1;
    uint256 public constant STARTING_TOKEN_ID = 1;
    uint256 public constant MAX_BATCH_SIZE = 100;

    /// @dev Access Control Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant BURNER_ROLE = keccak256("BURNER_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");

    /// @dev Counter for auto-incrementing token IDs
    uint256 private _nextTokenId;

    /// @dev Base URI for token metadata
    string private _baseTokenURI;

    /// @dev Mapping to track token rarity levels
    mapping(uint256 => uint256) public tokenRarity;

    /// @dev Mapping to track token seasons
    mapping(uint256 => uint256) public tokenSeason;

    /// @dev Events
    event TokenMinted(
        address indexed to,
        uint256 indexed tokenId,
        uint256 rarity,
        uint256 season
    );
    event TokenBurned(uint256 indexed tokenId);
    event TokenUpgraded(uint256 indexed tokenId, uint256 newRarity);
    event BaseURIUpdated(string newBaseURI);

    /// @dev Custom errors
    error CoinToken__TokenNotExists();
    error CoinToken__BatchSizeExceeded();

    /**
     * @dev Constructor initializes the CoinToken contract
     * @param initialAdmin The address that will have admin privileges
     */
    constructor(
        address initialAdmin
    ) ERC721("Coin Token", "COIN") {
        _nextTokenId = STARTING_TOKEN_ID;
        
        // Grant admin role to initial admin
        _grantRole(ADMIN_ROLE, initialAdmin);
        
        // Admin can grant/revoke all other roles
        _setRoleAdmin(MINTER_ROLE, ADMIN_ROLE);
        _setRoleAdmin(BURNER_ROLE, ADMIN_ROLE);
        _setRoleAdmin(UPGRADER_ROLE, ADMIN_ROLE);
    }

    /**
     * @dev Mints a new token to the specified address with rarity 1
     * @param to The address to mint the token to
     * @param season The season number for this token
     * @return tokenId The ID of the newly minted token
     */
    function mint(
        address to,
        uint256 season
    ) external onlyRole(MINTER_ROLE) whenNotPaused nonReentrant returns (uint256) {
        uint256 tokenId = _nextTokenId++;
        tokenRarity[tokenId] = MIN_RARITY; // Always start with rarity 1
        tokenSeason[tokenId] = season; // Set season from parameter

        _safeMint(to, tokenId);

        emit TokenMinted(to, tokenId, MIN_RARITY, season);

        return tokenId;
    }

    /**
     * @dev Mints multiple tokens to the specified address, all with rarity 1
     * @param to The address to mint the tokens to
     * @param amount Number of tokens to mint
     * @param season The season number for these tokens
     * @return tokenIds Array of IDs of the newly minted tokens
     */
    function mintBatch(
        address to,
        uint256 amount,
        uint256 season
    ) external onlyRole(MINTER_ROLE) whenNotPaused nonReentrant returns (uint256[] memory) {
        uint256[] memory tokenIds = new uint256[](amount);

        for (uint256 i = 0; i < amount; i++) {
            uint256 tokenId = _nextTokenId++;
            tokenRarity[tokenId] = MIN_RARITY; // Always start with rarity 1
            tokenSeason[tokenId] = season; // Set season from parameter
            tokenIds[i] = tokenId;

            _safeMint(to, tokenId);

            emit TokenMinted(to, tokenId, MIN_RARITY, season);
        }

        return tokenIds;
    }

    /**
     * @dev Upgrades the rarity of an existing token by incrementing by 1
     * @param tokenId The ID of the token to upgrade
     */
    function upgradeToken(uint256 tokenId) external onlyRole(UPGRADER_ROLE) whenNotPaused {
        if (_ownerOf(tokenId) == address(0)) {
            revert CoinToken__TokenNotExists();
        }

        uint256 currentRarity = tokenRarity[tokenId];
        uint256 newRarity = currentRarity + RARITY_INCREMENT;

        tokenRarity[tokenId] = newRarity;

        emit TokenUpgraded(tokenId, newRarity);
    }

    // Update the upgradeTokenBatch function to include validation
    function upgradeTokenBatch(
        uint256[] calldata tokenIds
    ) external onlyRole(UPGRADER_ROLE) whenNotPaused nonReentrant {
        if (tokenIds.length > MAX_BATCH_SIZE) {
            revert CoinToken__BatchSizeExceeded();
        }

        for (uint256 i = 0; i < tokenIds.length; i++) {
            uint256 tokenId = tokenIds[i];

            if (_ownerOf(tokenId) == address(0)) {
                revert CoinToken__TokenNotExists();
            }

            uint256 currentRarity = tokenRarity[tokenId];
            uint256 newRarity = currentRarity + RARITY_INCREMENT;

            tokenRarity[tokenId] = newRarity;

            emit TokenUpgraded(tokenId, newRarity);
        }
    }

    /**
     * @dev Burns a token (overrides ERC721Burnable to emit custom event)
     * @param tokenId The ID of the token to burn
     */
    function burn(uint256 tokenId) public override {
        // Allow token owner to burn their own token OR someone with BURNER_ROLE
        require(
            _isAuthorized(_ownerOf(tokenId), _msgSender(), tokenId) || 
            hasRole(BURNER_ROLE, _msgSender()),
            "CoinToken: caller is not token owner or authorized burner"
        );
        
        super.burn(tokenId);
        delete tokenRarity[tokenId];
        delete tokenSeason[tokenId];
        emit TokenBurned(tokenId);
    }

    /**
     * @dev Sets the base URI for token metadata
     * @param baseURI The new base URI
     */
    function setBaseURI(string calldata baseURI) external onlyRole(ADMIN_ROLE) {
        _baseTokenURI = baseURI;
        emit BaseURIUpdated(baseURI);
    }

    /**
     * @dev Pauses the contract
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @dev Unpauses the contract
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    /**
     * @dev Returns the base URI for token metadata
     * @return The base URI string
     */
    function _baseURI() internal view override returns (string memory) {
        return _baseTokenURI;
    }

    /**
     * @dev Returns the current token ID counter
     * @return The next token ID that will be minted
     */
    function getCurrentTokenId() external view returns (uint256) {
        return _nextTokenId;
    }

    /**
     * @dev Returns the total number of tokens minted
     * @return The total supply
     */
    function totalSupply() external view returns (uint256) {
        return _nextTokenId - STARTING_TOKEN_ID;
    }

    /**
     * @dev Returns the rarity of a specific token
     * @param tokenId The ID of the token
     * @return The rarity level of the token
     */
    function getTokenRarity(uint256 tokenId) external view returns (uint256) {
        if (_ownerOf(tokenId) == address(0)) {
            revert CoinToken__TokenNotExists();
        }
        return tokenRarity[tokenId];
    }

    /**
     * @dev Returns the season of a specific token
     * @param tokenId The ID of the token
     * @return The season number of the token
     */
    function getTokenSeason(uint256 tokenId) external view returns (uint256) {
        if (_ownerOf(tokenId) == address(0)) {
            revert CoinToken__TokenNotExists();
        }
        return tokenSeason[tokenId];
    }

    /**
     * @dev Returns the token URI for a given token ID
     * @param tokenId The ID of the token
     * @return The token URI string
     */
    function tokenURI(
        uint256 tokenId
    ) public view override returns (string memory) {
        _requireOwned(tokenId);

        string memory baseURI = _baseURI();
        return
            bytes(baseURI).length > 0
                ? string(abi.encodePacked(baseURI, Strings.toString(tokenId)))
                : "";
    }

    /**
     * @dev See {IERC165-supportsInterface}
     */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

}
