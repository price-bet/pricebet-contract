// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/BitcoinPricePredictionPool.sol";
import "./mocks/MockUSDT.sol";

contract BitcoinPricePredictionPoolTest is Test {
    BitcoinPricePredictionPool public pool;
    MockUSDT public mockUSDT;

    address public owner = address(1);
    address public user1 = address(2);
    address public user2 = address(3);
    address public user3 = address(4);
    address public referrer = address(5);

    uint256 public constant INITIAL_POOL = 2000 * 10 ** 6; // 2000 USDT with 6 decimals
    uint256 public constant MIN_BET = 1 * 10 ** 6; // 1 USDT with 6 decimals

    function setUp() public {
        vm.startPrank(owner);

        // Deploy mock USDT token
        mockUSDT = new MockUSDT("Tether USD", "USDT", 6);

        // Mint USDT to owner
        mockUSDT.mint(owner, 10000 * 10 ** 6);

        // Deploy prediction pool contract
        pool = new BitcoinPricePredictionPool();

        // Approve USDT for the contract
        mockUSDT.approve(address(pool), INITIAL_POOL);

        // Initialize the pool with correct parameter order
        pool.initialize(owner, address(mockUSDT), INITIAL_POOL, MIN_BET);

        vm.stopPrank();

        // Mint USDT to test users
        mockUSDT.mint(user1, 100 * 10 ** 6);
        mockUSDT.mint(user2, 100 * 10 ** 6);
        mockUSDT.mint(user3, 100 * 10 ** 6);
        mockUSDT.mint(referrer, 100 * 10 ** 6);

        // Approve USDT spending for users
        vm.prank(user1);
        mockUSDT.approve(address(pool), 100 * 10 ** 6);

        vm.prank(user2);
        mockUSDT.approve(address(pool), 100 * 10 ** 6);

        vm.prank(user3);
        mockUSDT.approve(address(pool), 100 * 10 ** 6);
    }

    // Test initial contract state after deployment
    function testInitialState() public view {
        assertEq(pool.poolBalance(), INITIAL_POOL);
        assertEq(pool.initialPoolAmount(), INITIAL_POOL);
        assertEq(pool.minBetAmount(), MIN_BET);
        assertEq(pool.currentRoundId(), 1);

        (
            uint256 id,
            ,  // startTime (unused)
            ,  // endBettingTime (unused)
            ,  // resultTime (unused)
            uint256 totalBets,
            uint256 totalBettors,
            BitcoinPricePredictionPool.RoundStatus status,
            bool isLastRound,
            bool isClosestMode
        ) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(totalBets, 0);
        assertEq(totalBettors, 0);
        assertEq(uint256(status), uint256(BitcoinPricePredictionPool.RoundStatus.BETTING));
        assertFalse(isLastRound);
        assertFalse(isClosestMode);
    }

    // Test placing a bet without referrer
    function testPlaceBet() public {
        uint256 predictedPrice = 8797656; // 87976.56

        vm.prank(user1);
        pool.placeBet(predictedPrice, address(0));

        (uint256 id,,,, uint256 totalBets, uint256 totalBettors,,,) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(totalBets, MIN_BET);
        assertEq(totalBettors, 1);

        (uint256 amount, uint256 userPredictedPrice, bool claimed, address userReferrer) = pool.getUserBet(1, user1);

        assertEq(amount, MIN_BET);
        assertEq(userPredictedPrice, predictedPrice);
        assertFalse(claimed);
        assertEq(userReferrer, address(0));
    }

    // Test placing a bet with a referrer
    function testPlaceBetWithReferrer() public {
        uint256 predictedPrice = 8797656; // 87976.56

        uint256 referrerInitialBalance = mockUSDT.balanceOf(referrer);

        vm.prank(user1);
        pool.placeBet(predictedPrice, referrer);

        // Check referral reward
        uint256 expectedReferralReward = (MIN_BET * 5) / 100; // 5% referral reward
        assertEq(mockUSDT.balanceOf(referrer), referrerInitialBalance + expectedReferralReward);

        (uint256 amount, uint256 userPredictedPrice, bool claimed, address userReferrer) = pool.getUserBet(1, user1);

        assertEq(amount, MIN_BET);
        assertEq(userPredictedPrice, predictedPrice);
        assertFalse(claimed);
        assertEq(userReferrer, referrer);
    }

    // Test that a user cannot place multiple bets in the same round
    function testCannotPlaceBetTwice() public {
        uint256 predictedPrice = 8797656; // 87976.56

        vm.prank(user1);
        pool.placeBet(predictedPrice, address(0));

        vm.expectRevert("Already placed bet for this round");
        vm.prank(user1);
        pool.placeBet(predictedPrice, address(0));
    }

    // Test that a user cannot refer themselves
    function testCannotReferSelf() public {
        uint256 predictedPrice = 8797656; // 87976.56

        vm.expectRevert("Cannot refer yourself");
        vm.prank(user1);
        pool.placeBet(predictedPrice, user1);
    }

    // Test setting round result
    function testSetRoundResult() public {
        uint256 predictedPrice1 = 8797656; // 87976.56
        uint256 predictedPrice2 = 8797756; // 87977.56
        uint256 resultPrice = 8797656; // 87976.56

        // Place bets
        vm.prank(user1);
        pool.placeBet(predictedPrice1, address(0));

        vm.prank(user2);
        pool.placeBet(predictedPrice2, address(0));

        // Fast forward to result time
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        // Set result
        vm.prank(owner);
        pool.setRoundResult(1, resultPrice);

        // Verify round status
        (,,,,,, BitcoinPricePredictionPool.RoundStatus status,,) = pool.getCurrentRound();

        assertEq(uint256(status), uint256(BitcoinPricePredictionPool.RoundStatus.RESULTED));
    }

    // Test claiming rewards
    function testClaimReward() public {
        uint256 predictedPrice1 = 8797656; // 87976.56
        uint256 predictedPrice2 = 8797756; // 87977.56
        uint256 resultPrice = 8797656; // 87976.56

        // Place bets
        vm.prank(user1);
        pool.placeBet(predictedPrice1, referrer);

        vm.prank(user2);
        pool.placeBet(predictedPrice2, address(0));

        // Fast forward to result time
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        // Set result
        vm.prank(owner);
        pool.setRoundResult(1, resultPrice);

        // Record initial balances
        uint256 user1InitialBalance = mockUSDT.balanceOf(user1);
        uint256 referrerInitialBalance = mockUSDT.balanceOf(referrer);

        // Claim reward
        vm.prank(user1);
        pool.claimReward(1);

        // Calculate expected rewards
        uint256 totalPool = INITIAL_POOL + MIN_BET * 2; // Initial pool + two bets
        uint256 expectedWinnerPool = (totalPool * 70) / 100; // 70% for winners
        uint256 expectedReferralReward = (expectedWinnerPool * 5) / 100; // 5% of winning amount for referrer

        // Verify user1 received reward
        assertEq(mockUSDT.balanceOf(user1), user1InitialBalance + expectedWinnerPool);

        // Verify referrer received reward
        assertEq(mockUSDT.balanceOf(referrer), referrerInitialBalance + expectedReferralReward);
    }

    // Test reward distribution with multiple winners
    function testMultipleWinners() public {
        uint256 predictedPrice = 8797656; // 87976.56

        // Two users predict the same price
        vm.prank(user1);
        pool.placeBet(predictedPrice, address(0));

        vm.prank(user2);
        pool.placeBet(predictedPrice, address(0));

        // Fast forward to result time
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        // Set result
        vm.prank(owner);
        pool.setRoundResult(1, predictedPrice);

        // Record initial balances
        uint256 user1InitialBalance = mockUSDT.balanceOf(user1);
        uint256 user2InitialBalance = mockUSDT.balanceOf(user2);

        // Claim rewards
        vm.prank(user1);
        pool.claimReward(1);

        vm.prank(user2);
        pool.claimReward(1);

        // Calculate expected rewards
        uint256 totalPool = INITIAL_POOL + MIN_BET * 2; // Initial pool + two bets
        uint256 expectedWinnerPool = (totalPool * 70) / 100; // 70% for winners
        uint256 expectedRewardPerWinner = expectedWinnerPool / 2; // Split equally

        // Verify users received rewards
        assertEq(mockUSDT.balanceOf(user1), user1InitialBalance + expectedRewardPerWinner);
        assertEq(mockUSDT.balanceOf(user2), user2InitialBalance + expectedRewardPerWinner);
    }

    // Test rollover when no winners
    function testNoWinnerRollover() public {
        uint256 predictedPrice1 = 8797656; // 87976.56
        uint256 predictedPrice2 = 8797756; // 87977.56
        uint256 resultPrice = 8797856; // 87978.56

        // Place bets
        vm.prank(user1);
        pool.placeBet(predictedPrice1, address(0));

        vm.prank(user2);
        pool.placeBet(predictedPrice2, address(0));

        // Fast forward to result time
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        // Set result
        vm.prank(owner);
        pool.setRoundResult(1, resultPrice);

        // Verify no winners
        (
            ,  // id (unused)
            ,  // startTime (unused)
            ,  // endBettingTime (unused)
            ,  // resultTime_ (unused)
            ,  // settleTime (unused)
            ,  // totalBets (unused)
            ,  // totalBettors (unused)
            ,  // resultPrice_ (unused)
            bool hasWinner,
            uint256 winnerCount,
            ,  // status (unused)
            ,  // isLastRound (unused)
            // isClosestMode (unused)
        ) = pool.rounds(1);

        assertFalse(hasWinner);
        assertEq(winnerCount, 0);

        // Verify pool balance remains unchanged
        assertEq(pool.poolBalance(), INITIAL_POOL + MIN_BET * 2);

        // Fast forward to next round
        vm.warp(resultTime + 30 minutes);

        // Verify new round has started
        assertEq(pool.currentRoundId(), 2);
    }

    // Test replenishing the pool
    function testReplenishPool() public {
        uint256 replenishAmount = 1000 * 10 ** 6; // 1000 USDT
        uint256 initialBalance = pool.poolBalance();

        vm.startPrank(owner);
        mockUSDT.approve(address(pool), replenishAmount);
        pool.replenishPool(replenishAmount);
        vm.stopPrank();

        assertEq(pool.poolBalance(), initialBalance + replenishAmount);
    }

    // Test changing minimum bet amount
    function testSetMinBetAmount() public {
        uint256 newMinBet = 2 * 10 ** 6; // 2 USDT

        vm.prank(owner);
        pool.setMinBetAmount(newMinBet);

        assertEq(pool.minBetAmount(), newMinBet);
    }

    // Test canceling the current round
    function testCancelCurrentRound() public {
        uint256 predictedPrice = 8797656; // 87976.56

        // Place bet
        vm.prank(user1);
        pool.placeBet(predictedPrice, address(0));

        uint256 user1InitialBalance = mockUSDT.balanceOf(user1);
        uint256 poolInitialBalance = pool.poolBalance();

        // Cancel current round
        vm.prank(owner);
        pool.cancelCurrentRound();

        // Verify user received refund
        assertEq(mockUSDT.balanceOf(user1), user1InitialBalance + MIN_BET);

        // Verify pool balance decreased
        assertEq(pool.poolBalance(), poolInitialBalance - MIN_BET);

        // Verify new round started
        assertEq(pool.currentRoundId(), 2);
    }

    // Test final round closest mode activation
    function testFinalRoundClosestMode() public {
        // Simulate approaching 200-day limit
        vm.warp(block.timestamp + (190 days));

        // Start new round
        vm.prank(owner);
        pool.startNewRound();

        // Verify it's the last round
        (, , , , , , , bool isLastRound,) = pool.getCurrentRound();

        assertTrue(isLastRound);
        // Note: isClosestMode will only be true if the previous round had no winners
    }

    // Test pause and unpause functionality
    function testPauseAndUnpause() public {
        // Test pause and unpause functionality
        vm.prank(owner);
        pool.pause();

        // Try to place bet while paused
        uint256 predictedPrice = 8797656;
        vm.expectRevert("Pausable: paused");
        vm.prank(user1);
        pool.placeBet(predictedPrice, address(0));

        // Unpause
        vm.prank(owner);
        pool.unpause();

        // Place bet after unpausing
        vm.prank(user1);
        pool.placeBet(predictedPrice, address(0));

        // Verify bet was placed
        (uint256 amount, ,, ) = pool.getUserBet(1, user1);
        assertEq(amount, MIN_BET);
    }

    // Test that only owner can call restricted functions
    function testOnlyOwnerFunctions() public {
        vm.expectRevert("Ownable: caller is not the owner");
        vm.prank(user1);
        pool.setMinBetAmount(2 * 10 ** 6);

        vm.expectRevert("Ownable: caller is not the owner");
        vm.prank(user1);
        pool.cancelCurrentRound();

        vm.expectRevert("Ownable: caller is not the owner");
        vm.prank(user1);
        pool.pause();
    }

    // Test contract run days calculation
    function testContractRunDays() public {
        vm.warp(block.timestamp + 10 days);
        assertEq(pool.getContractRunDays(), 10);

        vm.warp(block.timestamp + 100 days);
        assertEq(pool.getContractRunDays(), 110);
    }
}
