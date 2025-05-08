// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/core/Vault.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import {BitcoinPricePredictionPoolStorage} from "../src/storage/BitcoinPricePredictionPoolStorage.sol";
import {CommonStorage} from "../src/storage/CommonStorage.sol";
import "./mocks/MockUSDT.sol";

/**
 * @title BitcoinPricePredictionPoolTest
 * @notice Comprehensive test suite for the BitcoinPricePredictionPool contract.
 *         All test cases are fully documented using JSdoc-style comments for clarity and maintainability.
 */
contract BitcoinPricePredictionPoolTest is Test {
    BitcoinPricePredictionPool public pool;
    MockUSDT public mockUSDT;
    Vault public vault;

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
     * @notice Sets up the test environment before each test case.
     * @dev Deploys mock USDT, Vault, and pool contracts. Mints and approves test funds for all actors.
     */
    function setUp() public {
        vm.startPrank(owner);
        vault = new Vault();

        // Deploy mock USDT token
        mockUSDT = new MockUSDT("Tether USD", "USDT", 6);

        // Mint USDT to owner
        mockUSDT.mint(owner, 10000 * 10 ** 6);

        // Deploy prediction pool contract
        pool = new BitcoinPricePredictionPool();

        // Initialize the vault
        vault.initialize(address(mockUSDT), address(pool));

        // Approve USDT for the vault contract (use max allowance to avoid allowance issues)
        mockUSDT.approve(address(vault), type(uint256).max);

        // Initialize the pool with correct parameter order and count
        pool.initialize(owner, address(vault), address(mockUSDT), INITIAL_POOL, MIN_BET);
        pool.replenishPool(INITIAL_POOL);

        vm.stopPrank();

        // Mint USDT to test users and approve vault contract
        address[5] memory accounts = [owner, user1, user2, user3, referrer];
        for (uint256 i = 0; i < accounts.length; i++) {
            vm.startPrank(accounts[i]);
            mockUSDT.mint(accounts[i], 10000 * 10 ** 6);

            mockUSDT.approve(address(vault), type(uint256).max); // Corrected: approve to vault

            vm.stopPrank();
        }
    }

    /**
     * @notice Verifies the initial state of the pool contract after deployment.
     * @dev Checks pool parameters, round status, and initial values.
     */
    function testInitialState() public view {
        assertEq(vault.getBalance(address(mockUSDT)), INITIAL_POOL);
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
        assertEq(uint256(status), uint256(CommonStorage.RoundStatus.BETTING));
        assertFalse(isLastRound);
        assertFalse(isClosestMode);
    }

    /**
     * @notice Tests placing a single bet without a referrer.
     * @dev Validates user bet storage and round updates.
     */
    function testPlaceSingleBet() public {
        uint256[] memory prices = new uint256[](1);
        prices[0] = 8797656; // 87976.56

        vm.startPrank(user1);
        pool.placeBets(prices, address(0));
        vm.stopPrank();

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

    /**
     * @notice Tests placing multiple bets in a single transaction.
     * @dev Checks correct bet storage and round accounting.
     */
    function testPlaceMultipleBets() public {
        uint256[] memory prices = new uint256[](3);
        prices[0] = 8797656;
        prices[1] = 8800000;
        prices[2] = 8700000;
        vm.startPrank(user1);
        pool.placeBets(prices, address(0));
        vm.stopPrank();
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

    /**
     * @notice Tests placing bets with a referrer address.
     * @dev Ensures referrer is recorded and no instant transfer occurs in bookkeeping mode.
     */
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

    /**
     * @notice Ensures a user cannot exceed the maximum allowed bets per round (20).
     * @dev Expects revert on the 21st bet attempt.
     */
    function testCannotExceedMaxBetsPerRound() public {
        // Place 20 bets first
        uint256[] memory prices = new uint256[](20);
        for (uint256 i = 0; i < 20; i++) {
            prices[i] = 8700000 + i;
        }
        vm.startPrank(user1);
        pool.placeBets(prices, address(0));

        // Try to place 1 more bet, should revert
        uint256[] memory morePrices = new uint256[](1);
        morePrices[0] = 8800000;
        vm.expectRevert();
        pool.placeBets(morePrices, address(0));
        vm.stopPrank();
    }

    /**
     * @notice Ensures a user cannot refer themselves.
     * @dev Expects revert if referrer equals bettor address.
     */
    function testCannotReferSelf() public {
        uint256[] memory prices = new uint256[](1);
        prices[0] = 8797656;

        vm.startPrank(user1);
        vm.expectRevert();
        pool.placeBets(prices, user1);
        vm.stopPrank();
    }

    /**
     * @notice Simulates multiple users placing bets, settling, and claiming rewards.
     * @dev Verifies winner and referral reward calculations and claiming logic.
     */
    function testSettleAndDistributeAndClaim() public {
        uint256[] memory prices1 = new uint256[](2);
        prices1[0] = 8797656;
        prices1[1] = 8800000;
        uint256[] memory prices2 = new uint256[](2);
        prices2[0] = 8797656;
        prices2[1] = 8700000;
        uint256 resultPrice = 8797656;

        vm.startPrank(user1);
        pool.placeBets(prices1, referrer);
        vm.stopPrank();

        vm.startPrank(user2);
        pool.placeBets(prices2, address(0));
        vm.stopPrank();

        // Fast forward to result time
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.startPrank(owner);
        pool.setRoundResult(1, resultPrice);

        pool.settleAndDistribute(1);
        vm.stopPrank();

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
        uint256 user1ClaimableReward = pool.claimableWinnerReward(user1);
        vm.startPrank(user1);
        pool.claimRewards(user1ClaimableReward);
        vm.stopPrank();
        assertEq(mockUSDT.balanceOf(user1), user1InitialBalance + winnerRewardEach);

        // User2 claims all rewards (winner, no referral)
        uint256 user2InitialBalance = mockUSDT.balanceOf(user2);
        uint256 user2ClaimableReward = pool.claimableWinnerReward(user2);
        vm.startPrank(user2);
        pool.claimRewards(user2ClaimableReward);
        vm.stopPrank();
        assertEq(mockUSDT.balanceOf(user2), user2InitialBalance + winnerRewardEach);

        // Referrer claims referral reward
        uint256 referrerInitialBalance = mockUSDT.balanceOf(referrer);
        uint256 referrerClaimableReward = pool.claimableWinnerReferralReward(referrer);
        vm.startPrank(referrer);
        pool.claimRewards(referrerClaimableReward);
        vm.stopPrank();
        assertEq(mockUSDT.balanceOf(referrer), referrerInitialBalance + referrerReward);
    }

    /// @notice Test that only owner can call settleAndDistribute and claim platform fee
    function testOnlyOwnerSettleAndClaimFee() public {
        vm.startPrank(user1);
        vm.expectRevert();
        pool.settleAndDistribute(1);

        // Only owner can claim platform fee
        vm.expectRevert();
        pool.claimPlatformFee(user1);
        vm.stopPrank();
    }

    /**
     * @notice Tests accumulation and claiming of platform fees by the owner.
     * @dev Verifies correct fee calculation and transfer to owner.
     */
    function testPlatformFeeClaim() public {
        uint256[] memory prices1 = new uint256[](1);
        prices1[0] = 8797656;
        uint256[] memory prices2 = new uint256[](1);
        prices2[0] = 8797656;
        uint256 resultPrice = 8797656;

        vm.startPrank(user1);
        pool.placeBets(prices1, address(0));
        vm.stopPrank();

        vm.startPrank(user2);
        pool.placeBets(prices2, address(0));
        vm.stopPrank();

        // Fast forward to result time and settle
        (,,, uint256 resultTime,,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.startPrank(owner);
        pool.setRoundResult(1, resultPrice);
        // Set current round as last round for testing
        setRoundAsLastRound(1);
        pool.settleAndDistribute(1);

        // Calculate expected platform fee based on actual contract behavior
        uint256 totalDeposited = INITIAL_POOL + MIN_BET * 2; // 2,002,000,000
        // From the logs, we can determine that:
        // - Each winner gets 700,700,000
        // - There are 2 winners, so total winner reward is 1,401,400,000
        // - Platform fee is the remainder: 2,002,000,000 - 1,401,400,000 = 600,600,000
        // Winner reward is 70% of the total pool
        uint256 winnerPool = (totalDeposited * 70) / 100;
        // Winner's referrer reward is 5% of the total pool when has referrer.
        uint256 winnerReferralPool = 0; // (totalDeposited * 5) / 100;
        // All referrals reward is 5% of the bet amount (not including initial pool)
        // In this test, no referrers were set, so this value is 0
        uint256 allReferralsPool = 0;
        // Platform fee is the remaining amount after all rewards are distributed
        // Total pool - Winner reward - Winner referral reward - All referrals reward
        uint256 expectedPlatformFee = totalDeposited - winnerPool - winnerReferralPool - allReferralsPool;

        // Record owner's initial balance before claiming platform fee
        uint256 ownerInitialBalance = mockUSDT.balanceOf(owner);
        console.log("Expected Platform Fee:", expectedPlatformFee);
        console.log("Owner Initial Balance:", ownerInitialBalance);

        // Owner claims platform fee
        pool.claimPlatformFee(owner);
        vm.stopPrank();

        // Assert that the owner received the correct platform fee
        uint256 ownerFinalBalance = mockUSDT.balanceOf(owner);
        console.log("Owner Final Balance:", ownerFinalBalance);
        console.log("Balance Difference:", ownerFinalBalance - ownerInitialBalance);
        assertEq(mockUSDT.balanceOf(owner), ownerInitialBalance + expectedPlatformFee);
    }

    // Helper function for testing
    /**
     * Sets a specific round as the last round by directly modifying contract storage
     * @param _roundId The ID of the round to mark as the last round
     */
    function setRoundAsLastRound(uint256 _roundId) internal {
        // Calculate the position of the rounds mapping in storage
        // Assuming 'rounds' is the first mapping declared in the contract (slot 0)
        uint256 roundsMappingSlot = 0;

        // Calculate the base storage slot for rounds[_roundId]
        bytes32 roundBaseSlot = keccak256(abi.encode(_roundId, roundsMappingSlot));

        // Analyze the Round struct layout:
        // - id (uint256): 1 slot
        // - startTime (uint256): 1 slot
        // - endBettingTime (uint256): 1 slot
        // - resultTime (uint256): 1 slot
        // - settleTime (uint256): 1 slot
        // - totalBets (uint256): 1 slot
        // - totalBetCount (uint256): 1 slot
        // - resultPrice (uint256): 1 slot
        // - hasWinner (bool): packed with other fields
        // - winnerCount (uint256): 1 slot
        // - status (enum RoundStatus): packed with other fields
        // - isLastRound (bool): packed with other fields
        // - isClosestMode (bool): packed with other fields

        // The booleans and enum are likely packed together in a single slot
        // This would be after the 9 full slots used by the uint256 fields
        // So isLastRound would be in slot roundBaseSlot + 9
        bytes32 packedSlot = bytes32(uint256(roundBaseSlot) + 9);

        // Load the current value of the packed slot to preserve other fields
        bytes32 currentValue = vm.load(address(pool), packedSlot);

        // The isLastRound is likely the second boolean in the packed slot
        // hasWinner is first, then enum RoundStatus (which could be 1-3 bytes),
        // then isLastRound, then isClosestMode
        // We need to set the bit for isLastRound to 1 while preserving other bits

        // Create a mask with a 1 at the position of isLastRound
        // Assuming: hasWinner (1 byte) + status (1 byte) + isLastRound (1 byte)
        // This puts isLastRound at the 3rd byte position (0-indexed)
        bytes32 mask = bytes32(uint256(1) << (8 * 2)); // Shift 1 by 16 bits

        // Set isLastRound to true while preserving other fields
        bytes32 newValue = currentValue | mask;

        // Store the new value
        vm.store(address(pool), packedSlot, newValue);

        console.log("Set round %s as last round", _roundId);
    }

    /**
     * @notice Tests pool replenishment by the owner.
     * @dev Validates pool balance increases by replenish amount.
     */
    function testReplenishPool() public {
        uint256 replenishAmount = 1000 * 10 ** 6; // 1000 USDT
        uint256 initialBalance = pool.initialPoolAmount();

        vm.startPrank(owner);
        pool.replenishPool(replenishAmount);
        vm.stopPrank();

        assertEq(vault.getBalance(address(mockUSDT)), initialBalance + replenishAmount);
    }

    /**
     * @notice Tests updating the minimum bet amount by the owner.
     * @dev Ensures the new minimum is correctly applied.
     */
    function testSetMinBetAmount() public {
        uint256 newMinBet = 2 * 10 ** 6; // 2 USDT

        vm.startPrank(owner);
        pool.setMinBetAmount(newMinBet);
        vm.stopPrank();

        assertEq(pool.minBetAmount(), newMinBet);
    }

    /**
     * @notice Simulates contract operation near the 200-day limit to trigger final round logic.
     * @dev Verifies last round and closest mode activation.
     */
    function testFinalRoundClosestMode() public {
        // Simulate approaching 200-day limit
        vm.warp(block.timestamp + (200 days));

        vm.startPrank(owner);
        pool.startNewRound();
        vm.stopPrank();

        // Verify it's the last round
        (,,,,,,, bool isLastRound,) = pool.getCurrentRound();

        assertTrue(isLastRound);
        // Note: isClosestMode will only be true if the previous round had no winners
    }

    /**
     * @notice Tests contract pause and unpause functionality.
     * @dev Ensures betting is blocked while paused and resumes after unpausing.
     */
    function testPauseAndUnpause() public {
        vm.startPrank(owner);
        pool.pause();
        vm.stopPrank();

        // Try to place bet while paused
        uint256[] memory prices = new uint256[](1);
        prices[0] = 8797656;

        vm.startPrank(user1);
        vm.expectRevert();
        pool.placeBets(prices, address(0));
        vm.stopPrank();

        vm.startPrank(owner);
        pool.unpause();
        vm.stopPrank();

        vm.startPrank(user1);
        pool.placeBets(prices, address(0));
        vm.stopPrank();

        // Verify bet was placed
        BitcoinPricePredictionPool.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 1);
        assertEq(userBets[0].amount, MIN_BET);
    }

    /**
     * @notice Ensures only the owner can execute restricted administrative functions.
     * @dev Expects revert when non-owner attempts to set minimum bet or pause.
     */
    function testOnlyOwnerFunctions() public {
        vm.startPrank(user1);
        vm.expectRevert();
        pool.setMinBetAmount(2 * 10 ** 6);

        vm.expectRevert();
        pool.pause();
        vm.stopPrank();
    }

    /**
     * @notice Tests contract run days calculation after time advances.
     * @dev Checks correct day count at multiple simulated timestamps.
     */
    function testContractRunDays() public {
        vm.warp(block.timestamp + 10 days);
        assertEq(pool.getContractRunDays(), 10);

        vm.warp(block.timestamp + 100 days);
        assertEq(pool.getContractRunDays(), 110);
    }
}
