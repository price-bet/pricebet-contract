// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import "../src/core/Vault.sol";
import "../test/mocks/MockUSDT.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title DeployScript
 * @notice Script for deploying MockUSDT, Vault, and BitcoinPricePredictionPool contracts with correct initialization order.
 */
contract DeployScript is Script {
    // Deployment parameters
    string public clientChainRPC;
    uint256 public clientChain;
    uint256 public deployerPrivateKey;
    address public usdtAddress;
    uint256 public initialPoolAmount;
    uint256 public minBetAmount;

    /**
     * @notice Reads environment variables and sets up deployment parameters.
     */
    function setup() public {
        clientChainRPC = vm.envString("TESTNET_RPC");
        clientChain = vm.createSelectFork(clientChainRPC);

        deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        // Read or set default values for initial pool amount and minimum bet amount
        initialPoolAmount = vm.envUint("INITIAL_POOL_AMOUNT");
        if (initialPoolAmount == 0) {
            initialPoolAmount = 2000 * 10 ** 6; // Default: 2000 USDT (6 decimals)
        }

        minBetAmount = vm.envUint("MIN_BET_AMOUNT");
        if (minBetAmount == 0) {
            minBetAmount = 1 * 10 ** 6; // Default: 1 USDT (6 decimals)
        }
    }

    /**
     * @notice Executes the deployment process with correct initialization sequence.
     */
    function run() external {
        setup();
        vm.selectFork(clientChain);

        // Output deployment configuration
        console.log("Deployment Configuration:");
        console.log("------------------------");
        console.log("Initial Pool Amount:", initialPoolAmount);
        console.log("Minimum Bet Amount:", minBetAmount);

        // Begin broadcasting transactions using the deployer's private key
        vm.startBroadcast(deployerPrivateKey);

        // 1. Deploy MockUSDT (6 decimals)
        MockUSDT mockUsdt = new MockUSDT("Mock USDT", "USDT", 6);
        usdtAddress = address(mockUsdt);

        // 2. Mint sufficient USDT tokens to the deployer
        address deployer = vm.addr(deployerPrivateKey);
        uint256 mintAmount = initialPoolAmount * 10000; // For ample test liquidity
        mockUsdt.mint(deployer, mintAmount);

        // 3. Deploy Vault (not initialized yet)
        Vault vault = new Vault();

        // 4. Deploy BitcoinPricePredictionPool
        BitcoinPricePredictionPool pool = new BitcoinPricePredictionPool();

        // 5. Initialize Pool contract with required parameters
        //    owner, vault address, USDT address, initial pool amount, minimum bet amount
        pool.initialize(deployer, address(vault), usdtAddress, initialPoolAmount, minBetAmount);

        // 6. Initialize Vault contract
        //    underlyingToken_ = usdtAddress, poolManager_ = address(pool)
        vault.initialize(usdtAddress, address(pool));

        // 7. Check deployer's USDT balance
        IERC20 usdt = IERC20(usdtAddress);
        uint256 deployerBalance = usdt.balanceOf(deployer);

        console.log("MockUSDT deployed at:", usdtAddress);
        console.log("Deployer USDT Balance:", deployerBalance);

        if (deployerBalance < initialPoolAmount) {
            console.log("WARNING: Deployer does not have enough USDT for initial pool funding!");
            console.log("Required:", initialPoolAmount);
            console.log("Available:", deployerBalance);
        } else {
            // 8. Approve pool contract to spend USDT if needed
            uint256 allowance = usdt.allowance(deployer, address(pool));
            if (allowance < initialPoolAmount) {
                console.log("Approving USDT transfer to the pool contract...");
                usdt.approve(address(pool), initialPoolAmount);
            }
            // Initial pool funding can be triggered by replenishPool or during the first round
        }

        // End broadcasting transactions
        vm.stopBroadcast();

        // Output deployed contract addresses and next steps
        console.log("------------------------");
        console.log("Deployment Successful!");
        console.log("Vault deployed at:", address(vault));
        console.log("BitcoinPricePredictionPool deployed at:", address(pool));
        console.log("------------------------");
        console.log("Next steps:");
        console.log("1. Verify contracts on block explorer.");
        console.log("2. Call replenishPool() if initial funding wasn't completed.");
        console.log("3. Monitor the first round to ensure it starts correctly.");
    }
}
