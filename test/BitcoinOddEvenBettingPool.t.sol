// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/core/Vault.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import "./mocks/MockUSDT.sol";
import {BitcoinOddEvenBettingPoolStorage} from "../src/storage/BitcoinOddEvenBettingPoolStorage.sol";

/**
 * @title OddEvenBettingPoolTest
 * @dev Comprehensive test contract for BitcoinOddEvenBettingPool.
 *      Utilizes Foundry's Test framework and a mock USDT token.
 *      Covers all major contract features: batch placing bets, referrals, round state transitions,
 *      reward claiming, admin controls, pausing, parameter management, and user stats.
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
    uint256 public constant PLATFORM_FEE_PERCENTAGE = 500; // 5%
    uint256 public constant REFERRAL_PERCENTAGE = 500; // 5%
    uint256 public constant SMALL_BET_AMOUNT = 50 * 10 ** 6; // 50 USDT
    uint256 public constant LARGE_BET_AMOUNT = 150 * 10 ** 6; // 150 USDT
    uint256 public constant PERCENTAGE_DENOMINATOR = 10000; // 100%
    uint256 public constant WINNER_PERCENTAGE = 9000; // 90%

    /**
     * @dev Sets up the test environment before each test:
     * - Deploys mock USDT token
     * - Deploys and initializes the betting pool contract
     * - Adds admin account
     * - Mints USDT to test users
     * - Approves pool to spend USDT for each user
     */
    function setUp() public {
        vm.startPrank(owner);
        Vault vault = new Vault();
        mockUSDT = new MockUSDT("Tether USD", "USDT", 6);
        pool = new BitcoinOddEvenBettingPool();
        pool.initialize(owner, address(mockUSDT), address(vault), PLATFORM_FEE_PERCENTAGE, REFERRAL_PERCENTAGE);
        pool.addAdmin(admin);
        vm.stopPrank();

        mockUSDT.mint(user1, 10000 * 10 ** 6);
        mockUSDT.mint(user2, 10000 * 10 ** 6);
        mockUSDT.mint(user3, 10000 * 10 ** 6);
        mockUSDT.mint(referrer, 10000 * 10 ** 6);

        vm.prank(user1);
        mockUSDT.approve(address(pool), type(uint256).max);
        vm.prank(user2);
        mockUSDT.approve(address(pool), type(uint256).max);
        vm.prank(user3);
        mockUSDT.approve(address(pool), type(uint256).max);
    }

    /**
     * @dev Tests the contract's initial state after deployment.
     */
    function testInitialization() public view {
        assertEq(pool.owner(), owner);
        assertEq(address(pool.usdtToken()), address(mockUSDT));
        assertEq(pool.platformFeePercentage(), PLATFORM_FEE_PERCENTAGE);
        assertEq(pool.referralPercentage(), REFERRAL_PERCENTAGE);
        assertEq(pool.currentRoundId(), 1);
        assertTrue(pool.admins(admin));

        // Check first round info
        (
            uint256 id,
            uint256 startTime,
            uint256 lockTime,
            uint256 resultTime,
            BitcoinOddEvenBettingPoolStorage.RoundState state,
            uint256 oddTotal,
            uint256 evenTotal,
            uint256 timeRemaining
        ) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPoolStorage.RoundState.BETTING));
        assertEq(lockTime - startTime, 15 minutes);
        assertEq(resultTime - startTime, 30 minutes);
        assertEq(oddTotal, 0);
        assertEq(evenTotal, 0);
        assertTrue(timeRemaining > 0);
    }

    /**
     * @dev Tests batch placing bets without a referrer.
     */
    function testPlaceBetsNoReferrer() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](2);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        betTypes[1] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user1);
        pool.placeBets(betTypes, 2, address(0));
        BitcoinOddEvenBettingPoolStorage.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets.length, 2);
        assertEq(bets[0].user, user1);
        assertEq(uint8(bets[0].betType), uint8(BitcoinOddEvenBettingPoolStorage.BetType.ODD));
        assertEq(bets[1].user, user1);
        assertEq(uint8(bets[1].betType), uint8(BitcoinOddEvenBettingPoolStorage.BetType.EVEN));
        assertEq(bets[0].referrer, address(0));
        assertEq(bets[1].referrer, address(0));

        // Check round totals
        (
            ,
            ,
            ,
            ,
            ,
            uint256 oddTotal,
            uint256 evenTotal,
            /* timeRemaining */
        ) = pool.getCurrentRound();

        assertEq(oddTotal, SMALL_BET_AMOUNT);
        assertEq(evenTotal, SMALL_BET_AMOUNT);
    }

    /**
     * @dev Tests batch placing bets with a referrer.
     */
    function testPlaceBetsWithReferrer() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](2);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        betTypes[1] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        (uint256 pendingRewardsBefore,,) = pool.getUserRewards(referrer);
        uint256 expectedReferralReward = (SMALL_BET_AMOUNT * 2 * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        vm.prank(user1);
        pool.placeBets(betTypes, 2, referrer);

        (uint256 pendingRewardsAfter,, uint256 referralRewards) = pool.getUserRewards(referrer);
        assertEq(pendingRewardsAfter - pendingRewardsBefore, expectedReferralReward);
        assertEq(referralRewards, expectedReferralReward);

        BitcoinOddEvenBettingPoolStorage.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets.length, 2);
        assertEq(bets[0].referrer, referrer);
        assertEq(bets[1].referrer, referrer);
    }

    /**
     * @dev Tests that a user cannot refer themselves in batch bet.
     */
    function testCannotSelfReferBatch() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.expectRevert("Cannot refer yourself");
        vm.prank(user1);
        pool.placeBets(betTypes, 1, user1);
    }
    /**
     * @dev Tests that referrer is only set on first non-zero referral, and cannot be changed later.
     */

    function testReferrerImmutableAfterFirstNonZero() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        // First bet, set referrer
        vm.prank(user1);
        pool.placeBets(betTypes, 1, referrer);
        // Try to change referrer in the second batch bet
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes2 = new BitcoinOddEvenBettingPoolStorage.BetType[](2);
        betTypes2[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        betTypes2[1] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        address anotherReferrer = address(99);
        vm.prank(user1);
        pool.placeBets(betTypes2, 2, anotherReferrer);
        BitcoinOddEvenBettingPoolStorage.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets[0].referrer, referrer);
        assertEq(bets[1].referrer, referrer);
        assertEq(bets[2].referrer, referrer);
    }

    /**
     * @dev Tests that if the first bet has zero address as referrer, no referrer is ever set.
     */
    function testFirstZeroReferrerRemainsZero() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        // First bet, no referrer
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        // Second bet, try to set a referrer
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes2 = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes2[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user1);
        pool.placeBets(betTypes2, 1, referrer);
        BitcoinOddEvenBettingPoolStorage.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets[0].referrer, address(0));
        assertEq(bets[1].referrer, address(0));
    }
    /**
     * @dev Tests batch placing bets with mismatched betTypes length and amount.
     */

    function testBatchBetTypesLengthMismatch() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](2);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        betTypes[1] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.expectRevert("betTypes length must match amount");
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
    }
    /**
     * @dev Tests batch placing bets with zero amount.
     */

    function testBatchBetZeroAmount() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](0);
        vm.expectRevert("Amount must be positive");
        vm.prank(user1);
        pool.placeBets(betTypes, 0, address(0));
    }
    /**
     * @dev Tests that betting is not allowed after lock time.
     */

    function testCannotPlaceBetsAfterLockTime() public {
        (,, uint256 lockTime,,,,,) = pool.getCurrentRound();
        vm.warp(lockTime + 1);
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        vm.expectRevert("Betting period has ended");
        pool.placeBets(betTypes, 1, address(0));
    }

    /**
     * @dev Tests locking a round by the owner.
     */
    function testLockRound() public {
        vm.prank(owner);
        pool.lockRound();
        (,,,, BitcoinOddEvenBettingPoolStorage.RoundState state,,,) = pool.getCurrentRound();
        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPoolStorage.RoundState.LOCKED));
    }

    /**
     * @dev Tests that an admin can lock the round.
     */
    function testAdminCanLockRound() public {
        vm.prank(admin);
        pool.lockRound();
        (,,,, BitcoinOddEvenBettingPoolStorage.RoundState state,,,) = pool.getCurrentRound();
        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPoolStorage.RoundState.LOCKED));
    }

    /**
     * @dev Tests that a non-admin cannot lock the round.
     */
    function testNonAdminCannotLockRound() public {
        vm.prank(user1);
        vm.expectRevert("Caller is not admin");
        pool.lockRound();
    }

    /**
     * @dev Tests submitting a result for a round.
     */
    function testSubmitResult() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user2);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice = 65432 * 10 ** 2; // digit sum: 20 (even)
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        (
            uint256 id,
            uint256 startTime,
            uint256 lockTime,
            uint256 resultTime2,
            uint256 settleTime,
            BitcoinOddEvenBettingPoolStorage.RoundState state,
            uint256 oddTotal,
            uint256 evenTotal,
            BitcoinOddEvenBettingPoolStorage.BetType result,
            uint256 bitcoinPriceResult,
            uint256 digitSum,
            bool isSettled
        ) = pool.getRoundInfo(1);

        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPoolStorage.RoundState.RESULTED));
        assertEq(uint256(result), uint256(BitcoinOddEvenBettingPoolStorage.BetType.EVEN));
        assertEq(bitcoinPriceResult, bitcoinPrice);
        assertEq(digitSum, 20);
        assertEq(isSettled, false);
    }

    /**
     * @dev Tests settling a round and creating a new round.
     */
    function testSettleRound() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        uint256 bitcoinPrice = 12345 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        (,,,, uint256 settleTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        (,,,,, BitcoinOddEvenBettingPoolStorage.RoundState state,,,,,, bool isSettled) = pool.getRoundInfo(1);
        assertEq(uint256(state), uint256(BitcoinOddEvenBettingPoolStorage.RoundState.SETTLED));
        assertEq(isSettled, true);
        assertEq(pool.currentRoundId(), 2);
    }

    /**
     * @dev Tests claiming rewards for a winning user.
     */
    function testClaimRewards() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user2);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice = 12345 * 10 ** 2; // digit sum: 15 (odd)
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        (,,,, uint256 settleTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        uint256 totalPool = SMALL_BET_AMOUNT * 2;
        uint256 winnerReward = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        (uint256 pendingRewards,,) = pool.getUserRewards(user1);
        assertEq(pendingRewards, winnerReward);
        uint256 user1BalanceBefore = mockUSDT.balanceOf(user1);

        vm.prank(user1);
        pool.claimRewards();

        uint256 user1BalanceAfter = mockUSDT.balanceOf(user1);
        assertEq(user1BalanceAfter - user1BalanceBefore, winnerReward);

        (uint256 pendingRewardsAfter, uint256 claimedRewards,) = pool.getUserRewards(user1);
        assertEq(pendingRewardsAfter, 0);
        assertEq(claimedRewards, winnerReward);
    }

    /**
     * @dev Tests that a losing user cannot claim rewards.
     */
    function testLoserCannotClaimRewards() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user2);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice = 12345 * 10 ** 2; // digit sum: 15 (odd)
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        (,,,, uint256 settleTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        (uint256 pendingRewards,,) = pool.getUserRewards(user2);
        assertEq(pendingRewards, 0);
        vm.prank(user2);
        vm.expectRevert("No rewards to claim");
        pool.claimRewards();
    }

    /**
     * @dev Tests referral rewards claiming for a referrer.
     */
    function testReferralRewardsClaiming() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, referrer);

        uint256 expectedReferralReward = (SMALL_BET_AMOUNT * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        (uint256 pendingRewards,, uint256 referralRewards) = pool.getUserRewards(referrer);
        assertEq(pendingRewards, expectedReferralReward);
        assertEq(referralRewards, expectedReferralReward);

        uint256 referrerBalanceBefore = mockUSDT.balanceOf(referrer);
        vm.prank(referrer);
        pool.claimRewards();

        uint256 referrerBalanceAfter = mockUSDT.balanceOf(referrer);
        assertEq(referrerBalanceAfter - referrerBalanceBefore, expectedReferralReward);

        (uint256 pendingRewardsAfter, uint256 claimedRewards, uint256 referralRewardsAfter) =
            pool.getUserRewards(referrer);
        assertEq(pendingRewardsAfter, 0);
        assertEq(claimedRewards, expectedReferralReward);
        assertEq(referralRewardsAfter, expectedReferralReward);
    }

    /**
     * @dev Tests setting the platform fee percentage by the owner.
     */
    function testSetPlatformFeePercentage() public {
        uint256 newFeePercentage = 600; // 6%
        vm.prank(owner);
        pool.setPlatformFeePercentage(newFeePercentage);
        assertEq(pool.platformFeePercentage(), newFeePercentage);
    }

    /**
     * @dev Tests that setting the platform fee percentage too high is not allowed.
     */
    function testCannotSetPlatformFeeTooHigh() public {
        vm.prank(owner);
        vm.expectRevert("Fee too high");
        pool.setPlatformFeePercentage(1100); // 11%
    }

    /**
     * @dev Tests setting the referral reward percentage by the owner.
     */
    function testSetReferralPercentage() public {
        uint256 newReferralPercentage = 300; // 3%
        vm.prank(owner);
        pool.setReferralPercentage(newReferralPercentage);
        assertEq(pool.referralPercentage(), newReferralPercentage);
    }

    /**
     * @dev Tests that total platform and referral fees cannot exceed the allowed maximum.
     */
    function testCannotSetTotalFeesTooHigh() public {
        vm.prank(owner);
        vm.expectRevert("Total fees too high");
        pool.setReferralPercentage(600);
    }

    /**
     * @dev Tests updating the round duration and verifies that new rounds use the updated duration.
     */
    function testSetRoundDuration() public {
        uint256 newDuration = 1 hours;
        vm.prank(owner);
        pool.setRoundDuration(newDuration);
        assertEq(pool.roundDuration(), newDuration);

        // Complete current round and check new round's duration
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2);
        (,,,, uint256 settleTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        (uint256 id, uint256 startTime, uint256 lockTime, uint256 resultTime2,,,,) = pool.getCurrentRound();
        assertEq(id, 2);
        assertEq(lockTime - startTime, 30 minutes);
        assertEq(resultTime2 - startTime, 1 hours);
    }

    /**
     * @dev Tests admin management: adding, removing, and permission checks.
     */
    function testAdminManagement() public {
        address newAdmin = address(101);
        vm.prank(owner);
        pool.addAdmin(newAdmin);
        assertTrue(pool.admins(newAdmin));

        vm.prank(newAdmin);
        pool.lockRound();

        vm.prank(owner);
        pool.removeAdmin(newAdmin);
        assertFalse(pool.admins(newAdmin));
        vm.prank(newAdmin);
        vm.expectRevert("Caller is not admin");
        pool.lockRound();
    }

    /**
     * @dev Tests pausing and unpausing the contract.
     */
    function testPauseAndUnpause() public {
        vm.prank(owner);
        pool.pause();

        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        vm.expectRevert("Pausable: paused");
        pool.placeBets(betTypes, 1, address(0));

        vm.prank(owner);
        pool.unpause();

        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        BitcoinOddEvenBettingPoolStorage.Bet[] memory bets = pool.getUserBets(1, user1);
        assertEq(bets.length, 1);
    }

    /**
     * @dev Tests withdrawing platform fees by the owner.
     */
    function testWithdrawPlatformFees() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user2);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        uint256 bitcoinPrice = 12345 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);
        (,,,, uint256 settleTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        uint256 totalBets = SMALL_BET_AMOUNT * 2;
        uint256 expectedFees = (totalBets * PLATFORM_FEE_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        assertEq(pool.totalPlatformFees(), expectedFees);

        uint256 ownerBalanceBefore = mockUSDT.balanceOf(owner);
        vm.prank(owner);
        pool.withdrawPlatformFees(0);

        uint256 ownerBalanceAfter = mockUSDT.balanceOf(owner);
        assertEq(ownerBalanceAfter - ownerBalanceBefore, expectedFees);
        assertEq(pool.totalPlatformFees(), 0);
    }

    /**
     * @dev Tests emergency withdrawal functionality for the owner.
     *      This will always revert as per the contract implementation.
     */
    function testEmergencyWithdraw() public {
        vm.prank(owner);
        vm.expectRevert("Not implemented: use withdrawPlatformFees or vault admin.");
        pool.emergencyWithdraw(address(mockUSDT));
    }

    /**
     * @dev Tests retrieving the number of bettors for a round.
     */
    function testGetRoundBettorCount() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user2);
        pool.placeBets(betTypes, 1, address(0));
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user3);
        pool.placeBets(betTypes, 1, address(0));
        assertEq(pool.getRoundBettorCount(1), 3);
    }

    /**
     * @dev Tests retrieving the total bet amount for a round.
     */
    function testGetRoundTotalBets() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user2);
        pool.placeBets(betTypes, 1, address(0));
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user3);
        pool.placeBets(betTypes, 1, address(0));
        uint256 expectedTotal = SMALL_BET_AMOUNT + SMALL_BET_AMOUNT + SMALL_BET_AMOUNT;
        assertEq(pool.getRoundTotalBets(1), expectedTotal);
    }

    /**
     * @dev Tests multiple rounds and verifies correct round transitions and data resets.
     */
    function testMultipleRounds() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2);
        (,,,, uint256 settleTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        assertEq(pool.currentRoundId(), 2);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user2);
        pool.placeBets(betTypes, 1, address(0));

        (
            uint256 id,
            ,
            ,
            ,
            ,
            uint256 oddTotal,
            uint256 evenTotal,
            /* timeRemaining */
        ) = pool.getCurrentRound();

        assertEq(id, 2);
        assertEq(oddTotal, 0);
        assertEq(evenTotal, SMALL_BET_AMOUNT);
    }

    /**
     * @dev Tests digit sum calculation for various Bitcoin prices and verifies result type.
     */
    function testDigitSumCalculation() public {
        // Round 1: ODD
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice1 = 12345 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice1);
        (,,,,,,,, BitcoinOddEvenBettingPoolStorage.BetType result1, uint256 price1, uint256 digitSum1,) =
            pool.getRoundInfo(1);
        assertEq(uint8(result1), uint8(BitcoinOddEvenBettingPoolStorage.BetType.ODD));
        assertEq(price1, bitcoinPrice1);
        assertEq(digitSum1, 15);

        // Round 2: ODD
        vm.prank(owner);
        pool.settleRound();
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice2 = 98765 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice2);
        (,,,,,,,, BitcoinOddEvenBettingPoolStorage.BetType result2, uint256 price2, uint256 digitSum2,) =
            pool.getRoundInfo(2);
        assertEq(uint8(result2), uint8(BitcoinOddEvenBettingPoolStorage.BetType.ODD));
        assertEq(price2, bitcoinPrice2);
        assertEq(digitSum2, 35);

        // Round 3: EVEN
        vm.prank(owner);
        pool.settleRound();
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice3 = 24680 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice3);
        (,,,,,,,, BitcoinOddEvenBettingPoolStorage.BetType result3, uint256 price3, uint256 digitSum3,) =
            pool.getRoundInfo(3);
        assertEq(uint8(result3), uint8(BitcoinOddEvenBettingPoolStorage.BetType.EVEN));
        assertEq(price3, bitcoinPrice3);
        assertEq(digitSum3, 20);
    }

    /**
     * @dev Tests user statistics tracking across multiple rounds.
     */
    function testUserStats() public {
        // Round 1: user1 wins
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2);
        (,,,, uint256 settleTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        // Round 2: user1 loses
        vm.prank(user1);
        pool.placeBets(betTypes, 1, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, resultTime,,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(24680 * 10 ** 2);
        (,,,, settleTime,,,,,,,) = pool.getRoundInfo(2);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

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
        uint256 expectedWinAmount = (SMALL_BET_AMOUNT * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        assertEq(totalWinAmount, expectedWinAmount);
        assertEq(totalLosses, 1);
        assertEq(totalReferrals, 0);
        assertEq(totalReferralRewards, 0);
    }

    /**
     * @dev Tests referrer statistics tracking.
     */
    function testReferrerStats() public {
        BitcoinOddEvenBettingPoolStorage.BetType[] memory betTypes = new BitcoinOddEvenBettingPoolStorage.BetType[](1);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.ODD;
        vm.prank(user1);
        pool.placeBets(betTypes, 1, referrer);
        betTypes[0] = BitcoinOddEvenBettingPoolStorage.BetType.EVEN;
        vm.prank(user2);
        pool.placeBets(betTypes, 1, referrer);

        (
            uint256 totalBets,
            uint256 totalBetAmount,
            uint256 totalWins,
            uint256 totalWinAmount,
            uint256 totalLosses,
            uint256 totalReferrals,
            uint256 totalReferralRewards
        ) = pool.getUserStats(referrer);
        assertEq(totalBets, 0);
        assertEq(totalBetAmount, 0);
        assertEq(totalWins, 0);
        assertEq(totalWinAmount, 0);
        assertEq(totalLosses, 0);
        assertEq(totalReferrals, 2);
        uint256 expectedReferralRewards = (SMALL_BET_AMOUNT * 2 * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        assertEq(totalReferralRewards, expectedReferralRewards);
    }
}
