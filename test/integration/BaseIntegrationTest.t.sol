// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "forge-std/StdJson.sol";
import "src/core/Vault.sol";
import "src/core/BitcoinPricePredictionPool.sol";
import "src/core/BitcoinOddEvenBettingPool.sol";
import "src/storage/BitcoinPricePredictionPoolStorage.sol";
import {CommonStorage} from "src/storage/CommonStorage.sol";
import "test/mocks/MockUSDT.sol";
import "test/mocks/MockOracle.sol";

/**
 * @title BaseIntegrationTest
 * @notice Base class for integration tests that use deployed contracts
 * @dev Loads contract addresses from deployment JSON and provides common test utilities
 */
abstract contract BaseIntegrationTest is CommonStorage, Test {
    using stdJson for string;

    // Deployed contract instances
    BitcoinPricePredictionPool public pool;
    BitcoinOddEvenBettingPool public oddEvenPool;
    Vault public predictionVault;
    Vault public oddEvenVault;
    MockUSDT public mockUSDT;
    MockOracle public mockOracle;

    // Contract addresses from deployment
    address public poolAddress;
    address public oddEvenPoolAddress;
    address public predictionVaultAddress;
    address public oddEvenVaultAddress;
    address public usdtAddress;
    address public btcPriceFeedAddress;
    address public automationRegistryAddress;

    // Test accounts (using Anvil default accounts)
    address public owner;
    address public deployer;
    address public user1 = address(0x70997970C51812dc3A010C7d01b50e0d17dc79C8);
    address public user2 = address(0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC);
    address public user3 = address(0x90F79bf6EB2c4f870365E785982E1f101E93b906);
    address public referrer = address(0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65);

    // Test constants
    uint256 public constant MIN_BET_PRICE = 1 * 10 ** 6; // 1 USDT
    uint256 public constant MIN_BET_ODDEVEN = 5 * 10 ** 6; // 5 USDT
    uint256 public constant TEST_AMOUNT = 1000 * 10 ** 6; // 1000 USDT for testing
    uint256 public constant INITIAL_POOL = 2000 * 10 ** 6; // 2000 USDT initial pool amount

    /**
     * @notice Loads deployment configuration from JSON file
     * @dev Reads contract addresses from the deployment JSON output
     */
    function loadDeploymentConfig() internal {
        string memory root = vm.projectRoot();
        string memory path = string.concat(root, "/script/deployments/deployedContracts.json");

        try vm.readFile(path) returns (string memory json) {
            // Load price prediction pool addresses
            poolAddress = json.readAddress(".pricePrediction.pool");
            predictionVaultAddress = json.readAddress(".pricePrediction.vault");
            usdtAddress = json.readAddress(".pricePrediction.usdt");
            btcPriceFeedAddress = json.readAddress(".pricePrediction.btcPriceFeed");
            automationRegistryAddress = json.readAddress(".pricePrediction.automationRegistry");

            // Load odd-even pool addresses
            oddEvenPoolAddress = json.readAddress(".oddEven.pool");
            oddEvenVaultAddress = json.readAddress(".oddEven.vault");

            console.log("Loaded deployment config from JSON");
        } catch {
            // Fallback: try to read from environment variables
            poolAddress = vm.envAddress("POOL_ADDRESS");
            predictionVaultAddress = vm.envAddress("PREDICTION_VAULT_ADDRESS");
            oddEvenPoolAddress = vm.envAddress("ODDEVEN_POOL_ADDRESS");
            oddEvenVaultAddress = vm.envAddress("ODDEVEN_VAULT_ADDRESS");
            usdtAddress = vm.envAddress("USDT_ADDRESS");
            btcPriceFeedAddress = vm.envAddress("BTC_PRICE_FEED_ADDRESS");
            automationRegistryAddress = vm.envAddress("AUTOMATION_REGISTRY_ADDRESS");

            console.log("Loaded deployment config from environment variables");
        }
    }

    /**
     * @notice Initializes contract instances from loaded addresses
     * @dev Creates contract instances and validates they are properly deployed
     */
    function initializeContracts() internal {
        require(poolAddress != address(0), "Pool address not loaded");
        require(usdtAddress != address(0), "USDT address not loaded");

        // Initialize contract instances
        pool = BitcoinPricePredictionPool(poolAddress);
        predictionVault = Vault(predictionVaultAddress);
        mockUSDT = MockUSDT(usdtAddress);

        if (oddEvenPoolAddress != address(0)) {
            oddEvenPool = BitcoinOddEvenBettingPool(oddEvenPoolAddress);
            oddEvenVault = Vault(oddEvenVaultAddress);
        }

        if (btcPriceFeedAddress != address(0)) {
            mockOracle = MockOracle(btcPriceFeedAddress);
        }

        // Get owner from the pool contract
        owner = pool.owner();

        console.log("Contract instances initialized");
        console.log("Pool owner:", owner);
        console.log("Current round ID:", pool.currentRoundId());
    }

    /**
     * @notice Sets up initial pool funding for price prediction pool
     * @dev Uses replenishPool method to inject initial liquidity
     */
    function setupInitialPoolFunding() internal {
        console.log("Setting up initial pool funding...");
        console.log("Initial pool amount:", INITIAL_POOL);
        vm.startPrank(owner);
        // Mint initial pool amount to owner
        mockUSDT.mint(owner, INITIAL_POOL);
        console.log("Minted USDT to owner:", INITIAL_POOL);
        // Approve vault to spend tokens for replenishPool
        mockUSDT.approve(address(predictionVault), INITIAL_POOL);
        console.log("Approved vault to spend:", INITIAL_POOL);
        // Get vault balance before replenish
        uint256 vaultBalanceBefore = mockUSDT.balanceOf(address(predictionVault));
        console.log("Vault balance before replenish:", vaultBalanceBefore);
        // Call replenishPool to add initial liquidity
        pool.replenishPool(INITIAL_POOL);
        console.log("Called pool.replenishPool with amount:", INITIAL_POOL);
        vm.stopPrank();
        // Verify the funding
        uint256 vaultBalanceAfter = mockUSDT.balanceOf(address(predictionVault));
        console.log("Vault balance after replenish:", vaultBalanceAfter);
        require(vaultBalanceAfter >= vaultBalanceBefore + INITIAL_POOL, "Pool replenishment failed");
        console.log("Initial pool funding completed successfully");
    }
    /**
     * @notice Sets up test accounts with USDT tokens and approvals
     * @dev Mints test tokens and sets up necessary approvals for testing
     */

    function setupTestAccounts() internal {
        address[4] memory testAccounts = [user1, user2, user3, referrer];

        // Use owner to mint tokens (assuming owner has minting rights)
        vm.startPrank(owner);

        for (uint256 i = 0; i < testAccounts.length; i++) {
            address account = testAccounts[i];

            // Mint test USDT
            mockUSDT.mint(account, TEST_AMOUNT);

            // Setup approvals for the account
            vm.stopPrank();
            vm.startPrank(account);

            // Approve prediction vault
            mockUSDT.approve(address(predictionVault), type(uint256).max);

            // Approve odd-even vault if exists
            if (address(oddEvenVault) != address(0)) {
                mockUSDT.approve(address(oddEvenVault), type(uint256).max);
            }

            vm.stopPrank();
            vm.startPrank(owner);
        }

        vm.stopPrank();
        console.log("Test accounts setup completed");
    }

    /**
     * @notice Base setup function called before each test
     * @dev Loads deployment config, initializes contracts, sets up funding and test accounts
     */
    function setUp() public virtual {
        loadDeploymentConfig();
        initializeContracts();
        setupInitialPoolFunding(); // Only for price prediction pool
        setupTestAccounts();
        // Display final setup status
        _displaySetupStatus();
    }
    /**
     * @notice Displays setup status and balances
     * @dev Useful for verifying the setup is correct
     */

    function _displaySetupStatus() internal view {
        console.log("=== Setup Status ===");
        console.log("Prediction Vault Balance:", mockUSDT.balanceOf(address(predictionVault)));
        if (address(oddEvenVault) != address(0)) {
            console.log("Odd-Even Vault Balance:", mockUSDT.balanceOf(address(oddEvenVault)));
        }
        console.log("User1 Balance:", mockUSDT.balanceOf(user1));
        console.log("User2 Balance:", mockUSDT.balanceOf(user2));
        console.log("User3 Balance:", mockUSDT.balanceOf(user3));
        console.log("Referrer Balance:", mockUSDT.balanceOf(referrer));
        console.log("Owner Balance:", mockUSDT.balanceOf(owner));
        console.log("===================");
    }
    /**
     * @notice Helper function to add more liquidity to price prediction pool during testing
     * @param amount Amount of USDT to add to the pool
     */

    function _replenishPool(uint256 amount) internal {
        console.log("Replenishing pool with amount:", amount);
        vm.startPrank(owner);
        mockUSDT.mint(owner, amount);
        mockUSDT.approve(address(predictionVault), amount);
        uint256 vaultBalanceBefore = mockUSDT.balanceOf(address(predictionVault));
        pool.replenishPool(amount);
        uint256 vaultBalanceAfter = mockUSDT.balanceOf(address(predictionVault));
        console.log("Pool replenished. Vault balance increased by:", vaultBalanceAfter - vaultBalanceBefore);
        vm.stopPrank();
    }
    /**
     * @notice Helper function to check pool liquidity status
     * @return vaultBalance Current vault balance
     * @return poolLiquidity Pool's available liquidity (if method exists)
     */

    function _checkPoolLiquidity() internal view returns (uint256 vaultBalance, uint256 poolLiquidity) {
        vaultBalance = mockUSDT.balanceOf(address(predictionVault));
        try pool.currentInitialPoolAmount() returns (uint256 liquidity) {
            poolLiquidity = liquidity;
        } catch {
            poolLiquidity = vaultBalance; // Fallback to vault balance
        }
        console.log("Vault Balance:", vaultBalance);
        console.log("Available Pool Liquidity:", poolLiquidity);
    }

    /**
     * @notice Helper function to create a single bet
     * @param betCounts Number of bets
     * @param betValue Predicted price value
     * @return bets Array containing the single bet
     */
    function _makeBet(uint256 betCounts, uint256 betValue) internal pure returns (Bet[] memory) {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: betCounts, betValue: betValue});
        return bets;
    }

    /**
     * @notice Helper function to create multiple bets
     * @param betCounts Array of bet counts
     * @param betValues Array of bet values
     * @return bets Array of Bet structs
     */
    function _makeBets(uint256[] memory betCounts, uint256[] memory betValues) internal pure returns (Bet[] memory) {
        require(betCounts.length == betValues.length, "Length mismatch");
        Bet[] memory bets = new Bet[](betCounts.length);
        for (uint256 i = 0; i < betCounts.length; i++) {
            bets[i] = Bet({betCounts: betCounts[i], betValue: betValues[i]});
        }
        return bets;
    }

    /**
     * @notice Advances time to trigger round state changes
     * @dev Note: This only works in test environment, not on real networks
     * @param timeToAdd Seconds to add to current timestamp
     */
    function _advanceTime(uint256 timeToAdd) internal {
        vm.warp(block.timestamp + timeToAdd);
    }

    /**
     * @notice Waits for a specific round state in real network
     * @dev Provides information about when the state change will occur
     * @param targetTime The timestamp when the state change should occur
     */
    function _waitForTime(uint256 targetTime) internal view {
        if (block.timestamp < targetTime) {
            uint256 waitTime = targetTime - block.timestamp;
            console.log("Need to wait", waitTime, "seconds for state change");
            console.log("Current time:", block.timestamp);
            console.log("Target time:", targetTime);
        }
    }

    /**
     * @notice Displays current round information
     * @dev Useful for debugging and monitoring test progress
     */
    function _displayRoundInfo() internal view {
        (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint256 settleTime,
            uint256 resultBtcPrice,
            uint256 totalBetCounts,
            uint256 winnerTotalCounts,
            uint8 status,
            bool isLastRound,
            bool isClosestMode
        ) = pool.getRoundInfo(pool.currentRoundId());

        console.log("=== Round Info ===");
        console.log("Round ID:", id);
        console.log("Start Time:", startTime);
        console.log("End Betting Time:", endBettingTime);
        console.log("Result Time:", resultTime);
        console.log("Settle Time:", settleTime);
        console.log("Result BTC Price:", resultBtcPrice);
        console.log("Total Bet Counts:", totalBetCounts);
        console.log("Winner Total Counts:", winnerTotalCounts);
        console.log("Status:", status);
        console.log("Is Last Round:", isLastRound);
        console.log("Is Closest Mode:", isClosestMode);
        console.log("Current Timestamp:", block.timestamp);
        console.log("==================");
    }
}
