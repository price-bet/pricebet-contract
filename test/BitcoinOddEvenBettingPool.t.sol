// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/core/Vault.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import "./mocks/MockUSDT.sol";
import {BitcoinOddEvenBettingPoolStorage} from "../src/storage/BitcoinOddEvenBettingPoolStorage.sol";
import {CommonStorage} from "../src/storage/CommonStorage.sol";

/**
 * @title BitcoinOddEvenBettingPool
 * @dev Comprehensive test contract for BitcoinOddEvenBettingPool.
 *      Utilizes Foundry's Test framework and a mock USDT token.
 *      Covers all major contract features: batch placing bets, referrals, round state transitions,
 *      reward claiming, admin controls, pausing, parameter management, and user stats.
 */
contract BitcoinOddEvenBettingPoolTest is Test {
    BitcoinOddEvenBettingPool public pool;
    MockUSDT public mockUSDT;
    Vault public vault;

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
    uint256 public constant SMALL_BET_AMOUNT = 5 * 10 ** 6; // 5 USDT (matching minBetAmount)
    uint256 public constant LARGE_BET_AMOUNT = 100 * 10 ** 6; // 100 USDT
    uint256 public constant PERCENTAGE_DENOMINATOR = 10000; // 100%
    uint256 public constant WINNER_PERCENTAGE = 9000; // 90%
    uint256 public constant minBetAmount = 5 * 10 ** 6; // 5 USDT
    // BetType enum for testing

    enum BetType {
        ODD,
        EVEN
    }
    /**
     * @notice Sets up the test environment before each test.
     * @dev
     * - Deploys mock USDT and Vault contracts.
     * - Deploys and initializes the betting pool contract.
     * - Funds and approves the Vault via the pool contract as poolManager.
     * - Adds admin account.
     * - Mints USDT to test users and approves the Vault for each user.
     */

    function setUp() public {
        vm.startPrank(owner);
        // Deploy contracts
        vault = new Vault();
        mockUSDT = new MockUSDT("Tether USD", "USDT", 6);
        pool = new BitcoinOddEvenBettingPool();
        // Mint USDT to owner for pool initialization
        mockUSDT.mint(owner, 10000 * 10 ** 6);
        // Initialize Vault with mockUSDT and pool as poolManager
        vault.initialize(address(mockUSDT), address(pool));
        pool.initialize(
            owner, address(mockUSDT), address(vault), PLATFORM_FEE_PERCENTAGE, REFERRAL_PERCENTAGE, minBetAmount
        );
        // Add admin
        pool.addAdmin(admin);
        vm.stopPrank();

        // Mint USDT to test users and approve Vault for betting
        address[4] memory accounts = [user1, user2, user3, referrer];
        for (uint256 i = 0; i < accounts.length; i++) {
            mockUSDT.mint(accounts[i], 10000 * 10 ** 6);

            vm.prank(accounts[i]);
            mockUSDT.approve(address(vault), type(uint256).max);
        }
    }

    /**
     * @dev Tests the contract's initial state after deployment.
     */
    function testInitialization() public view {
        assertEq(pool.owner(), owner);
        assertEq(address(pool.usdtToken()), address(mockUSDT));
        assertEq(pool.platformFeePercentage(), PLATFORM_FEE_PERCENTAGE);
        assertEq(pool.referralBetPercentage(), REFERRAL_PERCENTAGE);
        assertEq(pool.currentRoundId(), 1);
        assertTrue(pool.admins(admin));

        // Check first round info
        (
            uint256 id,
            uint256 startTime,
            uint256 lockTime,
            uint256 resultTime,
            uint8 status,
            uint256 oddTotal,
            uint256 evenTotal
        ) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(status, 0); // BETTING = 0
        assertEq(lockTime - startTime, 15 minutes);
        assertEq(resultTime - startTime, 30 minutes);
        assertEq(oddTotal, 0);
        assertEq(evenTotal, 0);
    }

    /**
     * @dev Tests batch placing bets without a referrer.
     */
    function testPlaceBetsNoReferrer() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](2);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        bets[1] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        CommonStorage.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 2);

        // Check round totals
        (,,,,, uint256 oddTotal, uint256 evenTotal) = pool.getCurrentRound();

        assertEq(oddTotal, SMALL_BET_AMOUNT);
        assertEq(evenTotal, SMALL_BET_AMOUNT);
    }

    /**
     * @dev Tests placing bets with a referrer and verifies referral relationship is recorded.
     */
    function testPlaceBetsWithReferrer() public {
        // User2 places bets with referrer
        vm.prank(user2);
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](2);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0});
        bets[1] = CommonStorage.Bet({betCounts: 1, betValue: 0});

        pool.placeBets(bets, referrer);

        // Simulate round end and settlement
        vm.prank(owner);
        pool.lockRound();
        // Get result submission time and advance to that time
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        // Submit result (assuming result is odd - corresponding to betValue 0 winning)
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2); // Sum of digits is 15, which is odd
        // Get settlement time and advance to that time
        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        // Settle the round
        vm.prank(owner);
        pool.settleRound();

        (uint256 pendingRewards,,,, uint256 referralBetReward) = pool.getUserRewards(referrer);

        uint256 expectedReward = (SMALL_BET_AMOUNT * 2 * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        assertEq(referralBetReward, expectedReward);
        assertEq(pendingRewards, expectedReward);
    }

    /**
     * @dev Tests that a user cannot refer themselves in batch bet.
     */
    function testCannotSelfReferBatch() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD

        vm.expectRevert("Cannot refer yourself");
        vm.prank(user1);
        pool.placeBets(bets, user1);
    }
    /**
     * @dev Tests that referrer is only set on first non-zero referral, and cannot be changed later.
     */

    function testReferrerImmutableAfterFirstNonZero() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD

        // First bet, set referrer
        vm.prank(user1);
        pool.placeBets(bets, referrer);
        // Try to change referrer in the second batch bet
        CommonStorage.Bet[] memory bets2 = new CommonStorage.Bet[](2);
        bets2[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        bets2[1] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        address anotherReferrer = address(99);
        vm.prank(user1);
        pool.placeBets(bets2, anotherReferrer);

        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2);
        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        (uint256 pendingRewards,,,,) = pool.getUserRewards(referrer);
        (uint256 pendingRewardsAnother,,,,) = pool.getUserRewards(anotherReferrer);
        assertTrue(pendingRewards > 0);
        assertEq(pendingRewardsAnother, 0);
    }

    /**
     * @dev Tests that if the first bet has zero address as referrer, no referrer is ever set.
     */
    function testFirstZeroReferrerRemainsZero() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD

        // First bet, no referrer
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        // Second bet, try to set a referrer
        CommonStorage.Bet[] memory bets2 = new CommonStorage.Bet[](1);
        bets2[0] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN

        vm.prank(user1);
        pool.placeBets(bets2, referrer);

        (uint256 pendingRewards,,,,) = pool.getUserRewards(referrer);
        assertEq(pendingRewards, 0);
    }

    /**
     * @dev Tests batch placing bets with empty bets array.
     */
    function testBatchBetEmptyArray() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](0);
        vm.expectRevert("No bets");
        vm.prank(user1);
        pool.placeBets(bets, address(0));
    }
    /**
     * @dev Tests that betting is not allowed after lock time.
     */

    function testCannotPlaceBetsAfterLockTime() public {
        (,, uint256 lockTime,,,,) = pool.getCurrentRound();
        vm.warp(lockTime + 1);
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD

        vm.prank(user1);
        vm.expectRevert("Betting period has ended");
        pool.placeBets(bets, address(0));
    }

    /**
     * @dev Tests locking a round by the owner.
     */
    function testLockRound() public {
        vm.prank(owner);
        pool.lockRound();
        (,,,, uint8 status,,) = pool.getCurrentRound();
        assertEq(status, 1); // LOCKED = 1
    }

    /**
     * @dev Tests that an admin can lock the round.
     */
    function testAdminCanLockRound() public {
        vm.prank(admin);
        pool.lockRound();
        (,,,, uint8 status,,) = pool.getCurrentRound();
        assertEq(status, 1); // LOCKED = 1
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
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice = 65432 * 10 ** 2; // digit sum: 20 (even)
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);
        (,,,,,,,, uint256 result, uint256 bitcoinPriceResult, uint256 digitSum) = pool.getRoundInfo(1);

        assertEq(uint8(result), 1); // EVEN = 1
        assertEq(bitcoinPriceResult, bitcoinPrice);
        assertEq(digitSum, 20);
    }

    /**
     * @dev Tests settling a round and creating a new round.
     */
    function testSettleRound() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        uint256 bitcoinPrice = 12345 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        (,,,,, CommonStorage.RoundStatus state,,,,,) = pool.getRoundInfo(1);
        assertEq(uint8(state), 3); // SETTLED = 3
        assertEq(pool.currentRoundId(), 2);
    }

    /**
     * @dev Tests claiming rewards for a winning user.
     */
    function testClaimRewards() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice = 12345 * 10 ** 2; // digit sum: 15 (odd)
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        (uint256 pendingRewards,, uint256 winnerReward,,) = pool.getUserRewards(user1);

        assertEq(pendingRewards, winnerReward);
        uint256 user1BalanceBefore = mockUSDT.balanceOf(user1);

        vm.prank(user1);
        pool.claimRewards(pendingRewards);

        uint256 user1BalanceAfter = mockUSDT.balanceOf(user1);
        assertEq(user1BalanceAfter - user1BalanceBefore, winnerReward);

        (uint256 pendingRewardsAfter, uint256 claimedRewardsAfter,,,) = pool.getUserRewards(user1);
        assertEq(pendingRewardsAfter, 0);
        assertEq(claimedRewardsAfter, winnerReward);
    }

    /**
     * @dev Tests that a losing user cannot claim rewards.
     */
    function testLoserCannotClaimRewards() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice = 12345 * 10 ** 2; // digit sum: 15 (odd)
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);

        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        (uint256 pendingRewards,,,,) = pool.getUserRewards(user2);
        assertEq(pendingRewards, 0);
        vm.prank(user2);
        vm.expectRevert("No rewards to claim");
        pool.claimRewards(pendingRewards);
    }

    /**
     * @dev Tests referral rewards claiming for a referrer.
     */
    function testReferralRewardsClaiming() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD

        vm.prank(user1);
        pool.placeBets(bets, referrer);

        // Simulate round end and settlement
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2);
        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();
        (uint256 pendingRewards,,,, uint256 referralBetReward) = pool.getUserRewards(referrer);
        uint256 expectedReferralReward = (SMALL_BET_AMOUNT * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        assertEq(pendingRewards, expectedReferralReward);
        assertEq(referralBetReward, expectedReferralReward);

        uint256 referrerBalanceBefore = mockUSDT.balanceOf(referrer);
        vm.prank(referrer);
        pool.claimRewards(pendingRewards);

        uint256 referrerBalanceAfter = mockUSDT.balanceOf(referrer);
        assertEq(referrerBalanceAfter - referrerBalanceBefore, expectedReferralReward);

        (uint256 pendingRewardsAfter, uint256 claimedRewardsAfter,,, uint256 referralBetRewardAfter) =
            pool.getUserRewards(referrer);
        assertEq(pendingRewardsAfter, 0);
        assertEq(claimedRewardsAfter, expectedReferralReward);
        assertEq(referralBetRewardAfter, expectedReferralReward);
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
        assertEq(pool.referralBetPercentage(), newReferralPercentage);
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
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2);
        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        (uint256 id, uint256 startTime, uint256 lockTime, uint256 resultTime2,,,) = pool.getCurrentRound();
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

        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD

        vm.prank(user1);
        vm.expectRevert("EnforcedPause()");
        pool.placeBets(bets, address(0));

        vm.prank(owner);
        pool.unpause();

        vm.prank(user1);
        pool.placeBets(bets, address(0));
        CommonStorage.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 1);
    }

    /**
     * @dev Tests withdrawing platform fees by the owner.
     */
    function testWithdrawPlatformFees() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        uint256 bitcoinPrice = 12345 * 10 ** 2;
        vm.prank(owner);
        pool.submitResult(bitcoinPrice);
        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        uint256 totalBetAmount = SMALL_BET_AMOUNT * 2;
        uint256 expectedFees = (totalBetAmount * PLATFORM_FEE_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        assertEq(pool.totalPlatformFees(), expectedFees);

        uint256 ownerBalanceBefore = mockUSDT.balanceOf(owner);
        vm.prank(owner);
        pool.withdrawPlatformFees(expectedFees);

        uint256 ownerBalanceAfter = mockUSDT.balanceOf(owner);
        assertEq(ownerBalanceAfter - ownerBalanceBefore, expectedFees);
        assertEq(pool.totalPlatformFees(), 0);
    }

    /**
     * @dev Tests retrieving the number of bettors for a round.
     */
    function testGetRoundBettorCount() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));

        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user3);
        pool.placeBets(bets, address(0));
        assertEq(pool.getRoundBettorCount(1), 3);
    }

    /**
     * @dev Tests retrieving the total bet amount for a round.
     */
    function testGetRoundTotalBets() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));

        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user3);
        pool.placeBets(bets, address(0));
        uint256 expectedTotal = SMALL_BET_AMOUNT * 3;
        assertEq(pool.getRoundTotalBets(1), expectedTotal);
    }

    /**
     * @dev Tests multiple rounds and verifies correct round transitions and data resets.
     */
    function testMultipleRounds() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitResult(12345 * 10 ** 2);
        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        assertEq(pool.currentRoundId(), 2);

        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));

        (uint256 id,,,,, uint256 oddTotal, uint256 evenTotal) = pool.getCurrentRound();

        assertEq(id, 2);
        assertEq(oddTotal, 0);
        assertEq(evenTotal, SMALL_BET_AMOUNT);
    }

    /**
     * @dev Tests digit sum calculation for various Bitcoin prices and verifies result type.
     */
    function testDigitSumCalculation() public {
        // Round 1: ODD
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice1 = 12345 * 10 ** 2; // digit sum: 15 (odd)
        vm.prank(owner);
        pool.submitResult(bitcoinPrice1);
        // Get round info and check result
        (,,,,,,,, uint256 result1,, uint256 digitSum1) = pool.getRoundInfo(1);
        assertEq(result1, 0); // ODD = 0
        assertEq(digitSum1, 15);

        // Complete round 1 and start round 2
        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        vm.warp(settleTime + 1);
        vm.prank(owner);
        pool.settleRound();

        // Round 2: EVEN
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        vm.prank(owner);
        pool.lockRound();
        (,,, resultTime,,,) = pool.getCurrentRound();
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice2 = 65432 * 10 ** 2; // digit sum: 20 (even)
        vm.prank(owner);
        pool.submitResult(bitcoinPrice2);

        // Get round info and check result
        (,,,,,,,, uint256 result2,, uint256 digitSum2) = pool.getRoundInfo(2);
        assertEq(result2, 1); // EVEN = 1
        assertEq(digitSum2, 20);
    }

    /**
     * @dev Tests placing multiple bets of the same type in a single batch.
     */
    function testMultipleBetsOfSameType() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](2);
        bets[0] = CommonStorage.Bet({betCounts: 3, betValue: 0}); // 3 ODD bets
        bets[1] = CommonStorage.Bet({betCounts: 2, betValue: 1}); // 2 EVEN bets
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        CommonStorage.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 5);

        // Check round totals - we can't check individual bet types in the returned array
        // since CommonStorage.Bet only has betCounts and betValue

        (,,,,, uint256 oddTotal, uint256 evenTotal) = pool.getCurrentRound();

        assertEq(oddTotal, SMALL_BET_AMOUNT * 3);
        assertEq(evenTotal, SMALL_BET_AMOUNT * 2);
    }

    /**
     * @dev Tests that betCounts of 0 is handled properly (should be ignored).
     */
    function testZeroBetCount() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](2);
        bets[0] = CommonStorage.Bet({betCounts: 0, betValue: 0});
        bets[1] = CommonStorage.Bet({betCounts: 2, betValue: 1});
        vm.prank(user1);
        vm.expectRevert("Bet count must be greater than 0");
        pool.placeBets(bets, address(0));
    }

    function testInvalidBetValue() public {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 2});
        vm.prank(user1);
        vm.expectRevert("Invalid betValue");
        pool.placeBets(bets, address(0));
    }

    function testMultipleTransactionBets() public {
        CommonStorage.Bet[] memory bets1 = new CommonStorage.Bet[](1);
        bets1[0] = CommonStorage.Bet({betCounts: 1, betValue: 0});
        vm.prank(user1);
        pool.placeBets(bets1, address(0));
        CommonStorage.Bet[] memory bets2 = new CommonStorage.Bet[](1);
        bets2[0] = CommonStorage.Bet({betCounts: 1, betValue: 1});
        vm.prank(user1);
        pool.placeBets(bets2, address(0));
        CommonStorage.Bet[] memory bets3 = new CommonStorage.Bet[](2);
        bets3[0] = CommonStorage.Bet({betCounts: 2, betValue: 0});
        bets3[1] = CommonStorage.Bet({betCounts: 3, betValue: 1});
        vm.prank(user1);
        pool.placeBets(bets3, address(0));
        CommonStorage.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 7);

        (,,,,, uint256 oddTotal, uint256 evenTotal) = pool.getCurrentRound();

        assertEq(oddTotal, SMALL_BET_AMOUNT * 3);
        assertEq(evenTotal, SMALL_BET_AMOUNT * 4);
    }
}
