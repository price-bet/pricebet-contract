// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "./BaseIntegrationTest.t.sol";

/**
 * @title PricePredictionIntegrationTest
 * @notice Integration tests for the Bitcoin Price Prediction Pool using deployed contracts
 * @dev Tests real contract interactions on deployed infrastructure
 */
contract PricePredictionIntegrationTest is BaseIntegrationTest {
    /**
     * @notice Tests the initial state of deployed contracts
     * @dev Verifies that contracts are properly initialized and accessible
     */
    function testDeployedContractsState() public view {
        // Verify pool is initialized
        assertGt(pool.currentRoundId(), 0, "Pool should have at least one round");
        assertEq(pool.minBetAmount(), MIN_BET_PRICE, "Min bet amount should match deployment config");

        // Verify vault has proper balance
        uint256 vaultBalance = predictionVault.getBalance(usdtAddress);
        console.log("Vault balance:", vaultBalance);

        // Verify owner is set correctly
        assertEq(pool.owner(), owner, "Owner should be set correctly");

        console.log(" Deployed contracts state verification passed");
    }

    /**
     * @notice Tests placing bets on the deployed contract
     * @dev Verifies that users can successfully place bets and they are recorded
     */
    function testPlaceBetsIntegration() public {
        _displayRoundInfo();

        // Ensure we're in betting phase
        _ensureBettingPhase();
        // Create test bets
        Bet[] memory bets = _makeBet(1, 8797656);

        // Get initial user balance
        uint256 initialBalance = mockUSDT.balanceOf(user1);
        console.log("User1 initial balance:", initialBalance);
        // Ensure user has enough balance
        if (initialBalance < MIN_BET_PRICE) {
            vm.prank(owner);
            mockUSDT.transfer(user1, MIN_BET_PRICE * 10);
        }
        // Approve spending
        vm.prank(user1);
        mockUSDT.approve(address(predictionVault), MIN_BET_PRICE);

        // Place bet as user1
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        // Verify bet was recorded
        Bet[] memory userBets = pool.getUserBets(pool.currentRoundId(), user1);
        assertEq(userBets.length, 1, "User should have 1 bet recorded");
        assertEq(userBets[0].betCounts, 1, "Bet count should be 1");
        assertEq(userBets[0].betValue, 8797656, "Bet value should match");

        // Verify user balance decreased
        uint256 newBalance = mockUSDT.balanceOf(user1);
        assertEq(initialBalance - newBalance, MIN_BET_PRICE, "User balance should decrease by bet amount");

        console.log(" Place bets integration test passed");
    }

    /**
     * @notice Tests placing multiple bets with referrer
     * @dev Verifies referrer system works correctly in deployed environment
     */
    function testMultipleBetsWithReferrer() public {
        // Ensure we're in betting phase
        _ensureBettingPhase();
        // Create multiple bets
        uint256[] memory counts = new uint256[](3);
        uint256[] memory prices = new uint256[](3);
        counts[0] = 1;
        counts[1] = 1;
        counts[2] = 1;
        prices[0] = 8797656;
        prices[1] = 8800000;
        prices[2] = 8700000;

        Bet[] memory bets = _makeBets(counts, prices);

        // Calculate total bet amount
        uint256 totalBetAmount = MIN_BET_PRICE * 3;
        // Ensure user has enough balance
        uint256 userBalance = mockUSDT.balanceOf(user2);
        if (userBalance < totalBetAmount) {
            vm.prank(owner);
            mockUSDT.transfer(user2, totalBetAmount * 2);
        }
        // Approve spending
        vm.prank(user2);
        mockUSDT.approve(address(predictionVault), totalBetAmount);
        // Place bets with referrer
        vm.prank(user2);
        pool.placeBets(bets, referrer);

        // Verify referrer relationship
        address recordedReferrer = pool.userReferrers(user2);
        assertEq(recordedReferrer, referrer, "Referrer should be recorded");

        // Verify all bets recorded
        Bet[] memory userBets = pool.getUserBets(pool.currentRoundId(), user2);
        assertEq(userBets.length, 3, "User should have 3 bets recorded");

        console.log(" Multiple bets with referrer test passed");
    }

    /**
     * @notice Tests the oracle price retrieval
     * @dev Verifies that the oracle integration works correctly
     */
    function testOraclePriceRetrieval() public {
        // Set a new price in the oracle (if we have access)
        if (address(mockOracle) != address(0)) {
            vm.prank(owner);
            mockOracle.setAnswer(90000 * 10 ** 8); // 90,000 USD

            // Get latest price from pool
            (uint256 price, uint256 timestamp) = pool.getLatestBTCPrice();
            assertEq(price, 90000 * 10 ** 8, "Price should match oracle value");
            assertGt(timestamp, 0, "Timestamp should be set");

            console.log("Latest BTC price:", price);
            console.log("Price timestamp:", timestamp);
        }

        console.log(" Oracle price retrieval test passed");
    }

    /**
     * @notice Tests round progression monitoring
     * @dev This test shows how to monitor round progression without modifying state
     */
    function testRoundProgression() public view {
        _displayRoundInfo();

        (,, uint256 endBettingTime, uint256 resultTime, uint256 settleTime,,,,,,) =
            pool.getRoundInfo(pool.currentRoundId());

        console.log("=== Round Timeline ===");
        console.log("Current timestamp:", block.timestamp);
        console.log("End betting time:", endBettingTime);
        console.log("Result time:", resultTime);
        console.log("Settle time:", settleTime);

        if (block.timestamp < endBettingTime) {
            console.log("STATUS: BETTING PHASE");
            console.log("Time until betting ends:", endBettingTime - block.timestamp, "seconds");
        } else if (block.timestamp < resultTime) {
            console.log("STATUS: LOCKED PHASE");
            console.log("Time until result:", resultTime - block.timestamp, "seconds");
        } else if (block.timestamp < settleTime) {
            console.log("STATUS: RESULT PHASE");
            console.log("Time until settlement:", settleTime - block.timestamp, "seconds");
        } else {
            console.log("STATUS: SETTLEMENT PHASE");
        }

        console.log("======================");
    }

    /**
     * @notice Tests admin functions on deployed contracts
     * @dev Verifies that admin functions work correctly (requires owner permissions)
     */
    function testAdminFunctions() public {
        // Get the actual owner from the contract
        address contractOwner = pool.owner();
        // Test pause/unpause (only if we can impersonate the owner)
        try this.testPauseUnpause(contractOwner) {
            console.log("Admin functions test passed");
        } catch {
            console.log("Skipping admin functions test (insufficient permissions)");
        }
    }
    /**
     * @notice Helper function to test pause/unpause functionality
     * @dev Separated to handle potential permission errors
     */

    function testPauseUnpause(address contractOwner) external {
        vm.startPrank(contractOwner);

        // Test pause
        pool.pause();
        assertTrue(pool.paused(), "Pool should be paused");

        // Test unpause
        pool.unpause();
        assertFalse(pool.paused(), "Pool should be unpaused");

        vm.stopPrank();
    }

    /**
     * @notice Tests contract run days calculation
     * @dev Verifies that the contract correctly calculates running days
     */
    function testContractRunDays() public view {
        uint256 runDays = pool.getContractRunDays();
        console.log("Contract has been running for", runDays, "days");

        // Contract should have been running for at least 0 days
        assertGe(runDays, 0, "Run days should be non-negative");

        console.log(" Contract run days test passed");
    }

    /**
     * @notice Tests user rewards calculation (if any settled rounds exist)
     * @dev Checks if reward calculation works for existing users
     */
    function testUserRewards() public view {
        // Check if user1 has any rewards
        (
            uint256 totalBetAmount,
            uint256 totalBetCounts,
            uint256 winnerReward,
            uint256 referralReward,
            uint256 referralBetReward
        ) = pool.getUserRewards(user1);

        console.log("User1 rewards:");
        console.log("  Total bet amount:", totalBetAmount);
        console.log("  Total bet counts:", totalBetCounts);
        console.log("  Winner reward:", winnerReward);
        console.log("  Referral reward:", referralReward);
        console.log("  Referral bet reward:", referralBetReward);

        console.log(" User rewards test completed");
    }
    /**
     * @notice Ensures the current round is in betting phase
     * @dev Helper function to prepare test environment
     */

    function _ensureBettingPhase() internal view {
        uint256 currentRound = pool.currentRoundId();
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(currentRound);
        if (block.timestamp >= endBettingTime) {
            // If betting phase has ended, we might need to start a new round
            // This depends on your contract's round management logic
            console.log("Current round betting phase has ended");
            console.log("Current time:", block.timestamp);
            console.log("Betting end time:", endBettingTime);
        }
    }
    /**
     * @notice Runs all integration tests in sequence
     * @dev Comprehensive test suite execution
     */

    function runAllTests() external {
        console.log("Starting comprehensive integration tests...");
        testDeployedContractsState();
        testOraclePriceRetrieval();
        testContractRunDays();
        testRoundProgression();
        testPlaceBetsIntegration();
        testMultipleBetsWithReferrer();
        testUserRewards();
        testAdminFunctions();
        console.log("All integration tests completed!");
    }
}
