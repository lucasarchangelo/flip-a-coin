// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {DevOpsTools} from "foundry-devops/src/DevOpsTools.sol";
import "./HelperConfig.s.sol";
import "../src/FlipACoinGame.sol";
import "../src/CoinToken.sol";

/**
 * @title DeployFlipACoinGame
 * @dev Deployment script for the Flip A Coin Game contract
 * @notice This script deploys both the CoinToken NFT and FlipACoinGame contracts
 */
contract DeployFlipACoinGame is Script {
    HelperConfig public helperConfig;

    function run() public {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deploying contracts with the account:", deployer);
        console.log("Account balance:", deployer.balance);

        // Deploy HelperConfig to get network-specific configurations
        helperConfig = new HelperConfig();

        vm.startBroadcast(deployerPrivateKey);

        // Deploy CoinToken NFT contract
        console.log("Deploying CoinToken...");
        CoinToken coinToken = new CoinToken(deployer);
        console.log("CoinToken deployed at:", address(coinToken));

        // Deploy FlipACoinGame contract
        console.log("Deploying FlipACoinGame...");
        FlipACoinGame game = new FlipACoinGame(deployer, address(coinToken));
        console.log("FlipACoinGame deployed at:", address(game));

        // Grant necessary roles to the game contract
        console.log("Granting roles to FlipACoinGame...");
        coinToken.grantRole(coinToken.MINTER_ROLE(), address(game));
        coinToken.grantRole(coinToken.BURNER_ROLE(), address(game));
        coinToken.grantRole(coinToken.UPGRADER_ROLE(), address(game));
        console.log("Roles granted successfully");

        // Get network name and VRF configuration
        string memory network = vm.envOr("NETWORK", string("sepolia"));
        console.log("Network:", network);

        // Get VRF configuration from HelperConfig
        HelperConfig.VRFConfig memory config = helperConfig.getActiveNetworkConfig();
        if (config.vrfCoordinator != address(0)) {
            console.log("Configuring VRF for network:", network);
            console.log("VRF Coordinator:", config.vrfCoordinator);
            console.log("Key Hash:", vm.toString(config.keyHash));
            
            uint64 subscriptionId = config.subscriptionId;
            
            // If subscriptionId is 0, create a new subscription automatically
            if (subscriptionId == 0) {
                console.log("No subscription ID configured, creating new subscription...");
                
                // Get optional funding amount from environment variable (in wei, default 0)
                uint256 fundingAmount = vm.envOr("VRF_FUNDING_AMOUNT", uint256(0));
                
                // Create and setup subscription
                subscriptionId = helperConfig.createAndSetupSubscription(
                    config.vrfCoordinator,
                    address(game),
                    fundingAmount
                );
                
                console.log("New subscription created with ID:", subscriptionId);
                if (fundingAmount > 0) {
                    console.log("Subscription funded with", fundingAmount, "wei");
                } else {
                    console.log("Subscription not funded. Please fund manually using subscription ID:", subscriptionId);
                }
            } else {
                console.log("Using existing subscription ID:", subscriptionId);
            }
            
            // Configure VRF with the subscription ID
            game.configureVRF(
                config.vrfCoordinator,
                config.keyHash,
                config.callbackGasLimit,
                config.requestConfirmations,
                subscriptionId
            );
            console.log("VRF configured successfully with subscription ID:", subscriptionId);
        } else {
            console.log("No VRF configuration found for network:", network);
            console.log("Please configure VRF manually after deployment");
        }

        vm.stopBroadcast();

        console.log("Deployment completed successfully!");
        console.log("CoinToken address:", address(coinToken));
        console.log("FlipACoinGame address:", address(game));
        console.log("Deployment info saved to broadcast folder");
    }

    /**
     * @dev Deploy only the CoinToken contract
     */
    function deployCoinTokenOnly() public {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deploying CoinToken only with account:", deployer);
        
        vm.startBroadcast(deployerPrivateKey);
        
        CoinToken coinToken = new CoinToken(deployer);
        console.log("CoinToken deployed at:", address(coinToken));
        
        vm.stopBroadcast();
    }

    /**
     * @dev Deploy only the FlipACoinGame contract (requires existing CoinToken)
     * @notice Automatically retrieves the most recent CoinToken deployment from broadcast folder
     */
    function deployGameOnly() public {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        // Get the most recent CoinToken deployment from broadcast folder
        // This will revert if no deployment artifacts are found
        address coinTokenAddress = DevOpsTools.get_most_recent_deployment("CoinToken", block.chainid);
        
        console.log("Deploying FlipACoinGame only with account:", deployer);
        console.log("Using CoinToken at:", coinTokenAddress);
        
        vm.startBroadcast(deployerPrivateKey);
        
        FlipACoinGame game = new FlipACoinGame(deployer, coinTokenAddress);
        console.log("FlipACoinGame deployed at:", address(game));
        
        vm.stopBroadcast();
    }
}
