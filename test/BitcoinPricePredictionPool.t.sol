// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/BitcoinPricePredictionPool.sol";
import "./mocks/MockUSDT.sol";

/**
 * @title BitcoinPricePredictionPoolTest
 * @dev Test cases for the bookkeeping & claim-based reward pool contract
 */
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

    /// @notice Test initial contract state after deployment
    function testInitialState() public view {
        assertEq(pool.poolBalance(), INITIAL_POOL);
        assertEq(pool.initialPoolAmount(), INITIAL_POOL);
        assertEq(pool.minBetAmount(), MIN_BET);
        assertEq(pool.currentRoundId(), 1);

        (
            uint256 id,
            , // startTime (unused)
            , // endBettingTime (unused)
            , // resultTime (unused)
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

    /// @notice Test placing a bet without referrer (bookkeeping mode)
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

    /// @notice Test placing a bet with a referrer (referral reward is not distributed instantly in bookkeeping mode)
    function testPlaceBetWithReferrer() public {
        uint256 predictedPrice = 8797656; // 87976.56

        uint256 referrerInitialBalance = mockUSDT.balanceOf(referrer);

        vm.prank(user1);
        pool.placeBet(predictedPrice, referrer);

        // In bookkeeping mode, referrer does not receive instant transfer
        assertEq(mockUSDT.balanceOf(referrer), referrerInitialBalance);

        (uint256 amount, uint256 userPredictedPrice, bool claimed, address userReferrer) = pool.getUserBet(1, user1);

        assertEq(amount, MIN_BET);
        assertEq(userPredictedPrice, predictedPrice);
        assertFalse(claimed);
        assertEq(userReferrer, referrer);
    }

    /// @notice Test that a user cannot place multiple bets in the same round
    function testCannotPlaceBetTwice() public {
        uint256 predictedPrice = 8797656; // 87976.56

        vm.prank(user1);
        pool.placeBet(predictedPrice, address(0));

        vm.expectRevert("Already placed bet for this round");
        vm.prank(user1);
        pool.placeBet(predictedPrice, address(0));
    }

    /// @notice Test that a user cannot refer themselves
    function testCannotReferSelf() public {
        uint256 predictedPrice = 8797656; // 87976.56

        vm.expectRevert("Cannot refer yourself");
        vm.prank(user1);
        pool.placeBet(predictedPrice, user1);
    }

    /// @notice Test setting round result and bookkeeping reward distribution
    function testSettleAndDistributeAndClaim() public {
        uint256 predictedPrice1 = 8797656; // 87976.56
        uint256 predictedPrice2 = 8797656; // both users predict same price for multi-winner
        uint256 resultPrice = 8797656; // correct price

        // Place bets with and without referrer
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

        // Settle and distribute rewards (bookkeeping)

        vm.prank(owner);
        pool.settleAndDistribute(1);

        // Check claimable bookkeeping rewards before claim
        uint256 totalPool = INITIAL_POOL + MIN_BET * 2;
        uint256 winnerPool = (totalPool * 70) / 100;
        uint256 winnerRewardEach = winnerPool / 2;
        uint256 referrerReward = (totalPool * 5) / 100;
        assertEq(pool.claimableWinnerReward(user1), winnerRewardEach);
        assertEq(pool.claimableWinnerReward(user2), winnerRewardEach);
        assertEq(pool.claimableWinnerReferralReward(referrer), referrerReward);
        // User1 claims all rewards (winner)
        uint256 user1InitialBalance = mockUSDT.balanceOf(user1);

        vm.prank(user1);
        pool.claimAllRewards();
        assertEq(mockUSDT.balanceOf(user1), user1InitialBalance + winnerRewardEach);

        // User2 claims all rewards (winner, no referral)
        uint256 user2InitialBalance = mockUSDT.balanceOf(user2);
        vm.prank(user2);
        pool.claimAllRewards();
        assertEq(mockUSDT.balanceOf(user2), user2InitialBalance + winnerRewardEach);

        // Referrer claims referral reward
        uint256 referrerInitialBalance = mockUSDT.balanceOf(referrer);
        vm.prank(referrer);
        pool.claimAllRewards();
        assertEq(mockUSDT.balanceOf(referrer), referrerInitialBalance + referrerReward);
    }

    /// @notice Test that only owner can call settleAndDistribute and platform fee claim
    function testOnlyOwnerSettleAndClaimFee() public {
        // Try to call settleAndDistribute as non-owner
        vm.expectRevert("Ownable: caller is not the owner");
        vm.prank(user1);

        pool.settleAndDistribute(1);

        // Try to claim platform fee as non-owner
        vm.expectRevert("Ownable: caller is not the owner");

        vm.prank(user1);
        pool.claimPlatformFee(user1);
    }

    /// @notice Test that platform fee accumulates and can be claimed by owner
    function testPlatformFeeClaim() public {
        uint256 predictedPrice1 = 8797656;
        uint256 predictedPrice2 = 8797656;
        uint256 resultPrice = 8797656;

        // Place bets
        vm.prank(user1);
        pool.placeBet(predictedPrice1, address(0));

        vm.prank(user2);
        pool.placeBet(predictedPrice2, address(0));

        // Fast forward to result time and settle
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.prank(owner);
        pool.setRoundResult(1, resultPrice);
        vm.prank(owner);
        pool.settleAndDistribute(1);

        // Calculate expected platform fee
        uint256 totalPool = INITIAL_POOL + MIN_BET * 2;
        uint256 distributed = ((totalPool * 70) / 100) + ((totalPool * 5) / 100); // winner + winnerReferral
        uint256 platformFee = totalPool - distributed;

        // Owner claims platform fee
        uint256 ownerInitialBalance = mockUSDT.balanceOf(owner);
        vm.prank(owner);
        pool.claimPlatformFee(owner);
        assertEq(mockUSDT.balanceOf(owner), ownerInitialBalance + platformFee);
    }

    /// @notice Test replenishing the pool
    function testReplenishPool() public {
        uint256 replenishAmount = 1000 * 10 ** 6; // 1000 USDT
        uint256 initialBalance = pool.poolBalance();

        vm.startPrank(owner);
        mockUSDT.approve(address(pool), replenishAmount);
        pool.replenishPool(replenishAmount);
        vm.stopPrank();

        assertEq(pool.poolBalance(), initialBalance + replenishAmount);
    }

    /// @notice Test changing minimum bet amount
    function testSetMinBetAmount() public {
        uint256 newMinBet = 2 * 10 ** 6; // 2 USDT

        vm.prank(owner);
        pool.setMinBetAmount(newMinBet);

        assertEq(pool.minBetAmount(), newMinBet);
    }

    /// @notice Test canceling the current round and refund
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
        (,,,,,,, bool isLastRound,) = pool.getCurrentRound();

        assertTrue(isLastRound);
        // Note: isClosestMode will only be true if the previous round had no winners
    }

    /// @notice Test pause and unpause functionality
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
        (uint256 amount,,,) = pool.getUserBet(1, user1);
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

    /// @notice Test contract run days calculation
    function testContractRunDays() public {
        vm.warp(block.timestamp + 10 days);
        assertEq(pool.getContractRunDays(), 10);

        vm.warp(block.timestamp + 100 days);
        assertEq(pool.getContractRunDays(), 110);
    }
}
