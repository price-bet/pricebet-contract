// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract DeployScript is Script {
    function run() external {
        // Get configuration from environment variables
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address usdtAddress = vm.envAddress("USDT_ADDRESS");

        // Allow customization of these parameters via environment variables, with defaults if not set
        uint256 feePercentage = vm.envUint("FEE_PERCENTAGE");
        if (feePercentage == 0) {
            feePercentage = 500; // Default: 5.00%
        }

        uint256 referralPercentage = vm.envUint("REFERRAL_PERCENTAGE");
        if (referralPercentage == 0) {
            referralPercentage = 200; // Default: 2.00%
        }

        console.log("Deployment Configuration:");
        console.log("------------------------");
        console.log("USDT Address:", usdtAddress);

        console.log("Fee Percentage:", feePercentage / 100);
        console.log("Referral Percentage:", referralPercentage / 100);

        vm.startBroadcast(deployerPrivateKey);

        // Deploy the upgradeable contract implementation
        BitcoinOddEvenBettingPool pool = new BitcoinOddEvenBettingPool();

        // Get deployer address
        address deployer = vm.addr(deployerPrivateKey);

        // Initialize the contract with deployer as owner
        pool.initialize(deployer, usdtAddress, feePercentage, referralPercentage);

        vm.stopBroadcast();

        console.log("------------------------");
        console.log("Deployment Successful!");
        console.log("OddEvenBettingPool deployed at:", address(pool));
        console.log("------------------------");
        console.log("Next steps:");
        console.log("1. Verify contract on Etherscan/BSCScan/etc.");
        console.log("2. Check initial contract state to ensure the first round was created correctly");
        console.log("3. Monitor the first round to ensure betting functionality works as expected");
        console.log("4. Set up admin accounts to manage round states (locking, submitting results, settling)");
    }
}
