// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/BitcoinOddEvenBettingPool.sol";
import "./mocks/MockUSDT.sol";

contract OddEvenBettingPoolTest is Test {
    BitcoinOddEvenBettingPool public pool;
    MockUSDT public mockUSDT;

    // Test accounts
    address public owner = address(1);
    address public user1 = address(2);
    address public user2 = address(3);
    address public user3 = address(4);
    address public referrer = address(5);

    // Constants
    uint256 public constant POOL_THRESHOLD = 100 * 10 ** 6; // 100 USDT with 6 decimals
    uint256 public constant FEE_PERCENTAGE = 500; // 5%
    uint256 public constant REFERRAL_PERCENTAGE = 200; // 2%
    uint256 public constant SMALL_BET_AMOUNT = 50 * 10 ** 6; // 50 USDT
    uint256 public constant LARGE_BET_AMOUNT = 150 * 10 ** 6; // 150 USDT

    function setUp() public {
        // Deploy with owner account
        vm.startPrank(owner);

        // Deploy mock USDT token
        mockUSDT = new MockUSDT("Tether USD", "USDT", 6);

        // Deploy BitcoinOddEvenBettingPool.sol using proxy pattern
        pool = new BitcoinOddEvenBettingPool();

        // Initialize the pool with correct parameters
        pool.initialize(owner, address(mockUSDT), FEE_PERCENTAGE, REFERRAL_PERCENTAGE);

        vm.stopPrank();

        // Mint USDT to test users
        mockUSDT.mint(user1, 10000 * 10 ** 6);
        mockUSDT.mint(user2, 10000 * 10 ** 6);
        mockUSDT.mint(user3, 10000 * 10 ** 6);
        mockUSDT.mint(referrer, 10000 * 10 ** 6);

        // Approve USDT spending for users
        vm.prank(user1);
        mockUSDT.approve(address(pool), type(uint256).max);

        vm.prank(user2);
        mockUSDT.approve(address(pool), type(uint256).max);

        vm.prank(user3);
        mockUSDT.approve(address(pool), type(uint256).max);
    }

    // Test initial contract state after deployment
    function testInitialization() public view {
        assertEq(pool.owner(), owner);
        assertEq(address(pool.usdtToken()), address(mockUSDT));
        assertEq(pool.feePercentage(), FEE_PERCENTAGE);
        assertEq(pool.referralPercentage(), REFERRAL_PERCENTAGE);
        assertEq(pool.currentRoundId(), 1);

        // Check first round was created
        (uint256 id,,,, BitcoinOddEvenBettingPool.RoundState state,,,,) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPool.RoundState.BETTING));
    }

    // Test placing a bet without referrer
    function testPlaceBet() public {
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        // Verify user's bet
        BitcoinOddEvenBettingPool.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets.length, 1);
        assertEq(bets[0].user, user1);
        assertEq(uint8(bets[0].betType), uint8(BitcoinOddEvenBettingPool.BetType.ODD));
        assertEq(bets[0].amount, SMALL_BET_AMOUNT);
        assertEq(uint8(bets[0].poolType), uint8(BitcoinOddEvenBettingPool.PoolType.SMALL));
        assertEq(bets[0].claimed, false);

        // Verify round totals
        (,,,,, uint256 smallPoolOddTotal, uint256 smallPoolEvenTotal,,) = pool.getCurrentRound();

        assertEq(smallPoolOddTotal, SMALL_BET_AMOUNT);
        assertEq(smallPoolEvenTotal, 0);
    }

    // Test placing a bet with a referrer
    function testPlaceBetWithReferrer() public {
        uint256 referrerBalanceBefore = mockUSDT.balanceOf(referrer);
        uint256 expectedReferralReward = (SMALL_BET_AMOUNT * REFERRAL_PERCENTAGE) / 10000;

        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, referrer);

        // Check referral reward was paid
        uint256 referrerBalanceAfter = mockUSDT.balanceOf(referrer);
        assertEq(referrerBalanceAfter - referrerBalanceBefore, expectedReferralReward);

        // Verify bet details
        BitcoinOddEvenBettingPool.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets[0].referrer, referrer);
    }

    // Test that a user cannot refer themselves
    function testCannotSelfRefer() public {
        vm.expectRevert("Cannot refer yourself");
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, user1);
    }

    // Test that betting is not allowed after lock time
    function testCannotPlaceBetAfterLockTime() public {
        // Get current round info
        (,, uint256 lockTime,,,,,,) = pool.getCurrentRound();

        // Warp to after lock time
        vm.warp(lockTime + 1);

        // Attempt to place bet
        vm.prank(user1);
        vm.expectRevert("Betting period has ended");
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));
    }

    // Test locking a round
    function testLockRound() public {
        vm.prank(owner);
        pool.lockRound();

        // Verify round state
        (,,,, BitcoinOddEvenBettingPool.RoundState state,,,,) = pool
            .getCurrentRound();

        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPool.RoundState.LOCKED));
    }

    // Test that only owner can lock a round
    function testNonOwnerCannotLockRound() public {
        vm.prank(user1);
        vm.expectRevert("Ownable: caller is not the owner");
        pool.lockRound();
    }

    // Test submitting result for a round
    function testSubmitResult() public {
        // Place bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));

        vm.prank(user3);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, LARGE_BET_AMOUNT, address(0));

        // Lock round
        vm.prank(owner);
        pool.lockRound();

        // Get result time
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        // Warp to after result time
        vm.warp(resultTime + 1);

        // Submit result
        vm.prank(owner);
        pool.submitResult(BitcoinOddEvenBettingPool.BetType.ODD);

        // Verify round state and result
        uint256 id;
        uint256 startTime;
        uint256 lockTime;
        uint256 resultTime2;
        uint256 settleTime;
        BitcoinOddEvenBettingPool.RoundState state;
        uint256 smallPoolOddTotal;
        uint256 smallPoolEvenTotal;
        uint256 largePoolOddTotal;
        uint256 largePoolEvenTotal;
        BitcoinOddEvenBettingPool.BetType result;
        uint256 smallPoolWinnerCount;
        uint256 largePoolWinnerCount;
        bool isSettled;

        (id, startTime, lockTime, resultTime2, settleTime, state, smallPoolOddTotal, smallPoolEvenTotal, largePoolOddTotal, largePoolEvenTotal, result, smallPoolWinnerCount, largePoolWinnerCount, isSettled) = pool.getRoundInfo(1);

        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPool.RoundState.RESULTED));
        assertEq(uint256(result), uint256(BitcoinOddEvenBettingPool.BetType.ODD));
        assertEq(smallPoolWinnerCount, 1); // user1
        assertEq(largePoolWinnerCount, 1); // user3
    }

    // Test settling a round and creating a new one
    function testSettleRound() public {
        // Place bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        // Lock round
        vm.prank(owner);
        pool.lockRound();

        // Get result time
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        // Warp to after result time
        vm.warp(resultTime + 1);

        // Submit result
        vm.prank(owner);
        pool.submitResult(BitcoinOddEvenBettingPool.BetType.ODD);

        // Get settle time
        uint256 id;
        uint256 startTime;
        uint256 lockTime;
        uint256 resultTime2;
        uint256 settleTime;
        BitcoinOddEvenBettingPool.RoundState state;
        uint256 smallPoolOddTotal;
        uint256 smallPoolEvenTotal;
        uint256 largePoolOddTotal;
        uint256 largePoolEvenTotal;
        BitcoinOddEvenBettingPool.BetType result;
        uint256 smallPoolWinnerCount;
        uint256 largePoolWinnerCount;
        bool isSettled;

        (id, startTime, lockTime, resultTime2, settleTime, state, smallPoolOddTotal, smallPoolEvenTotal, largePoolOddTotal, largePoolEvenTotal, result, smallPoolWinnerCount, largePoolWinnerCount, isSettled) = pool.getRoundInfo(1);

        // Warp to after settle time
        vm.warp(settleTime + 1);

        // Settle round
        vm.prank(owner);
        pool.settleRound();

        // Verify round state
        (id, startTime, lockTime, resultTime2, settleTime, state, smallPoolOddTotal, smallPoolEvenTotal, largePoolOddTotal, largePoolEvenTotal, result, smallPoolWinnerCount, largePoolWinnerCount, isSettled) = pool.getRoundInfo(1);

        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPool.RoundState.SETTLED));
        assertEq(isSettled, true);

        // Verify new round was created
        assertEq(pool.currentRoundId(), 2);
    }

    // Test claiming rewards for a winner
    function testClaimReward() public {
        // Setup a complete round with bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));

        // Lock round
        vm.prank(owner);
        pool.lockRound();

        // Get result time
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        // Warp to after result time
        vm.warp(resultTime + 1);

        // Submit result as ODD
        vm.prank(owner);
        pool.submitResult(BitcoinOddEvenBettingPool.BetType.ODD);

        // Get settle time
        uint256 id;
        uint256 startTime;
        uint256 lockTime;
        uint256 resultTime2;
        uint256 settleTime;
        BitcoinOddEvenBettingPool.RoundState state;
        uint256 smallPoolOddTotal;
        uint256 smallPoolEvenTotal;
        uint256 largePoolOddTotal;
        uint256 largePoolEvenTotal;
        BitcoinOddEvenBettingPool.BetType result;
        uint256 smallPoolWinnerCount;
        uint256 largePoolWinnerCount;
        bool isSettled;

        (id, startTime, lockTime, resultTime2, settleTime, state, smallPoolOddTotal, smallPoolEvenTotal, largePoolOddTotal, largePoolEvenTotal, result, smallPoolWinnerCount, largePoolWinnerCount, isSettled) = pool.getRoundInfo(1);

        // Warp to after settle time
        vm.warp(settleTime + 1);

        // Settle round
        vm.prank(owner);
        pool.settleRound();

        // Claim reward for user1 (winner)
        uint256 user1BalanceBefore = mockUSDT.balanceOf(user1);

        // Expected reward: 50 USDT - 5% fee = 47.5 USDT
        uint256 expectedReward = SMALL_BET_AMOUNT - ((SMALL_BET_AMOUNT * FEE_PERCENTAGE) / 10000);

        vm.prank(user1);
        pool.claimReward(1);

        // Verify reward was paid
        uint256 user1BalanceAfter = mockUSDT.balanceOf(user1);
        assertEq(user1BalanceAfter - user1BalanceBefore, expectedReward);

        // Verify bet is marked as claimed
        BitcoinOddEvenBettingPool.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets[0].claimed, true);
    }

    // Test that losers cannot claim rewards
    function testLoserCannotClaimReward() public {
        // Setup a complete round with bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));

        // Lock, result, and settle the round
        vm.prank(owner);
        pool.lockRound();

        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.prank(owner);
        pool.submitResult(BitcoinOddEvenBettingPool.BetType.ODD);

        uint256 id;
        uint256 startTime;
        uint256 lockTime;
        uint256 resultTime2;
        uint256 settleTime;
        BitcoinOddEvenBettingPool.RoundState state;
        uint256 smallPoolOddTotal;
        uint256 smallPoolEvenTotal;
        uint256 largePoolOddTotal;
        uint256 largePoolEvenTotal;
        BitcoinOddEvenBettingPool.BetType result;
        uint256 smallPoolWinnerCount;
        uint256 largePoolWinnerCount;
        bool isSettled;

        (id, startTime, lockTime, resultTime2, settleTime, state, smallPoolOddTotal, smallPoolEvenTotal, largePoolOddTotal, largePoolEvenTotal, result, smallPoolWinnerCount, largePoolWinnerCount, isSettled) = pool.getRoundInfo(1);

        vm.warp(settleTime + 1);

        vm.prank(owner);
        pool.settleRound();

        // Try to claim reward for user2 (loser)
        vm.prank(user2);
        vm.expectRevert("No rewards to claim");
        pool.claimReward(1);
    }

    // Test that rewards cannot be claimed twice
    function testCannotDoubleClaimReward() public {
        // Setup a complete round with bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        // Lock, result, and settle the round
        vm.prank(owner);
        pool.lockRound();

        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.prank(owner);
        pool.submitResult(BitcoinOddEvenBettingPool.BetType.ODD);

        uint256 id;
        uint256 startTime;
        uint256 lockTime;
        uint256 resultTime2;
        uint256 settleTime;
        BitcoinOddEvenBettingPool.RoundState state;
        uint256 smallPoolOddTotal;
        uint256 smallPoolEvenTotal;
        uint256 largePoolOddTotal;
        uint256 largePoolEvenTotal;
        BitcoinOddEvenBettingPool.BetType result;
        uint256 smallPoolWinnerCount;
        uint256 largePoolWinnerCount;
        bool isSettled;

        (id, startTime, lockTime, resultTime2, settleTime, state, smallPoolOddTotal, smallPoolEvenTotal, largePoolOddTotal, largePoolEvenTotal, result, smallPoolWinnerCount, largePoolWinnerCount, isSettled) = pool.getRoundInfo(1);

        vm.warp(settleTime + 1);

        vm.prank(owner);
        pool.settleRound();

        // Claim reward
        vm.prank(user1);
        pool.claimReward(1);

        // Try to claim again
        vm.prank(user1);
        vm.expectRevert("No rewards to claim");
        pool.claimReward(1);
    }

    // Test setting fee percentage
    function testSetFeePercentage() public {
        uint256 newFeePercentage = 600; // 6%

        vm.prank(owner);
        pool.setFeePercentage(newFeePercentage);

        assertEq(pool.feePercentage(), newFeePercentage);
    }

    // Test that fee percentage cannot be set too high
    function testCannotSetFeeTooHigh() public {
        vm.prank(owner);
        vm.expectRevert("Fee too high");
        pool.setFeePercentage(1100); // 11%
    }

    // Test setting referral percentage
    function testSetReferralPercentage() public {
        uint256 newReferralPercentage = 300; // 3%

        vm.prank(owner);
        pool.setReferralPercentage(newReferralPercentage);

        assertEq(pool.referralPercentage(), newReferralPercentage);
    }

    // Test pausing and unpausing the contract
    function testPauseAndUnpause() public {
        // Pause
        vm.prank(owner);
        pool.pause();

        // Try to place bet while paused
        vm.prank(user1);
        vm.expectRevert("Pausable: paused");
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        // Unpause
        vm.prank(owner);
        pool.unpause();

        // Place bet after unpausing
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        // Verify bet was placed
        BitcoinOddEvenBettingPool.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets.length, 1);
    }

    // Test withdrawing fees
    function testWithdrawFees() public {
        // Setup a complete round with bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        // Lock, result, and settle the round
        vm.prank(owner);
        pool.lockRound();

        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.prank(owner);
        pool.submitResult(BitcoinOddEvenBettingPool.BetType.ODD);

        uint256 id;
        uint256 startTime;
        uint256 lockTime;
        uint256 resultTime2;
        uint256 settleTime;
        BitcoinOddEvenBettingPool.RoundState state;
        uint256 smallPoolOddTotal;
        uint256 smallPoolEvenTotal;
        uint256 largePoolOddTotal;
        uint256 largePoolEvenTotal;
        BitcoinOddEvenBettingPool.BetType result;
        uint256 smallPoolWinnerCount;
        uint256 largePoolWinnerCount;
        bool isSettled;

        (id, startTime, lockTime, resultTime2, settleTime, state, smallPoolOddTotal, smallPoolEvenTotal, largePoolOddTotal, largePoolEvenTotal, result, smallPoolWinnerCount, largePoolWinnerCount, isSettled) = pool.getRoundInfo(1);

        vm.warp(settleTime + 1);

        vm.prank(owner);
        pool.settleRound();

        // Claim reward to generate fees
        vm.prank(user1);
        pool.claimReward(1);

        // Withdraw fees
        uint256 withdrawAmount = 2 * 10 ** 6; // 2 USDT
        uint256 ownerBalanceBefore = mockUSDT.balanceOf(owner);

        vm.prank(owner);
        pool.withdrawFees(withdrawAmount);

        // Verify fees were withdrawn
        uint256 ownerBalanceAfter = mockUSDT.balanceOf(owner);
        assertEq(ownerBalanceAfter - ownerBalanceBefore, withdrawAmount);
    }

    // Test emergency withdrawal functionality
    function testEmergencyWithdraw() public {
        // Mint some USDT to the contract
        mockUSDT.mint(address(pool), 1000 * 10 ** 6);

        uint256 contractBalance = mockUSDT.balanceOf(address(pool));
        uint256 ownerBalanceBefore = mockUSDT.balanceOf(owner);

        vm.prank(owner);
        pool.emergencyWithdraw(address(mockUSDT));

        // Verify all tokens were withdrawn
        uint256 ownerBalanceAfter = mockUSDT.balanceOf(owner);
        assertEq(ownerBalanceAfter - ownerBalanceBefore, contractBalance);
        assertEq(mockUSDT.balanceOf(address(pool)), 0);
    }

    // Test getting bettor count for a round
    function testGetRoundBettorCount() public {
        // Place bets from different users
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));

        vm.prank(user3);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, LARGE_BET_AMOUNT, address(0));

        // Check bettor count
        assertEq(pool.getRoundBettorCount(1), 3);
    }

    // Test getting total bets for a round
    function testGetRoundTotalBets() public {
        // Place bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));

        vm.prank(user3);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, LARGE_BET_AMOUNT, address(0));

        // Check total bets
        uint256 expectedTotal = SMALL_BET_AMOUNT + SMALL_BET_AMOUNT + LARGE_BET_AMOUNT;
        assertEq(pool.getRoundTotalBets(1), expectedTotal);
    }

    // Test multiple rounds functionality
    function testMultipleRounds() public {
        // Round 1
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(owner);
        pool.lockRound();

        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.prank(owner);
        pool.submitResult(BitcoinOddEvenBettingPool.BetType.ODD);

        uint256 id;
        uint256 startTime;
        uint256 lockTime;
        uint256 resultTime2;
        uint256 settleTime;
        BitcoinOddEvenBettingPool.RoundState state;
        uint256 smallPoolOddTotal;
        uint256 smallPoolEvenTotal;
        uint256 largePoolOddTotal;
        uint256 largePoolEvenTotal;
        BitcoinOddEvenBettingPool.BetType result;
        uint256 smallPoolWinnerCount;
        uint256 largePoolWinnerCount;
        bool isSettled;

        (id, startTime, lockTime, resultTime2, settleTime, state, smallPoolOddTotal, smallPoolEvenTotal, largePoolOddTotal, largePoolEvenTotal, result, smallPoolWinnerCount, largePoolWinnerCount, isSettled) = pool.getRoundInfo(1);

        vm.warp(settleTime + 1);

        vm.prank(owner);
        pool.settleRound();

        // Round 2
        assertEq(pool.currentRoundId(), 2);

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));

        // Verify round 2 data
        (id, startTime, lockTime, resultTime2, state, smallPoolOddTotal, smallPoolEvenTotal, largePoolOddTotal, largePoolEvenTotal) = pool.getCurrentRound();

        assertEq(id, 2);
        assertEq(smallPoolEvenTotal, SMALL_BET_AMOUNT);
    }

    // Test that only owner can call restricted functions
    function testOnlyOwnerFunctions() public {
        vm.expectRevert("Ownable: caller is not the owner");
        vm.prank(user1);
        pool.setFeePercentage(600);

        vm.expectRevert("Ownable: caller is not the owner");
        vm.prank(user1);
        pool.lockRound();

        vm.expectRevert("Ownable: caller is not the owner");
        vm.prank(user1);
        pool.submitResult(BitcoinOddEvenBettingPool.BetType.ODD);

        vm.expectRevert("Ownable: caller is not the owner");
        vm.prank(user1);
        pool.pause();
    }

    // Test pool type assignment based on bet amount
    function testPoolTypeAssignment() public {
        // Small pool bet
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        BitcoinOddEvenBettingPool.Bet[] memory smallBets = pool.getUserBets(1, user1);
        assertEq(uint8(smallBets[0].poolType), uint8(BitcoinOddEvenBettingPool.PoolType.SMALL));

        // Large pool bet
        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, LARGE_BET_AMOUNT, address(0));

        BitcoinOddEvenBettingPool.Bet[] memory largeBets = pool.getUserBets(1, user2);
        assertEq(uint8(largeBets[0].poolType), uint8(BitcoinOddEvenBettingPool.PoolType.LARGE));
    }
}
