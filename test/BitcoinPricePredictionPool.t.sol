// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/core/Vault.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import {BitcoinPricePredictionPoolStorage} from "../src/storage/BitcoinPricePredictionPoolStorage.sol";
import "./mocks/MockUSDT.sol";

/**
 * @title BitcoinPricePredictionPoolTest
 * @dev Test cases for the batch betting & claim-based reward pool contract.
 *      All functions are fully commented in English for clarity and maintainability.
 */
contract BitcoinPricePredictionPoolTest is Test {
    BitcoinPricePredictionPool public pool;
    MockUSDT public mockUSDT;

    // Test accounts
    address public owner = address(1);
    address public user1 = address(2);
    address public user2 = address(3);
    address public user3 = address(4);
    address public referrer = address(5);

    // Constants for testing
    uint256 public constant INITIAL_POOL = 2000 * 10 ** 6; // 2000 USDT (6 decimals)
    uint256 public constant MIN_BET = 1 * 10 ** 6; // 1 USDT (6 decimals)
    uint256 public constant ROUND_DURATION = 30 minutes; // Example round duration

    /**
     * @dev Sets up the test environment:
     * - Deploys mock USDT token
     * - Deploys and initializes the prediction pool contract
     * - Mints USDT to owner and test users
     * - Approves pool to spend USDT for each user
     */
    function setUp() public {
        vm.startPrank(owner);
        Vault vault = new Vault();

        // Deploy mock USDT token
        mockUSDT = new MockUSDT("Tether USD", "USDT", 6);

        // Mint USDT to owner
        mockUSDT.mint(owner, 10000 * 10 ** 6);

        // Deploy prediction pool contract
        pool = new BitcoinPricePredictionPool();

        // Approve USDT for the contract
        mockUSDT.approve(address(pool), INITIAL_POOL);

        // Initialize the pool with correct parameter order and count
        pool.initialize(owner, address(vault), address(mockUSDT), INITIAL_POOL, MIN_BET);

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
            uint256 totalBetCount,
            uint8 status,
            bool isLastRound,
            bool isClosestMode
        ) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(totalBets, 0);
        assertEq(totalBetCount, 0);
        assertEq(uint256(status), uint256(BitcoinPricePredictionPoolStorage.RoundStatus.BETTING));
        assertFalse(isLastRound);
        assertFalse(isClosestMode);
    }

    /// @notice Test placing a single bet without referrer
    function testPlaceSingleBet() public {
        uint256[] memory prices = new uint256[](1);
        prices[0] = 8797656; // 87976.56

        vm.prank(user1);
        pool.placeBets(prices, address(0));

        (uint256 id,,,, uint256 totalBets, uint256 totalBetCount,,,) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(totalBets, MIN_BET);
        assertEq(totalBetCount, 1);

        // Retrieve all bets of user1 in round 1
        BitcoinPricePredictionPool.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 1);
        assertEq(userBets[0].amount, MIN_BET);
        assertEq(userBets[0].predictedPrice, prices[0]);
        assertFalse(userBets[0].claimed);
        assertEq(userBets[0].referrer, address(0));
    }

    /// @notice Test placing multiple bets in one transaction
    function testPlaceMultipleBets() public {
        uint256[] memory prices = new uint256[](3);
        prices[0] = 8797656;
        prices[1] = 8800000;
        prices[2] = 8700000;
        vm.prank(user1);
        pool.placeBets(prices, address(0));
        (uint256 id,,,, uint256 totalBets, uint256 totalBetCount,,,) = pool.getCurrentRound();
        assertEq(id, 1);
        assertEq(totalBets, MIN_BET * 3);
        assertEq(totalBetCount, 3);
        BitcoinPricePredictionPool.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 3);
        for (uint256 i = 0; i < 3; i++) {
            assertEq(userBets[i].amount, MIN_BET);
            assertEq(userBets[i].predictedPrice, prices[i]);
            assertFalse(userBets[i].claimed);
            assertEq(userBets[i].referrer, address(0));
        }
    }

    /// @notice Test placing bets with a referrer
    function testPlaceBetsWithReferrer() public {
        uint256[] memory prices = new uint256[](2);
        prices[0] = 8797656;
        prices[1] = 8800000;

        uint256 referrerInitialBalance = mockUSDT.balanceOf(referrer);

        vm.prank(user1);
        pool.placeBets(prices, referrer);

        // Referrer does not receive instant transfer in bookkeeping mode
        assertEq(mockUSDT.balanceOf(referrer), referrerInitialBalance);

        BitcoinPricePredictionPool.Bet[] memory userBets = pool.getUserBets(1, user1);

        assertEq(userBets.length, 2);
        for (uint256 i = 0; i < 2; i++) {
            assertEq(userBets[i].referrer, referrer);
        }
    }

    /// @notice Test that a user cannot exceed 20 bets per round
    function testCannotExceedMaxBetsPerRound() public {
        // Place 20 bets first
        uint256[] memory prices = new uint256[](20);
        for (uint256 i = 0; i < 20; i++) {
            prices[i] = 8700000 + i;
        }
        vm.prank(user1);
        pool.placeBets(prices, address(0));

        // Try to place 1 more bet, should revert
        uint256[] memory morePrices = new uint256[](1);
        morePrices[0] = 8800000;
        vm.expectRevert(); // Accept any revert
        vm.prank(user1);
        pool.placeBets(morePrices, address(0));
    }

    /// @notice Test that a user cannot refer themselves
    function testCannotReferSelf() public {
        uint256[] memory prices = new uint256[](1);
        prices[0] = 8797656;

        vm.expectRevert(); // Accept any revert
        vm.prank(user1);
        pool.placeBets(prices, user1);
    }

    /// @notice Test multiple users place multiple bets, then settle and distribute rewards
    function testSettleAndDistributeAndClaim() public {
        uint256[] memory prices1 = new uint256[](2);
        prices1[0] = 8797656;
        prices1[1] = 8800000;
        uint256[] memory prices2 = new uint256[](2);
        prices2[0] = 8797656;
        prices2[1] = 8700000;
        uint256 resultPrice = 8797656;

        // User1 places 2 bets with referrer
        vm.prank(user1);
        pool.placeBets(prices1, referrer);

        // User2 places 2 bets without referrer
        vm.prank(user2);
        pool.placeBets(prices2, address(0));

        // Fast forward to result time
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        // Set round result
        vm.prank(owner);
        pool.setRoundResult(1, resultPrice);

        // Settle and distribute bookkeeping rewards
        vm.prank(owner);
        pool.settleAndDistribute(1);

        // There are two winning bets (user1 and user2 both bet on resultPrice)
        uint256 totalPool = INITIAL_POOL + MIN_BET * 4;
        uint256 winnerPool = (totalPool * 70) / 100;
        uint256 winnerRewardEach = winnerPool / 2;
        uint256 referrerReward = (totalPool * 5) / 100;
        // Compare with actual reward values from contract to avoid rounding issues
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

    /// @notice Test that only owner can call settleAndDistribute and claim platform fee
    function testOnlyOwnerSettleAndClaimFee() public {
        // Only owner can call settleAndDistribute
        vm.expectRevert(); // Accept any revert, matches custom error or string
        vm.prank(user1);
        pool.settleAndDistribute(1);

        // Only owner can claim platform fee
        vm.expectRevert();
        vm.prank(user1);
        pool.claimPlatformFee(user1);
    }

    /// @notice Test that platform fee accumulates and can be claimed by owner
    function testPlatformFeeClaim() public {
        uint256[] memory prices1 = new uint256[](1);
        prices1[0] = 8797656;
        uint256[] memory prices2 = new uint256[](1);
        prices2[0] = 8797656;
        uint256 resultPrice = 8797656;

        vm.prank(user1);
        pool.placeBets(prices1, address(0));

        vm.prank(user2);
        pool.placeBets(prices2, address(0));

        // Fast forward to result time and settle
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.prank(owner);
        pool.setRoundResult(1, resultPrice);
        vm.prank(owner);
        pool.settleAndDistribute(1);

        // Calculate expected platform fee
        uint256 totalPool = INITIAL_POOL + MIN_BET * 2;
        uint256 winnerPool = (totalPool * 70) / 100;
        uint256 referralPool = (totalPool * 5) / 100;
        uint256 platformFee = totalPool - winnerPool - referralPool;

        // Compare with contract's platform fee claim to avoid rounding issues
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
        uint256[] memory prices = new uint256[](1);
        prices[0] = 8797656;

        // Place bet
        vm.prank(user1);
        pool.placeBets(prices, address(0));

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

    /// @notice Test final round closest mode activation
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
        vm.prank(owner);
        pool.pause();

        // Try to place bet while paused
        uint256[] memory prices = new uint256[](1);
        prices[0] = 8797656;
        vm.expectRevert(); // Accept any revert, matches EnforcedPause or string
        vm.prank(user1);
        pool.placeBets(prices, address(0));

        // Unpause
        vm.prank(owner);
        pool.unpause();

        // Place bet after unpausing
        vm.prank(user1);
        pool.placeBets(prices, address(0));

        // Verify bet was placed
        BitcoinPricePredictionPool.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 1);
        assertEq(userBets[0].amount, MIN_BET);
    }

    /// @notice Test that only owner can call restricted functions
    function testOnlyOwnerFunctions() public {
        vm.expectRevert();
        vm.prank(user1);
        pool.setMinBetAmount(2 * 10 ** 6);

        vm.expectRevert();
        vm.prank(user1);
        pool.cancelCurrentRound();

        vm.expectRevert();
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
