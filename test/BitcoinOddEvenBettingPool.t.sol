// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import "./mocks/MockUSDT.sol";

/**
 * @title OddEvenBettingPoolTest
 * @dev Test contract for BitcoinOddEvenBettingPool.
 *      Uses Foundry's Test framework and a mock USDT token.
 *      Covers all major features: placing bets, referrals, round state, rewards, admin, pausing, and more.
 */
contract OddEvenBettingPoolTest is Test {
    BitcoinOddEvenBettingPool public pool;
    MockUSDT public mockUSDT;

    // Test accounts
    address public owner = address(1);
    address public admin = address(100);
    address public user1 = address(2);
    address public user2 = address(3);
    address public user3 = address(4);
    address public referrer = address(5);

    // Constants for testing
    uint256 public constant POOL_THRESHOLD = 100 * 10 ** 6; // 100 USDT with 6 decimals
    uint256 public constant PLATFORM_FEE_PERCENTAGE = 500; // 5%
    uint256 public constant REFERRAL_PERCENTAGE = 500; // 5%
    uint256 public constant SMALL_BET_AMOUNT = 50 * 10 ** 6; // 50 USDT
    uint256 public constant LARGE_BET_AMOUNT = 150 * 10 ** 6; // 150 USDT
    uint256 public constant PERCENTAGE_DENOMINATOR = 10000; // 100%
    uint256 public constant WINNER_PERCENTAGE = 9000; // 90%

    /**
     * @dev Sets up the test environment:
     * - Deploys mock USDT token
     * - Deploys and initializes the betting pool contract
     * - Adds admin
     * - Mints USDT to test users
     * - Approves pool to spend USDT for each user
     */
    function setUp() public {
        // Deploy with owner account
        vm.startPrank(owner);

        // Deploy mock USDT token
        mockUSDT = new MockUSDT("Tether USD", "USDT", 6);

        // Deploy BitcoinOddEvenBettingPool using proxy pattern
        pool = new BitcoinOddEvenBettingPool();

        // Initialize the pool with correct parameters
        pool.initialize(owner, address(mockUSDT), PLATFORM_FEE_PERCENTAGE, REFERRAL_PERCENTAGE);
        // Add admin
        pool.addAdmin(admin);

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

    /**
     * @dev Tests initial contract state after deployment.
     */
    function testInitialization() public view {
        assertEq(pool.owner(), owner);
        assertEq(address(pool.usdtToken()), address(mockUSDT));
        assertEq(pool.platformFeePercentage(), PLATFORM_FEE_PERCENTAGE);
        assertEq(pool.referralPercentage(), REFERRAL_PERCENTAGE);
        assertEq(pool.currentRoundId(), 1);
        assertTrue(pool.admins(admin));

        // Check first round was created
        (
            uint256 id,
            uint256 startTime,
            uint256 lockTime,
            uint256 resultTime,
            BitcoinOddEvenBettingPool.RoundState state,
            ,
            ,
            ,
            ,
            uint256 timeRemaining
        ) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPool.RoundState.BETTING));
        assertEq(lockTime - startTime, 15 minutes); // Half of round duration
        assertEq(resultTime - startTime, 30 minutes); // Full round duration
        assertTrue(timeRemaining > 0);
    }

    /**
     * @dev Tests placing a bet without referrer.
     */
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
        (
            ,
            ,
            ,
            ,
            ,
            uint256 smallPoolOddTotal,
            uint256 smallPoolEvenTotal,
            uint256 largePoolOddTotal,
            uint256 largePoolEvenTotal,
        ) = pool.getCurrentRound();

        assertEq(smallPoolOddTotal, SMALL_BET_AMOUNT);
        assertEq(smallPoolEvenTotal, 0);
        assertEq(largePoolOddTotal, 0);
        assertEq(largePoolEvenTotal, 0);
    }

    /**
     * @dev Tests placing a bet with a referrer.
     */
    function testPlaceBetWithReferrer() public {
        // Get referrer's rewards before
        (uint256 pendingRewardsBefore,,) = pool.getUserRewards(referrer);
        uint256 expectedReferralReward = (SMALL_BET_AMOUNT * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, referrer);

        // Check referral reward was added to pending rewards
        (uint256 pendingRewardsAfter, uint256 claimedRewards, uint256 referralRewards) = pool.getUserRewards(referrer);
        assertEq(pendingRewardsAfter - pendingRewardsBefore, expectedReferralReward);
        assertEq(referralRewards, expectedReferralReward);
        assertEq(claimedRewards, 0);

        // Verify bet details
        BitcoinOddEvenBettingPool.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets[0].referrer, referrer);
    }

    /**
     * @dev Tests that a user cannot refer themselves.
     */
    function testCannotSelfRefer() public {
        vm.expectRevert("Cannot refer yourself");
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, user1);
    }

    /**
     * @dev Tests that betting is not allowed after lock time.
     */
    function testCannotPlaceBetAfterLockTime() public {
        // Get current round info
        (,, uint256 lockTime,,,,,,,) = pool.getCurrentRound();

        // Warp to after lock time
        vm.warp(lockTime + 1);

        // Attempt to place bet
        vm.prank(user1);
        vm.expectRevert("Betting period has ended");
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));
    }

    /**
     * @dev Tests locking a round by owner.
     */
    function testLockRound() public {
        vm.prank(owner);
        pool.lockRound();

        // Verify round state
        (,,,, BitcoinOddEvenBettingPool.RoundState state,,,,,) = pool.getCurrentRound();
        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPool.RoundState.LOCKED));
    }
    /**
     * @dev Tests that admin can lock a round.
     */

    function testAdminCanLockRound() public {
        vm.prank(admin);
        pool.lockRound();
        // Verify round state
        (,,,, BitcoinOddEvenBettingPool.RoundState state,,,,,) = pool.getCurrentRound();

        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPool.RoundState.LOCKED));
    }

    /**
     * @dev Tests that non-admin cannot lock a round.
     */
    function testNonAdminCannotLockRound() public {
        vm.prank(user1);
        vm.expectRevert("Caller is not admin");
        pool.lockRound();
    }

    /**
     * @dev Tests submitting result for a round with a given Bitcoin price.
     */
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
        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();

        // Warp to after result time
        vm.warp(resultTime + 1);

        // Bitcoin price with even digit sum: 65432 (sum = 20)
        uint256 bitcoinPrice = 65432 * 10 ** 2; // With 2 decimals precision
        // Submit result
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        // Verify round state and result
        (
            uint256 id,
            ,
            ,
            ,
            ,
            BitcoinOddEvenBettingPool.RoundState state,
            ,
            ,
            ,
            ,
            BitcoinOddEvenBettingPool.BetType result,
            uint256 bitcoinPriceResult,
            uint256 digitSum,
            bool isSettled
        ) = pool.getRoundInfo(1);

        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPool.RoundState.RESULTED));
        assertEq(uint256(result), uint256(BitcoinOddEvenBettingPool.BetType.EVEN)); // 20 is even
        assertEq(bitcoinPriceResult, bitcoinPrice);
        assertEq(digitSum, 20); // 6+5+4+3+2 = 20
        assertEq(isSettled, false);
    }

    // Test settling a round and creating a new one
    function testSettleRound() public {
        // Place bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));
        // Lock round
        vm.prank(owner);
        pool.lockRound();

        // Get result time
        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();

        // Warp to after result time
        vm.warp(resultTime + 1);

        // Bitcoin price with odd digit sum: 12345 (sum = 15, odd)
        uint256 bitcoinPrice = 12345 * 10 ** 2; // With 2 decimals precision
        // Submit result
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        // Get settle time from round info
        (,,,, uint256 settleTime,,,,,,,,,) = pool.getRoundInfo(1);

        // Warp to after settle time
        vm.warp(settleTime + 1);

        // Settle round
        vm.prank(owner);
        pool.settleRound();

        // Verify round state
        (,,,,, BitcoinOddEvenBettingPool.RoundState state,,,,,,,, bool isSettled) = pool.getRoundInfo(1);

        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPool.RoundState.SETTLED));
        assertEq(isSettled, true);

        // Verify new round was created
        assertEq(pool.currentRoundId(), 2);
    }

    // Test claiming rewards
    function testClaimRewards() public {
        // Setup a complete round with bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));

        // Lock round
        vm.prank(owner);
        pool.lockRound();

        // Get result time
        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();

        // Warp to after result time
        vm.warp(resultTime + 1);

        // Bitcoin price with odd digit sum: 12345 (sum = 15, odd)
        uint256 bitcoinPrice = 12345 * 10 ** 2;
        // Submit result as ODD
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        // Get settle time
        (,,,, uint256 settleTime,,,,,,,,,) = pool.getRoundInfo(1);

        // Warp to after settle time
        vm.warp(settleTime + 1);

        // Settle round
        vm.prank(owner);
        pool.settleRound();

        // Check user1's pending rewards
        (uint256 pendingRewards,,) = pool.getUserRewards(user1);
        // Calculate expected reward
        uint256 totalPool = SMALL_BET_AMOUNT * 2; // Both users bet 50 USDT
        uint256 platformFee = (totalPool * PLATFORM_FEE_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        uint256 winnerReward = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        // User1 is the only winner, gets all the winner reward
        assertEq(pendingRewards, winnerReward);
        // Claim reward for user1 (winner)
        uint256 user1BalanceBefore = mockUSDT.balanceOf(user1);

        vm.prank(user1);
        pool.claimRewards();

        // Verify reward was paid
        uint256 user1BalanceAfter = mockUSDT.balanceOf(user1);
        assertEq(user1BalanceAfter - user1BalanceBefore, winnerReward);

        // Verify rewards were updated
        (uint256 pendingRewardsAfter, uint256 claimedRewards,) = pool.getUserRewards(user1);
        assertEq(pendingRewardsAfter, 0);
        assertEq(claimedRewards, winnerReward);
    }

    // Test that losers cannot claim rewards
    function testLoserCannotClaimRewards() public {
        // Setup a complete round with bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));

        // Lock, result, and settle the round
        vm.prank(owner);
        pool.lockRound();

        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        // Bitcoin price with odd digit sum: 12345 (sum = 15, odd)
        uint256 bitcoinPrice = 12345 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        (,,,, uint256 settleTime,,,,,,,,,) = pool.getRoundInfo(1);

        vm.warp(settleTime + 1);

        vm.prank(owner);
        pool.settleRound();

        // Check user2's pending rewards (loser)
        (uint256 pendingRewards,,) = pool.getUserRewards(user2);
        assertEq(pendingRewards, 0);
        // Try to claim reward for user2 (loser)
        vm.prank(user2);
        vm.expectRevert("No rewards to claim");
        pool.claimRewards();
    }

    // Test referral rewards claiming
    function testReferralRewardsClaiming() public {
        // Place bet with referrer
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, referrer);

        // Calculate expected referral reward
        uint256 expectedReferralReward = (SMALL_BET_AMOUNT * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        // Check referrer's pending rewards
        (uint256 pendingRewards,, uint256 referralRewards) = pool.getUserRewards(referrer);
        assertEq(pendingRewards, expectedReferralReward);
        assertEq(referralRewards, expectedReferralReward);

        // Claim referral rewards
        uint256 referrerBalanceBefore = mockUSDT.balanceOf(referrer);
        vm.prank(referrer);
        pool.claimRewards();

        // Verify reward was paid
        uint256 referrerBalanceAfter = mockUSDT.balanceOf(referrer);
        assertEq(referrerBalanceAfter - referrerBalanceBefore, expectedReferralReward);
        // Verify rewards were updated
        (uint256 pendingRewardsAfter, uint256 claimedRewards, uint256 referralRewardsAfter) =
            pool.getUserRewards(referrer);
        assertEq(pendingRewardsAfter, 0);
        assertEq(claimedRewards, expectedReferralReward);
        assertEq(referralRewardsAfter, expectedReferralReward);
    }

    // Test setting platform fee percentage
    function testSetPlatformFeePercentage() public {
        uint256 newFeePercentage = 600; // 6%

        vm.prank(owner);
        pool.setPlatformFeePercentage(newFeePercentage);

        assertEq(pool.platformFeePercentage(), newFeePercentage);
    }

    // Test that platform fee percentage cannot be set too high
    function testCannotSetPlatformFeeTooHigh() public {
        vm.prank(owner);
        vm.expectRevert("Fee too high");
        pool.setPlatformFeePercentage(1100); // 11%
    }

    // Test setting referral percentage
    function testSetReferralPercentage() public {
        uint256 newReferralPercentage = 300; // 3%

        vm.prank(owner);
        pool.setReferralPercentage(newReferralPercentage);

        assertEq(pool.referralPercentage(), newReferralPercentage);
    }
    // Test that total fees cannot exceed limit

    function testCannotSetTotalFeesTooHigh() public {
        // Current platform fee is 5%, try to set referral to 6%
        vm.prank(owner);
        vm.expectRevert("Total fees too high");
        pool.setReferralPercentage(600);
    }
    // Test setting round duration

    function testSetRoundDuration() public {
        uint256 newDuration = 1 hours;
        vm.prank(owner);
        pool.setRoundDuration(newDuration);
        assertEq(pool.roundDuration(), newDuration);
        // Complete current round
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2);
        (,,,, uint256 settleTime,,,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();
        // Check new round has the updated duration
        (uint256 id, uint256 startTime, uint256 lockTime, uint256 resultTime2,,,,,, uint256 timeRemaining) =
            pool.getCurrentRound();
        assertEq(id, 2);
        assertEq(lockTime - startTime, 30 minutes); // Half of new duration
        assertEq(resultTime2 - startTime, 1 hours); // Full new duration
    }
    // Test admin management

    function testAdminManagement() public {
        // Add a new admin
        address newAdmin = address(101);
        vm.prank(owner);
        pool.addAdmin(newAdmin);
        assertTrue(pool.admins(newAdmin));
        // New admin should be able to lock round
        vm.prank(newAdmin);
        pool.lockRound();
        // Remove admin
        vm.prank(owner);
        pool.removeAdmin(newAdmin);
        assertFalse(pool.admins(newAdmin));
        // Removed admin should not be able to lock round
        vm.prank(newAdmin);
        vm.expectRevert("Caller is not admin");
        pool.lockRound();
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

    // Test withdrawing platform fees
    function testWithdrawPlatformFees() public {
        // Setup a complete round with bets
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));
        // Lock, result, and settle the round
        vm.prank(owner);
        pool.lockRound();

        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        // Bitcoin price with odd digit sum: 12345 (sum = 15, odd)
        uint256 bitcoinPrice = 12345 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        (,,,, uint256 settleTime,,,,,,,,,) = pool.getRoundInfo(1);

        vm.warp(settleTime + 1);

        vm.prank(owner);
        pool.settleRound();

        // Calculate expected platform fees
        uint256 totalBets = SMALL_BET_AMOUNT * 2;
        uint256 expectedFees = (totalBets * PLATFORM_FEE_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        // Verify platform fees
        assertEq(pool.totalPlatformFees(), expectedFees);

        // Withdraw platform fees
        uint256 ownerBalanceBefore = mockUSDT.balanceOf(owner);

        vm.prank(owner);
        pool.withdrawPlatformFees(0); // 0 means withdraw all

        // Verify fees were withdrawn
        uint256 ownerBalanceAfter = mockUSDT.balanceOf(owner);
        assertEq(ownerBalanceAfter - ownerBalanceBefore, expectedFees);
        assertEq(pool.totalPlatformFees(), 0);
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

        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2); // Odd result
        (,,,, uint256 settleTime,,,,,,,,,) = pool.getRoundInfo(1);

        vm.warp(settleTime + 1);

        vm.prank(owner);
        pool.settleRound();

        // Round 2
        assertEq(pool.currentRoundId(), 2);

        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));

        // Verify round 2 data
        (
            uint256 id,
            ,
            ,
            ,
            ,
            uint256 smallPoolOddTotal,
            uint256 smallPoolEvenTotal,
            uint256 largePoolOddTotal,
            uint256 largePoolEvenTotal,
        ) = pool.getCurrentRound();

        assertEq(id, 2);
        assertEq(smallPoolOddTotal, 0);
        assertEq(smallPoolEvenTotal, SMALL_BET_AMOUNT);
        assertEq(largePoolOddTotal, 0);
        assertEq(largePoolEvenTotal, 0);
    }

    // Test digit sum calculation with different Bitcoin prices
    function testDigitSumCalculation() public {
        // Place bet
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));

        vm.prank(owner);
        pool.lockRound();

        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        // Test case 1: 12345 (sum = 15, odd)
        uint256 bitcoinPrice1 = 12345 * 10 ** 2;
        vm.prank(owner);

        pool.submitResult(bitcoinPrice1);

        (,,,,,,,,,, BitcoinOddEvenBettingPool.BetType result, uint256 price, uint256 digitSum,) = pool.getRoundInfo(1);

        assertEq(uint256(result), uint256(BitcoinOddEvenBettingPool.BetType.ODD));
        assertEq(price, bitcoinPrice1);
        assertEq(digitSum, 15); // 1+2+3+4+5 = 15
        // Reset for next test
        vm.prank(owner);
        pool.settleRound();
        // Start new round
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, resultTime,,,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        // Test case 2: 98765 (sum = 35, odd)
        uint256 bitcoinPrice2 = 98765 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice2);
        (,,,,,,,,,, result, price, digitSum,) = pool.getRoundInfo(2);
        assertEq(uint256(result), uint256(BitcoinOddEvenBettingPool.BetType.ODD));
        assertEq(price, bitcoinPrice2);
        assertEq(digitSum, 35); // 9+8+7+6+5 = 35
        // Reset for next test
        vm.prank(owner);
        pool.settleRound();
        // Start new round
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, resultTime,,,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        // Test case 3: 24680 (sum = 20, even)
        uint256 bitcoinPrice3 = 24680 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice3);
        (,,,,,,,,,, result, price, digitSum,) = pool.getRoundInfo(3);
        assertEq(uint256(result), uint256(BitcoinOddEvenBettingPool.BetType.EVEN));
        assertEq(price, bitcoinPrice3);
        assertEq(digitSum, 20); // 2+4+6+8+0 = 20
    }
    // Test placing bets with different amounts

    function testPlaceBetsWithDifferentAmounts() public {
        // Place a small bet
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));
        // Place a large bet
        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, LARGE_BET_AMOUNT, address(0));
        // Verify bets were placed in correct pools
        BitcoinOddEvenBettingPool.Bet[] memory user1Bets = pool.getUserBets(1, user1);
        BitcoinOddEvenBettingPool.Bet[] memory user2Bets = pool.getUserBets(1, user2);

        assertEq(uint8(user1Bets[0].poolType), uint8(BitcoinOddEvenBettingPool.PoolType.SMALL));
        assertEq(uint8(user2Bets[0].poolType), uint8(BitcoinOddEvenBettingPool.PoolType.LARGE));
        // Verify round totals
        (
            ,
            ,
            ,
            ,
            ,
            uint256 smallPoolOddTotal,
            uint256 smallPoolEvenTotal,
            uint256 largePoolOddTotal,
            uint256 largePoolEvenTotal,
        ) = pool.getCurrentRound();

        assertEq(smallPoolOddTotal, SMALL_BET_AMOUNT);
        assertEq(smallPoolEvenTotal, 0);
        assertEq(largePoolOddTotal, 0);
        assertEq(largePoolEvenTotal, LARGE_BET_AMOUNT);
    }

    // Test user stats tracking
    function testUserStats() public {
        // Place bets in multiple rounds
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));
        // Complete round 1 with ODD result (user1 wins)
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2); // Odd result
        (,,,, uint256 settleTime,,,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();
        // Round 2 - user1 loses
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, resultTime,,,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(24680 * 10 ** 2); // Even result
        (,,,, settleTime,,,,,,,,,) = pool.getRoundInfo(2);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();
        // Check user stats
        (
            uint256 totalBets,
            uint256 totalBetAmount,
            uint256 totalWins,
            uint256 totalWinAmount,
            uint256 totalLosses,
            uint256 totalReferrals,
            uint256 totalReferralRewards
        ) = pool.getUserStats(user1);
        assertEq(totalBets, 2);
        assertEq(totalBetAmount, SMALL_BET_AMOUNT * 2);
        assertEq(totalWins, 1);
        // Calculate expected win amount (90% of the pool)
        uint256 expectedWinAmount = (SMALL_BET_AMOUNT * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        assertEq(totalWinAmount, expectedWinAmount);
        assertEq(totalLosses, 1);
        assertEq(totalReferrals, 0);
        assertEq(totalReferralRewards, 0);
    }
    // Test referrer stats tracking

    function testReferrerStats() public {
        // Place bets with referrer
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, referrer);
        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT, referrer);
        // Check referrer stats
        (
            uint256 totalBets,
            uint256 totalBetAmount,
            uint256 totalWins,
            uint256 totalWinAmount,
            uint256 totalLosses,
            uint256 totalReferrals,
            uint256 totalReferralRewards
        ) = pool.getUserStats(referrer);
        assertEq(totalBets, 0); // Referrer didn't place bets
        assertEq(totalBetAmount, 0);
        assertEq(totalWins, 0);
        assertEq(totalWinAmount, 0);
        assertEq(totalLosses, 0);
        assertEq(totalReferrals, 2); // Referred 2 bets
        // Calculate expected referral rewards
        uint256 expectedReferralRewards = (SMALL_BET_AMOUNT * 2 * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        assertEq(totalReferralRewards, expectedReferralRewards);
    }
    // Test leaderboard functionality

    function testLeaderboard() public {
        // Setup multiple users with different bet patterns
        vm.prank(user1);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, SMALL_BET_AMOUNT, address(0));
        vm.prank(user2);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.EVEN, SMALL_BET_AMOUNT * 2, address(0));
        vm.prank(user3);
        pool.placeBet(BitcoinOddEvenBettingPool.BetType.ODD, LARGE_BET_AMOUNT, address(0));
        // Complete round with ODD result
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2); // Odd result
        (,,,, uint256 settleTime,,,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();
        // Get top bettors by volume
        (address[] memory topBettors, uint256[] memory volumes) = pool.getTopBettorsByVolume(3);
        // Verify order: user3 (150 USDT), user2 (100 USDT), user1 (50 USDT)
        assertEq(topBettors[0], user3);
        assertEq(topBettors[1], user2);
        assertEq(topBettors[2], user1);
        assertEq(volumes[0], LARGE_BET_AMOUNT);
        assertEq(volumes[1], SMALL_BET_AMOUNT * 2);
        assertEq(volumes[2], SMALL_BET_AMOUNT);
        // Get top winners
        (address[] memory topWinners, uint256[] memory winAmounts) = pool.getTopWinners(3);
        // Only user1 and user3 won (ODD result)
        assertTrue(topWinners[0] == user3 || topWinners[1] == user3);
        assertTrue(topWinners[0] == user1 || topWinners[1] == user1);
        // user3 should have won more than user1
        if (topWinners[0] == user3) {
            assertTrue(winAmounts[0] > winAmounts[1]);
        } else {
            assertTrue(winAmounts[1] > winAmounts[0]);
        }
    }
}
