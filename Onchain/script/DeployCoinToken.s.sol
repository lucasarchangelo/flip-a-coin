// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../src/CoinToken.sol";

/**
 * @title DeployCoinToken
 * @dev Deployment script for CoinToken contract
 */
contract DeployCoinToken is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deploying CoinToken with account:", deployer);
        console.log("Account balance:", deployer.balance);
        
        vm.startBroadcast(deployerPrivateKey);
        
        // Deploy with unlimited supply
        CoinToken coinToken = new CoinToken(deployer);
        
        vm.stopBroadcast();
        
        console.log("CoinToken deployed to:", address(coinToken));
        console.log("Admin:", deployer);
        console.log("Supply: Unlimited");
        console.log("Name:", coinToken.name());
        console.log("Symbol:", coinToken.symbol());
    }
}