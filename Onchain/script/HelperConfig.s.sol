// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../src/interfaces/IVRFCoordinatorV2.sol";

/**
 * @title HelperConfig
 * @dev Configuration helper for network-specific VRF settings
 * @notice Centralizes all VRF configurations for different networks
 */
contract HelperConfig is Script {
    /// @dev Network-specific VRF configurations
    struct VRFConfig {
        address vrfCoordinator;
        bytes32 keyHash;
        uint32 callbackGasLimit;
        uint16 requestConfirmations;
        uint64 subscriptionId;
    }

    /// @dev VRF configurations for different networks
    mapping(string => VRFConfig) public vrfConfigs;

    /// @dev Active network configuration
    VRFConfig public activeNetworkConfig;

    constructor() {
        _setupVRFConfigs();
        _setActiveNetworkConfig();
    }

    /**
     * @dev Initialize VRF configurations for all supported networks
     */
    function _setupVRFConfigs() internal {
        // Sepolia testnet configuration
        vrfConfigs["sepolia"] = VRFConfig({
            vrfCoordinator: 0x8103B0A8A00be2DDC778e6e7eaa21791Cd364625,
            keyHash: 0x474e34a077df58807dbe9c96d3c009b23b3c6d0cce433e59bbf5b34f823bc56c,
            callbackGasLimit: 100000,
            requestConfirmations: 3,
            subscriptionId: 0 
        });

        // Mumbai testnet configuration
        vrfConfigs["mumbai"] = VRFConfig({
            vrfCoordinator: 0x7a1BaC17Ccc5b313516C5E16fb24f7659aA5ebed,
            keyHash: 0x4b09e658ed251bcafeebbc69400383d49f344ace09b9576fe248bb02c003fe9f,
            callbackGasLimit: 100000,
            requestConfirmations: 3,
            subscriptionId: 0 
        });

        // Mainnet configuration
        vrfConfigs["mainnet"] = VRFConfig({
            vrfCoordinator: 0x271682DEB8C4E0901D1a1550aD2e64D568E69909,
            keyHash: 0x8af398995b04c28e9951adb9721ef74c74f93e6a478f39e7e0777be13527e7ef,
            callbackGasLimit: 100000,
            requestConfirmations: 3,
            subscriptionId: 0 
        });

        // Polygon mainnet configuration
        vrfConfigs["polygon"] = VRFConfig({
            vrfCoordinator: 0xAE975071Be8F8eE67addBC1A82488F1C24858067,
            keyHash: 0xcc294a196eeeb44da2888d17c0625cc88d70d9760a69d58d853ba6581a9ab0cd,
            callbackGasLimit: 100000,
            requestConfirmations: 3,
            subscriptionId: 0 
        });
    }

    /**
     * @dev Set the active network configuration based on NETWORK environment variable
     */
    function _setActiveNetworkConfig() internal {
        string memory network = vm.envOr("NETWORK", string("sepolia"));
        activeNetworkConfig = vrfConfigs[network];
        
        if (activeNetworkConfig.vrfCoordinator == address(0)) {
            console.log("Warning: No VRF configuration found for network:", network);
            console.log("Using default empty configuration");
        }
    }

    /**
     * @dev Get VRF configuration for a specific network
     * @param network The network name
     * @return config The VRF configuration for the network
     */
    function getVRFConfig(string memory network) public view returns (VRFConfig memory) {
        return vrfConfigs[network];
    }

    /**
     * @dev Get the active network VRF configuration
     * @return config The active VRF configuration
     */
    function getActiveNetworkConfig() public view returns (VRFConfig memory) {
        return activeNetworkConfig;
    }

    /**
     * @dev Create and setup a VRF subscription with native token funding
     * @param vrfCoordinatorAddress The VRF coordinator contract address
     * @param consumerAddress The consumer contract address to add to the subscription
     * @param fundingAmount The amount of native tokens to fund the subscription (in wei, 0 to skip funding)
     * @return subId The created subscription ID
     */
    function createAndSetupSubscription(
        address vrfCoordinatorAddress,
        address consumerAddress,
        uint256 fundingAmount
    ) public returns (uint64 subId) {
        if (vrfCoordinatorAddress == address(0)) {
            revert("HelperConfig: Invalid VRF coordinator address");
        }

        IVRFCoordinatorV2 vrfCoordinator = IVRFCoordinatorV2(vrfCoordinatorAddress);

        // Create subscription
        console.log("Creating VRF subscription...");
        subId = vrfCoordinator.createSubscription();
        console.log("VRF subscription created with ID:", subId);

        // Fund subscription if amount is provided
        // For VRF V2.5, native tokens are sent directly to the coordinator
        // The coordinator's receive() function handles the funding
        if (fundingAmount > 0) {
            console.log("Funding subscription with", fundingAmount, "wei");
            // Send native tokens directly to the coordinator
            // The coordinator will handle the funding internally
            (bool success, ) = payable(vrfCoordinatorAddress).call{value: fundingAmount}("");
            if (!success) {
                console.log("Warning: Failed to fund subscription. Please fund manually using subscription ID:", subId);
            } else {
                console.log("Subscription funded successfully");
            }
        } else {
            console.log("Skipping subscription funding (amount is 0)");
            console.log("Please fund the subscription manually later using subscription ID:", subId);
        }

        // Add consumer
        if (consumerAddress != address(0)) {
            console.log("Adding consumer:", consumerAddress);
            vrfCoordinator.addConsumer(subId, consumerAddress);
            console.log("Consumer added successfully");
        }

        return subId;
    }
}

