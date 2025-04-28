// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title DeployScript
 * @dev Script for deploying the BitcoinOddEvenBettingPool contract using Foundry's scripting framework.
 *      This script reads deployment parameters from environment variables, supports customization,
 *      and includes detailed logging for deployment and post-deployment steps.
 */
contract DeployScript is Script {
    function run() external {
        // Retrieve the deployer's private key from the environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        // Retrieve the USDT token contract address from the environment
        address usdtAddress = vm.envAddress("USDT_ADDRESS");
        // Retrieve the Vault contract address from the environment
        address vaultAddress = vm.envAddress("VAULT_ADDRESS");

        // Retrieve platform fee percentage (in basis points, e.g., 500 = 5.00%)
        uint256 feePercentage = vm.envUint("FEE_PERCENTAGE");
        if (feePercentage == 0) {
            feePercentage = 500; // Default to 5.00% if not set
        }

        // Retrieve referral reward percentage (in basis points, e.g., 200 = 2.00%)
        uint256 referralPercentage = vm.envUint("REFERRAL_PERCENTAGE");
        if (referralPercentage == 0) {
            referralPercentage = 200; // Default to 2.00% if not set
        }

        // Output deployment configuration for verification
        console.log("Deployment Configuration:");
        console.log("------------------------");
        console.log("USDT Address:", usdtAddress);
        console.log("Vault Address:", vaultAddress);
        console.log("Fee Percentage (basis points):", feePercentage);
        console.log("Referral Percentage (basis points):", referralPercentage);

        // Start broadcasting transactions using the deployer's private key
        vm.startBroadcast(deployerPrivateKey);

        // Deploy the upgradeable BitcoinOddEvenBettingPool contract implementation
        BitcoinOddEvenBettingPool pool = new BitcoinOddEvenBettingPool();

        // Get the deployer's address from the private key
        address deployer = vm.addr(deployerPrivateKey);

        // Initialize the contract with the required parameters
        // Parameters: owner, usdtToken, vault, platformFeePercentage, referralPercentage
        pool.initialize(deployer, usdtAddress, vaultAddress, feePercentage, referralPercentage);

        // Stop broadcasting transactions
        vm.stopBroadcast();

        // Output deployment results and next steps
        console.log("------------------------");
        console.log("Deployment Successful!");
        console.log("BitcoinOddEvenBettingPool deployed at:", address(pool));
        console.log("------------------------");
        console.log("Next steps:");
        console.log("1. Verify the contract on Etherscan/BSCScan/etc.");
        console.log("2. Check the initial contract state to ensure the first round was created correctly.");
        console.log("3. Monitor the first round to ensure betting functionality works as expected.");
        console.log("4. Set up admin accounts for round management (locking, submitting results, settling).");
    }
}
