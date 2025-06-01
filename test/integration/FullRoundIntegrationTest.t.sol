// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./BaseIntegrationTest.t.sol";

/**
 * @title FullRoundIntegrationTest
 * @notice Integration test for complete round lifecycle
 * @dev Tests the full betting, locking, settlement, and claiming process
 */
contract FullRoundIntegrationTest is BaseIntegrationTest {
    /**
     * @notice Tests a complete round from betting to settlement
     * @dev This test requires time progression and may need manual intervention on real networks
     */
    function testCompleteRoundFlow() public {
        console.log("Starting complete round flow test...");
        _displayRoundInfo();

        uint256 currentRound = pool.currentRoundId();

        // Step 1: Multiple users place bets
        _placeBetsFromMultipleUsers();

        // Step 2: Wait for betting to end (in test environment, we can warp time)
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(currentRound);

        if (block.timestamp < endBettingTime) {
            console.log("Advancing time to end betting phase...");
            _advanceTime(endBettingTime - block.timestamp + 1);
        }

        // Step 3: Lock the round
        _lockRound(currentRound);

        // Step 4: Wait for result time and submit result
        _submitRoundResult(currentRound);

        // Step 5: Check rewards and claim them
        _checkAndClaimRewards();

        console.log(" Complete round flow test passed");
    }

    /**
     * @notice Helper function to place bets from multiple users
     * @dev Sets up a realistic betting scenario with multiple participants
     */
    function _placeBetsFromMultipleUsers() internal {
        console.log("Placing bets from multiple users...");

        // User1 bets on 8797656
        vm.prank(user1);
        pool.placeBets(_makeBet(1, 8797656), referrer);

        // User2 bets on 8800000
        vm.prank(user2);
        pool.placeBets(_makeBet(1, 8800000), address(0));

        // User3 bets on 8797656 (same as user1)
        vm.prank(user3);
        pool.placeBets(_makeBet(1, 8797656), address(0));

        // Display betting results
        (,,,,,, uint256 totalBetCounts,,,,) = pool.getRoundInfo(pool.currentRoundId());
        console.log("Total bets placed:", totalBetCounts);
    }

    /**
     * @notice Helper function to lock the round
     * @dev Locks the round when betting time has ended
     */
    function _lockRound(uint256 roundId) internal {
        console.log("Locking round", roundId);

        vm.prank(owner);
        pool.lockRound();

        // Verify round is locked
        (,,,,,,,, uint8 status,,) = pool.getRoundInfo(roundId);
        assertEq(status, uint8(RoundStatus.LOCKED), "Round should be locked");

        console.log("Round locked successfully");
    }

    /**
     * @notice Helper function to submit round result
     * @dev Submits the BTC price result for the round
     */
    function _submitRoundResult(uint256 roundId) internal {
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(roundId);

        if (block.timestamp < resultTime) {
            console.log("Advancing time to result phase...");
            _advanceTime(resultTime - block.timestamp + 1);
        }

        // Set oracle price and submit result
        uint256 resultPrice = 8797656 * 10 ** 6; // User1 and User3 should win

        if (address(mockOracle) != address(0)) {
            vm.prank(owner);
            mockOracle.setAnswer(int256(resultPrice));
        }

        vm.prank(owner);
        pool.submitRoundResult(roundId, resultPrice);

        console.log("Round result submitted:", resultPrice);

        // Verify round status
        (,,,,,,,, uint8 status,,) = pool.getRoundInfo(roundId);
        assertTrue(
            status == uint8(RoundStatus.RESULTED) || status == uint8(RoundStatus.SETTLED),
            "Round should be resulted or settled"
        );
    }

    /**
     * @notice Helper function to check and claim rewards
     * @dev Verifies reward calculations and processes claims
     */
    function _checkAndClaimRewards() internal {
        console.log("Checking and claiming rewards...");

        // Check User1 rewards (should be winner + referral rewards for referrer)
        (,, uint256 user1Reward,,) = pool.getUserRewards(user1);
        console.log("User1 winner reward:", user1Reward);

        // Check User2 rewards (should be 0, wrong prediction)
        (,, uint256 user2Reward,,) = pool.getUserRewards(user2);
        console.log("User2 winner reward:", user2Reward);

        // Check User3 rewards (should be winner)
        (,, uint256 user3Reward,,) = pool.getUserRewards(user3);
        console.log("User3 winner reward:", user3Reward);

        // Check referrer rewards
        (,,, uint256 referrerReward, uint256 referrerBetReward) = pool.getUserRewards(referrer);
        console.log("Referrer reward:", referrerReward);
        console.log("Referrer bet reward:", referrerBetReward);

        // Claim rewards
        if (user1Reward > 0) {
            uint256 beforeBalance = mockUSDT.balanceOf(user1);
            vm.prank(user1);
            pool.claimRewards(user1Reward);
            uint256 afterBalance = mockUSDT.balanceOf(user1);
            assertEq(afterBalance - beforeBalance, user1Reward, "User1 should receive correct reward");
            console.log("User1 claimed reward successfully");
        }

        if (user3Reward > 0) {
            uint256 beforeBalance = mockUSDT.balanceOf(user3);
            vm.prank(user3);
            pool.claimRewards(user3Reward);
            uint256 afterBalance = mockUSDT.balanceOf(user3);
            assertEq(afterBalance - beforeBalance, user3Reward, "User3 should receive correct reward");
            console.log("User3 claimed reward successfully");
        }

        if (referrerReward > 0) {
            uint256 beforeBalance = mockUSDT.balanceOf(referrer);
            vm.prank(referrer);
            pool.claimRewards(referrerReward);
            uint256 afterBalance = mockUSDT.balanceOf(referrer);
            assertEq(afterBalance - beforeBalance, referrerReward, "Referrer should receive correct reward");
            console.log("Referrer claimed reward successfully");
        }
    }

    /**
     * @notice Tests automation/keeper functionality
     * @dev Tests the checkUpkeep and performUpkeep functions
     */
    function testAutomationFlow() public {
        console.log("Testing automation flow...");

        // Place some bets first
        vm.prank(user1);
        pool.placeBets(_makeBet(1, 9000000), address(0));

        uint256 currentRound = pool.currentRoundId();
        (,, uint256 endBettingTime, uint256 resultTime,,,,,,,) = pool.getRoundInfo(currentRound);

        // Test LOCK action
        _advanceTime(endBettingTime - block.timestamp + 1);

        vm.prank(owner);
        (bool needed, bytes memory data) = pool.checkUpkeep("");
        assertTrue(needed, "Should need upkeep for LOCK");

        vm.prank(owner);
        pool.performUpkeep(data);
        console.log("LOCK action performed via automation");

        // Test REVEAL_SETTLE action
        _advanceTime(resultTime - block.timestamp + 1);

        if (address(mockOracle) != address(0)) {
            vm.prank(owner);
            mockOracle.setAnswer(9000000 * 10 ** 6);
        }

        vm.prank(owner);
        (needed, data) = pool.checkUpkeep("");
        assertTrue(needed, "Should need upkeep for REVEAL_SETTLE");

        vm.prank(owner);
        pool.performUpkeep(data);
        console.log("REVEAL_SETTLE action performed via automation");

        console.log(" Automation flow test passed");
    }
}
