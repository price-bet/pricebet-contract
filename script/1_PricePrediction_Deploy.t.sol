// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract DeployScript is Script {
    function run() external {
        // Get configuration from environment variables
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address usdtAddress = vm.envAddress("USDT_ADDRESS");

        // Allow customization of these parameters via environment variables, with defaults if not set
        uint256 initialPoolAmount = vm.envUint("INITIAL_POOL_AMOUNT");
        if (initialPoolAmount == 0) {
            initialPoolAmount = 2000 * 10 ** 6; // Default: 2000 USDT (6 decimals)
        }

        uint256 minBetAmount = vm.envUint("MIN_BET_AMOUNT");
        if (minBetAmount == 0) {
            minBetAmount = 1 * 10 ** 6; // Default: 1 USDT (6 decimals)
        }

        console.log("Deployment Configuration:");
        console.log("------------------------");
        console.log("USDT Address:", usdtAddress);
        console.log("Initial Pool Amount:", initialPoolAmount);
        console.log("Minimum Bet Amount:", minBetAmount);

        vm.startBroadcast(deployerPrivateKey);

        // Deploy the upgradeable contract implementation
        BitcoinPricePredictionPool pool = new BitcoinPricePredictionPool();

        // Get deployer address
        address deployer = vm.addr(deployerPrivateKey);

        // Initialize the contract with deployer as owner
        pool.initialize(deployer, usdtAddress, initialPoolAmount, minBetAmount);

        // Check if deployer has sufficient USDT balance to initialize the pool
        IERC20 usdt = IERC20(usdtAddress);
        uint256 deployerBalance = usdt.balanceOf(deployer);

        console.log("Deployer USDT Balance:", deployerBalance);

        if (deployerBalance < initialPoolAmount) {
            console.log("WARNING: Deployer does not have enough USDT for initial pool funding!");
            console.log("Required:", initialPoolAmount);
            console.log("Available:", deployerBalance);
        } else {
            // Check if the pool contract is already authorized to use USDT
            uint256 allowance = usdt.allowance(deployer, address(pool));

            if (allowance < initialPoolAmount) {
                console.log("Approving USDT transfer to the pool contract...");
                usdt.approve(address(pool), initialPoolAmount);
            }

            // The initial pool funding will happen when the first round starts
            // or can be done manually with replenishPool
        }

        vm.stopBroadcast();

        console.log("------------------------");
        console.log("Deployment Successful!");
        console.log("BitcoinPricePredictionPool deployed at:", address(pool));
        console.log("------------------------");
        console.log("Next steps:");
        console.log("1. Verify contract on Etherscan/BSCScan/etc.");
        console.log("2. Call replenishPool() if initial funding wasn't completed.");
        console.log("3. Monitor the first round to ensure it starts correctly.");
    }
}
