// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import "../src/core/Vault.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title DeployScript
 * @notice Script for deploying Vault and BitcoinPricePredictionPool contracts with configurable parameters.
 */
contract DeployScript is Script {
    function run() external {
        // Read deployer private key and USDT address from environment variables
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address usdtAddress = vm.envAddress("USDT_ADDRESS");

        // Read or set default values for initial pool amount and minimum bet amount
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

        // Begin broadcasting transactions using the deployer's private key
        vm.startBroadcast(deployerPrivateKey);

        // 1. Deploy the Vault contract
        Vault vault = new Vault();

        // 2. Deploy the BitcoinPricePredictionPool contract (implementation)
        BitcoinPricePredictionPool pool = new BitcoinPricePredictionPool();

        // 3. Get the deployer address from the private key
        address deployer = vm.addr(deployerPrivateKey);

        // 4. Initialize the pool contract with all required parameters
        //    Parameters: owner, vault address, USDT address, initial pool amount, minimum bet amount
        pool.initialize(deployer, address(vault), usdtAddress, initialPoolAmount, minBetAmount);

        // 5. Check deployer's USDT balance to ensure sufficient funds for pool initialization
        IERC20 usdt = IERC20(usdtAddress);
        uint256 deployerBalance = usdt.balanceOf(deployer);

        console.log("Deployer USDT Balance:", deployerBalance);

        if (deployerBalance < initialPoolAmount) {
            console.log("WARNING: Deployer does not have enough USDT for initial pool funding!");
            console.log("Required:", initialPoolAmount);
            console.log("Available:", deployerBalance);
        } else {
            // 6. Check if the pool contract is already authorized to use USDT
            uint256 allowance = usdt.allowance(deployer, address(pool));

            if (allowance < initialPoolAmount) {
                console.log("Approving USDT transfer to the pool contract...");
                usdt.approve(address(pool), initialPoolAmount);
            }

            // The initial pool funding will happen when the first round starts
            // or can be done manually with replenishPool
        }

        // End broadcasting transactions
        vm.stopBroadcast();

        console.log("------------------------");
        console.log("Deployment Successful!");
        console.log("Vault deployed at:", address(vault));
        console.log("BitcoinPricePredictionPool deployed at:", address(pool));
        console.log("------------------------");
        console.log("Next steps:");
        console.log("1. Verify contracts on Etherscan/BSCScan/etc.");
        console.log("2. Call replenishPool() if initial funding wasn't completed.");
        console.log("3. Monitor the first round to ensure it starts correctly.");
    }
}
