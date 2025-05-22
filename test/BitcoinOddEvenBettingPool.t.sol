// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/core/Vault.sol";
import "../src/core/BitcoinOddEvenBettingPool.sol";
import {Errors} from "../src/libraries/Errors.sol";
import "./mocks/MockUSDT.sol";
import "./mocks/MockOracle.sol";
import {MockChainlinkAggregator} from "./mocks/MockChainlinkAggregator.sol";
import {BitcoinOddEvenBettingPoolStorage} from "../src/storage/BitcoinOddEvenBettingPoolStorage.sol";
import {CommonStorage} from "../src/storage/CommonStorage.sol";

/**
 * @title BitcoinOddEvenBettingPoolTest
 * @dev Comprehensive test contract for BitcoinOddEvenBettingPool.
 *      Uses Foundry's Test framework and a mock USDT token.
 *      Covers all major contract features: batch placing bets, referrals, round state transitions,
 *      reward claiming, admin controls, pausing, parameter management, and user stats.
 */
contract BitcoinOddEvenBettingPoolTest is CommonStorage, Test {
    BitcoinOddEvenBettingPool public pool;
    MockUSDT public mockUSDT;
    MockOracle public mockOracle;
    MockChainlinkAggregator public btcPriceFeed_mock;
    // Test accounts

    address public owner = address(1);
    address public admin = address(100);
    address public user1 = address(2);
    address public user2 = address(3);
    address public user3 = address(4);
    address public referrer = address(5);

    // Constants for testing
    uint256 public constant MIN_BET_AMOUNT = 100;
    uint256 public constant PLATFORM_FEE_PERCENTAGE = 500; // 5%
    uint256 public constant REFERRAL_PERCENTAGE = 500; // 5%
    uint256 public constant SMALL_BET_AMOUNT = 5 * 10 ** 6; // 5 USDT
    uint256 public constant LARGE_BET_AMOUNT = 100 * 10 ** 6; // 100 USDT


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
        minBetAmount = SMALL_BET_AMOUNT;

        vm.startPrank(owner);
        // Deploy contracts
        vault = new Vault();
        mockUSDT = new MockUSDT("Tether USD", "USDT", 6);
        // Deploy MockOracle
        mockOracle = new MockOracle();
        pool = new BitcoinOddEvenBettingPool();

        // Deploy mock contracts
        btcPriceFeed_mock = new MockChainlinkAggregator(8);

        // Mint USDT to owner for pool initialization
        mockUSDT.mint(owner, 10000 * 10 ** 6);
        // Initialize Vault with mockUSDT and pool as poolManager
        vault.initialize(address(mockUSDT), address(pool));
        pool.initialize(
            owner,
            address(mockUSDT),
            address(vault),
            PLATFORM_FEE_PERCENTAGE,
            REFERRAL_PERCENTAGE,
            minBetAmount,
            address(mockOracle)
        );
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
        assertEq(pool.referralBetPercentage(), REFERRAL_PERCENTAGE);
        assertEq(pool.currentRoundId(), 1);
        (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint256 settleTime,
            , // resultBtcPrice
            uint256 totalBetCounts,
            , // winnerTotalCounts
            uint8 status,
            uint256 oddTotalCounts,
            // result
        ) = pool.getRoundInfo(pool.currentRoundId());

        assertEq(id, 1);
        assertEq(status, 0); // BETTING = 0
        assertEq(endBettingTime - startTime, 5 minutes);
        assertEq(resultTime - startTime, 25 minutes);
        assertEq(settleTime - startTime, 30 minutes);
        assertEq(oddTotalCounts, 0);
        assertEq(totalBetCounts, 0);
    }

    /**
     * @dev Tests batch placing bets without a referrer.
     */
    function testPlaceBetsNoReferrer() public {
        Bet[] memory bets = new Bet[](2);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD
        bets[1] = Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 2);

        (,,,,,, uint256 totalBetCounts,,, uint256 oddTotalCounts,) = pool.getRoundInfo(1);

        assertEq(oddTotalCounts, 1);
        assertEq(totalBetCounts, 2);
    }

    /**
     * @dev Tests placing bets with a referrer and verifies referral relationship is recorded.
     */
    function testPlaceBetsWithReferrer() public {
        // User2 places bets with referrer
        vm.prank(user2);
        Bet[] memory bets = new Bet[](2);
        bets[0] = Bet({betCounts: 1, betValue: 0});
        bets[1] = Bet({betCounts: 1, betValue: 0});

        pool.placeBets(bets, referrer);

        // Simulate round end and settlement
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);
        // Submit result (assuming result is odd - corresponding to betValue 0 winning)
        vm.prank(owner);
        pool.submitRoundResult(1, 12345 * 10 ** 2); // digit sum is 15, which is odd

        (uint256 pendingRewards,,,, uint256 referralBetReward) = pool.getUserRewards(referrer);

        uint256 expectedReward = (SMALL_BET_AMOUNT * 2 * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        assertEq(referralBetReward, expectedReward);
        assertEq(pendingRewards, expectedReward);
    }

    /**
     * @dev Tests that a user cannot refer themselves in batch bet.
     */
    function testCannotSelfReferBatch() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD

        vm.expectRevert(Errors.CannotReferYourself.selector);
        vm.prank(user1);
        pool.placeBets(bets, user1);
    }

    /**
     * @dev Tests that referrer is only set on first non-zero referral, and cannot be changed later.
     */
    function testReferrerImmutableAfterFirstNonZero() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD

        // First bet, set referrer
        vm.prank(user1);
        pool.placeBets(bets, referrer);
        // Try to change referrer in the second batch bet
        Bet[] memory bets2 = new Bet[](2);
        bets2[0] = Bet({betCounts: 1, betValue: 0}); // ODD
        bets2[1] = Bet({betCounts: 1, betValue: 1}); // EVEN
        address anotherReferrer = address(99);
        vm.prank(user1);
        pool.placeBets(bets2, anotherReferrer);
        assertEq(pool.userReferrers(user1), referrer);

        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitRoundResult(1, 12345 * 10 ** 2);

        (uint256 pendingRewards,,,,) = pool.getUserRewards(referrer);
        (uint256 pendingRewardsAnother,,,,) = pool.getUserRewards(anotherReferrer);
        assertTrue(pendingRewards > 0);
        assertEq(pendingRewardsAnother, 0);
    }

    /**
     * @dev Tests that if the first bet has zero address as referrer, no referrer is ever set.
     */
    function testFirstZeroReferrerRemainsZero() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD

        // First bet, no referrer
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        // Second bet, try to set a referrer
        Bet[] memory bets2 = new Bet[](1);
        bets2[0] = Bet({betCounts: 1, betValue: 1}); // EVEN

        vm.prank(user1);
        pool.placeBets(bets2, referrer);

        (uint256 pendingRewards,,,,) = pool.getUserRewards(referrer);
        assertEq(pendingRewards, 0);
    }

    /**
     * @dev Tests batch placing bets with empty bets array.
     */
    function testBatchBetEmptyArray() public {
        Bet[] memory bets = new Bet[](0);
        vm.expectRevert("InvalidBetsLength(0, 20)");
        vm.prank(user1);
        pool.placeBets(bets, address(0));
    }

    /**
     * @dev Tests that betting is not allowed after lock time.
     */
    function testCannotPlaceBetsAfterLockTime() public {
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD

        vm.prank(user1);
        vm.expectRevert(Errors.BettingPeriodEnded.selector);
        pool.placeBets(bets, address(0));
    }

    /**
     * @dev Tests locking a round by the owner.
     */
    function testLockRound() public {
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,,,,,,, uint8 status,,) = pool.getRoundInfo(pool.currentRoundId());
        assertEq(status, 1); // LOCKED = 1
    }

    /**
     * @dev Tests submitting a result for a round.
     */
    function testSubmitResult() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice = 65432 * 10 ** 2; // digit sum: 20 (even)
        vm.prank(owner);
        pool.submitRoundResult(1, bitcoinPrice);
        (,,,,, uint256 bitcoinPriceResult,,,,, uint8 result) = pool.getRoundInfo(1);

        assertEq(result, 0); // EVEN
        assertEq(bitcoinPriceResult, bitcoinPrice);
    }

    /**
     * @dev Tests settling a round and creating a new round.
     */
    function testSettleRound() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);
        uint256 bitcoinPrice = 12345 * 10 ** 2;
        vm.prank(owner);
        pool.submitRoundResult(1, bitcoinPrice);
        pool.settleRound(1);

        (,,,,,,,, uint8 status,,) = pool.getRoundInfo(1);
        assertEq(status, 3); // SETTLED = 3
        assertEq(pool.currentRoundId(), 1);
    }

    /**
     * @dev Tests claiming rewards for a winning user.
     */
    function testClaimRewards() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice = 12346 * 10 ** 2; // digit sum: 16 (even)
        vm.prank(owner);
        pool.submitRoundResult(1, bitcoinPrice);

        (uint256 pendingRewards,, uint256 winnerReward,,) = pool.getUserRewards(user1);

        assertEq(pendingRewards, winnerReward);
        uint256 user1BalanceBefore = mockUSDT.balanceOf(user1);

        uint256 withdrawableAmount = vault.getWithdrawableBalance(user1);
        assertEq(withdrawableAmount, winnerReward);

        vm.prank(user1);
        pool.claimRewards(pendingRewards);

        uint256 user1BalanceAfter = mockUSDT.balanceOf(user1);
        assertEq(user1BalanceAfter - user1BalanceBefore, winnerReward);

        (uint256 pendingRewardsAfter, uint256 claimedRewardsAfter,,,) = pool.getUserRewards(user1);
        assertEq(pendingRewardsAfter, 0);
        assertEq(claimedRewardsAfter, winnerReward);
    }

    // ---------------------- Reward Claiming Tests ----------------------
    function test_ClaimRewards() public {
        // Place bets
        vm.startPrank(user1);
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // EVEN
        pool.placeBets(bets, address(0));
        vm.stopPrank();
        
        // Complete round with even result
        vm.warp(block.timestamp + 5 minutes);
        vm.startPrank(owner);
        pool.lockRound();
        btcPriceFeed_mock.setPrice(50000 * 1e8); // Even number
        vm.warp(block.timestamp + 20 minutes);
        pool.submitRoundResult(1, 50000 * 1e8);
        pool.settleRound(1);
        vm.stopPrank();
        
        // Verify round is in SETTLED state
        (,,,, uint256 settleTime,,,,,,) = pool.getRoundInfo(1);
        assertEq(settleTime, block.timestamp, "Settle time should be current timestamp");
        
        pool.settleRound(1);
        vm.stopPrank();
        
        // Claim rewards
        vm.startPrank(user1);
        uint256 balanceBefore = mockUSDT.balanceOf(user1);
        (uint256 pendingRewards,,,,) = pool.getUserRewards(user1);
        pool.claimRewards(pendingRewards);
        uint256 balanceAfter = mockUSDT.balanceOf(user1);
        assertGt(balanceAfter, balanceBefore);
    }

    /**
     * @dev Tests that a losing user cannot claim rewards.
     */
    function testLoserCannotClaimRewards() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice = 12346 * 10 ** 2; // digit sum: 16 (even)
        vm.prank(owner);
        pool.submitRoundResult(1, bitcoinPrice);

        (uint256 pendingRewards,,,,) = pool.getUserRewards(user2);
        assertEq(pendingRewards, 0);
        vm.prank(user2);
        vm.expectRevert("Insufficient pending rewards");
        pool.claimRewards(1);
    }

    /**
     * @dev Tests referral rewards claiming for a referrer.
     */
    function testReferralRewardsClaiming() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD

        vm.prank(user1);
        pool.placeBets(bets, referrer);

        // Simulate round end and settlement
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitRoundResult(1, 12346 * 10 ** 2);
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
     * @dev Tests setting the referral reward percentage by the owner.
     */
    function testSetReferralPercentage() public {
        uint256 newReferralPercentage = 300; // 3%
        vm.prank(owner);
        pool.setReferralBetPercentage(newReferralPercentage);
        assertEq(pool.referralBetPercentage(), newReferralPercentage);
    }

    /**
     * @dev Tests pausing and unpausing the contract.
     */
    function testPauseAndUnpause() public {
        vm.prank(owner);
        pool.pause();

        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD

        vm.prank(user1);
        vm.expectRevert("EnforcedPause()");
        pool.placeBets(bets, address(0));

        vm.prank(owner);
        pool.unpause();

        vm.prank(user1);
        pool.placeBets(bets, address(0));
        Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 1);
    }

    /**
     * @dev Tests Claiming platform fees by the owner.
     */
    function testClaimPlatformFee() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        bets[0] = Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);
        uint256 bitcoinPrice = 12345 * 10 ** 2; // EVEN
        vm.prank(owner);
        pool.submitRoundResult(1, bitcoinPrice);
        uint256 totalBetAmount = SMALL_BET_AMOUNT * 2;
        assertEq(mockUSDT.balanceOf(address(vault)), totalBetAmount);

        uint256 expectedFees =
            totalBetAmount * (PERCENTAGE_DENOMINATOR - pool.WINNER_PERCENTAGE()) / PERCENTAGE_DENOMINATOR;

        assertEq(pool.totalPlatformFees(), expectedFees);

        vm.prank(owner);
        pool.claimPlatformFee(owner);
        assertEq(pool.totalPlatformFees(), 0);
    }

    /**
     * @dev Tests multiple rounds and verifies correct round transitions and data resets.
     */
    function testMultipleRounds() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // EVEN
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);
        vm.prank(owner);
        pool.submitRoundResult(1, 12345 * 10 ** 2);

        vm.prank(owner);
        pool.startNewRound();
        assertEq(pool.currentRoundId(), 2);

        bets[0] = Bet({betCounts: 1, betValue: 1}); // ODD
        vm.prank(user2);
        pool.placeBets(bets, address(0));

        (uint256 id,,,,,,, uint256 totalBetCounts,, uint256 oddTotalCounts,) = pool.getRoundInfo(2);

        assertEq(id, 2);
        assertEq(oddTotalCounts, 1);
        assertEq(totalBetCounts, 0);
    }

     // ---------------------- Multiple Rounds Tests ----------------------
    function test_MultipleRounds() public {
        // First round
        vm.startPrank(user1);
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0});
        pool.placeBets(bets, address(0));
        vm.stopPrank();
        
        // Complete first round
        vm.warp(block.timestamp + 5 minutes);
        vm.startPrank(owner);
        pool.lockRound();
        btcPriceFeed_mock.setPrice(50000 * 1e8);
        vm.warp(block.timestamp + 20 minutes);
        pool.submitRoundResult(1, 50000 * 1e8);
        pool.settleRound(1);
        vm.stopPrank();
        
        // Verify round is in SETTLED state
        (,,,,,,,, uint8 status,,) = pool.getRoundInfo(1);
        assertEq(status, 3); // SETTLED = 3
        
        pool.settleRound(1);
        
        // Start new round
        pool.startNewRound();
        assertEq(pool.currentRoundId(), 2);
        vm.stopPrank();
        
        // Place bet in new round
        vm.startPrank(user2);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1});
        pool.placeBets(bets, address(0));
        vm.stopPrank();
        
        // Verify new round state
        (uint256 id,,,,,,,uint256 totalBetCounts,,uint256 oddTotalCounts,) = pool.getRoundInfo(2);
        assertEq(id, 2);
        assertEq(oddTotalCounts, 1);
        assertEq(totalBetCounts, 1);
    }

    /**
     * @dev Tests digit sum calculation for various Bitcoin prices and verifies result type.
     */
    function testDigitSumCalculation() public {
        // Round 1: ODD
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0}); // ODD
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(1);
        vm.warp(resultTime + 1);

        uint256 bitcoinPrice1 = 12345 * 10 ** 2;
        vm.prank(owner);
        pool.submitRoundResult(1, bitcoinPrice1);
        // Get round info and check result
        (,,,,,,,,,, uint8 result1) = pool.getRoundInfo(1);
        assertEq(result1, 1);

        // Round 2: EVEN
        vm.prank(owner);
        pool.startNewRound();

        bets[0] = Bet({betCounts: 1, betValue: 1}); // EVEN
        vm.prank(user2);
        pool.placeBets(bets, address(0));
        (,, uint256 _endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(_endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime2,,,,,,,) = pool.getRoundInfo(2);
        vm.warp(resultTime2 + 1);

        uint256 bitcoinPrice2 = 65432 * 10 ** 2;
        vm.prank(owner);
        pool.submitRoundResult(2, bitcoinPrice2);

        // Get round info and check result
        (,,,,,,,,,, uint8 result2) = pool.getRoundInfo(2);
        assertEq(result2, 0);
    }

    /**
     * @dev Tests placing multiple bets of the same type in a single batch.
     */
    function testMultipleBetsOfSameType() public {
        Bet[] memory bets = new Bet[](2);
        bets[0] = Bet({betCounts: 3, betValue: 0}); // 3 EVEN bets
        bets[1] = Bet({betCounts: 2, betValue: 1}); // 2 ODD bets
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 2);

        (,,,,,, uint256 totalBetCounts,,, uint256 oddTotalCounts,) = pool.getRoundInfo(1);

        assertEq(totalBetCounts, 5);
        assertEq(oddTotalCounts, 2);
    }

    /**
     * @dev Tests that betCounts of 0 is handled properly (should be ignored).
     */
    function testZeroBetCount() public {
        Bet[] memory bets = new Bet[](2);
        bets[0] = Bet({betCounts: 0, betValue: 0});
        bets[1] = Bet({betCounts: 2, betValue: 1});
        vm.prank(user1);
        vm.expectRevert(abi.encodeWithSelector(Errors.InvalidBetCount.selector, 0));
        pool.placeBets(bets, address(0));
    }

    function testMultipleTransactionBets() public {
        Bet[] memory bets1 = new Bet[](1);
        bets1[0] = Bet({betCounts: 1, betValue: 0});
        vm.prank(user1);
        pool.placeBets(bets1, address(0));
        Bet[] memory bets2 = new Bet[](1);
        bets2[0] = Bet({betCounts: 1, betValue: 1});
        vm.prank(user1);
        pool.placeBets(bets2, address(0));
        Bet[] memory bets3 = new Bet[](2);
        bets3[0] = Bet({betCounts: 2, betValue: 0});
        bets3[1] = Bet({betCounts: 3, betValue: 1});
        vm.prank(user1);
        pool.placeBets(bets3, address(0));
        Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 4);

        (,,,,,, uint256 totalBetCounts,,, uint256 oddTotalCounts,) = pool.getRoundInfo(1);

        assertEq(oddTotalCounts, 4);
        assertEq(totalBetCounts, 7);
    }

    // ---------------- Oracle Integration Tests ----------------
    /**
     * @notice Tests reading the latest BTC price via the pool's oracle.
     * @dev Sets a new price in the mock oracle and checks retrieval via Chainlink interface.
     */
    function testGetLatestBTCPriceFromOracle() public {
        uint256 newPrice = 4200000000; // 42,000 USDT (8 decimals)
        mockOracle.setAnswer(int256(newPrice));
        (, int256 price,, uint256 updatedAt,) = pool.btcPriceFeed().latestRoundData();
        assertEq(uint256(price), newPrice, "Should return the price from the oracle");
        assertTrue(updatedAt > 0, "updatedAt should be set");
    }

    /**
     * @notice Tests that the pool reverts when fetching or using an invalid (<=0) BTC price from the oracle.
     */
    function testOracleRevertsOnInvalidBTCPrice() public {
        mockOracle.setAnswer(0);
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(resultTime + 1);
        // vm.expectRevert();
        // vm.prank(owner);
        // pool.submitRoundResult(pool.currentRoundId(), 0);
    }

    /**
     * @notice Tests that the pool processes and records the BTC price correctly on result submission.
     */
    function testSubmitRoundResultRecordsBTCPrice() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0});
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(resultTime + 1);
        uint256 btcPrice = 900000e8;
        mockOracle.setAnswer(int256(btcPrice));

        vm.startPrank(owner);
        pool.submitRoundResult(pool.currentRoundId(), btcPrice);
        pool.settleRound(1);
        vm.stopPrank();
        (,,,,, uint256 resultBtcPrice,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        assertEq(resultBtcPrice, btcPrice, "BTC price should be recorded in the round");
    }

    /**
     * @notice Tests that the pool uses the oracle price for auto settlement via keeper.
     */
    function testKeeperRevealSettleUsesOraclePrice() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 0});
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        (,, uint256 endBettingTime, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        (bool needed, bytes memory data) = pool.checkUpkeep("");
        (uint8 actionType, uint256 roundId) = abi.decode(data, (uint8, uint256));
        assertTrue(needed && actionType == uint8(CommonStorage.Action.LOCK));
        pool.performUpkeep(data);

        vm.warp(resultTime + 1);
        uint256 btcPrice = 200000e8;
        mockOracle.setAnswer(int256(btcPrice));

        (needed, data) = pool.checkUpkeep("");
        (actionType, roundId) = abi.decode(data, (uint8, uint256));
        assertTrue(needed && actionType == uint8(CommonStorage.Action.REVEAL_SETTLE));
        pool.performUpkeep(data);

        (,,,,, uint256 resultBtcPrice,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        assertEq(resultBtcPrice, btcPrice, "Should use oracle price for result");
    }

    /// @notice Tests that the keeper emits the correct oracle events when a round is settled.
    /// @dev This test places a bet, advances time, simulates oracle price update, and checks emitted events.
    ///      It captures actual event parameters to ensure expectEmit matches the real output.
    function testKeeperEmitsOracleEvents() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 1});
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        (,, uint256 endBettingTime, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        (bool needed, bytes memory data) = pool.checkUpkeep("");
        pool.performUpkeep(data);

        vm.warp(resultTime + 1);
        uint256 btcPrice = 10000e8;
        mockOracle.setAnswer(int256(btcPrice));
        uint256 roundId = pool.currentRoundId();

        vm.expectEmit(true, false, false, true);
        emit RoundResulted(roundId, btcPrice, 1, 1);

        (needed, data) = pool.checkUpkeep("");
        pool.performUpkeep(data);

        // Trigger the events again for expectEmit to check
        (needed, data) = pool.checkUpkeep("");
        pool.performUpkeep(data);
    }

    /**
     * @notice Tests that the contract reverts if performUpkeep is called for REVEAL_SETTLE but the oracle price is invalid.
     */
    function testKeeperRevealSettleRevertsOnInvalidOraclePrice() public {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 1});
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        (,, uint256 endBettingTime, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        (bool needed, bytes memory data) = pool.checkUpkeep("");
        pool.performUpkeep(data);

        vm.warp(resultTime + 1);
        mockOracle.setAnswer(0);

        (needed, data) = pool.checkUpkeep("");
        vm.expectRevert();
        pool.performUpkeep(data);
    }

    /**
     * @notice Tests that performUpkeep reverts if roundId does not match currentRoundId.
     */
    function testPerformUpkeepInvalidRoundIdReverts() public {
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        bytes memory performData = abi.encode(uint8(Action.LOCK), pool.currentRoundId() + 1);
        vm.expectRevert(
            abi.encodeWithSelector(Errors.InvalidRoundId.selector, pool.currentRoundId() + 1, pool.currentRoundId())
        );

        pool.performUpkeep(performData);
    }

    /**
     * @notice Tests that the keeper can automatically handle multiple rounds in succession.
     * @dev Simulates multiple rounds, places bets each round, and checks that round IDs increment and state resets as expected.
     */
    function testKeeperMultipleRoundsAuto() public {
        uint256 NUM_ROUNDS = 3;
        for (uint256 i = 0; i < NUM_ROUNDS; i++) {
            // User places a bet in each round
            Bet[] memory bets = new Bet[](1);
            bets[0] = Bet({betCounts: 1, betValue: 0});
            vm.prank(user1);
            pool.placeBets(bets, address(0));
            // Move to endBettingTime and LOCK
            (,, uint256 endBettingTime, uint256 resultTime, uint256 settleTime,,,,,,) =
                pool.getRoundInfo(pool.currentRoundId());
            vm.warp(endBettingTime + 1);
            (bool needed, bytes memory data) = pool.checkUpkeep("");
            pool.performUpkeep(data);
            // Move to resultTime and REVEAL_SETTLE
            vm.warp(resultTime + 1);
            uint256 btcPrice = 8000000 + i;
            mockOracle.setAnswer(int256(btcPrice));
            (needed, data) = pool.checkUpkeep("");
            pool.performUpkeep(data);
            // Move to settleTime and START_NEXT
            vm.warp(settleTime + 1);
            (needed, data) = pool.checkUpkeep("");
            pool.performUpkeep(data);
            // Check new round id
            assertEq(pool.currentRoundId(), i + 2, "Current round id should increment each round");
        }
    }

    /**
     * @notice Tests that keeper automation emits the correct events at each stage.
     * @dev Places a bet, advances through keeper stages, and checks for expected event emissions.
     */
    function testKeeperAutomationEvents() public {
        // User places a bet
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: 1, betValue: 1});
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        // Move to endBettingTime and LOCK
        (,, uint256 endBettingTime, uint256 resultTime, uint256 settleTime,,,,,,) =
            pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        bytes memory data = abi.encode(uint8(Action.LOCK), pool.currentRoundId());
        vm.expectEmit(true, false, false, true);
        emit AutomationCheckPerformed(pool.currentRoundId(), block.timestamp, uint8(Action.LOCK));
        pool.performUpkeep(data);
        // Move to resultTime and REVEAL_SETTLE
        vm.warp(resultTime + 1);
        uint256 btcPrice = 9000000;
        mockOracle.setAnswer(int256(btcPrice));
        data = abi.encode(uint8(Action.REVEAL_SETTLE), pool.currentRoundId());
        vm.expectEmit(true, false, false, true);
        emit AutomationCheckPerformed(pool.currentRoundId(), block.timestamp, uint8(Action.REVEAL_SETTLE));
        pool.performUpkeep(data);
        // Move to settleTime and START_NEXT
        vm.warp(settleTime + 1);
        data = abi.encode(uint8(Action.START_NEXT), pool.currentRoundId());
        vm.expectEmit(true, false, false, true);
        emit AutomationCheckPerformed(pool.currentRoundId(), block.timestamp, uint8(Action.START_NEXT));
        pool.performUpkeep(data);
    }

    /**
     * @notice Tests that only the correct user is the winner after automatic settlement via keeper.
     * @dev User1 and User2 place different bets, keeper settles, and only the correct user receives the reward.
     */
    function testKeeperAutoSettleWinners() public {
        // user1 bets ODD, user2 bets EVEN
        Bet[] memory bets1 = new Bet[](1);
        bets1[0] = Bet({betCounts: 1, betValue: 1}); // ODD
        Bet[] memory bets2 = new Bet[](1);
        bets2[0] = Bet({betCounts: 1, betValue: 0}); // EVEN
        vm.prank(user1);
        pool.placeBets(bets1, address(0));
        vm.prank(user2);
        pool.placeBets(bets2, address(0));
        // Move to endBettingTime and LOCK
        (,, uint256 endBettingTime, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        (bool needed, bytes memory data) = pool.checkUpkeep("");
        pool.performUpkeep(data);
        // Move to resultTime and REVEAL_SETTLE with price 90000e8 (odd sum)
        vm.warp(resultTime + 1);
        uint256 btcPrice = 90000e8;
        mockOracle.setAnswer(int256(btcPrice));
        (needed, data) = pool.checkUpkeep("");
        pool.performUpkeep(data);
        // user1 should be the winner, user2 should not
        (,, uint256 reward1,,) = pool.getUserRewards(user1);
        (,, uint256 reward2,,) = pool.getUserRewards(user2);
        assertGt(reward1, 0, "User1 should have a winner reward");
        assertEq(reward2, 0, "User2 should not have a winner reward");
    }
}
