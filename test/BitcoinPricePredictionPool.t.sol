// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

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

    function _makeBet(uint256 betCounts, uint256 betValue) internal pure returns (CommonStorage.Bet[] memory) {
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: betCounts, betValue: betValue});
        return bets;
    }

    function _makeBets(uint256[] memory betCounts, uint256[] memory betValues)
        internal
        pure
        returns (CommonStorage.Bet[] memory)
    {
        require(betCounts.length == betValues.length, "length mismatch");
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](betCounts.length);
        for (uint256 i = 0; i < betCounts.length; i++) {
            bets[i] = CommonStorage.Bet({betCounts: betCounts[i], betValue: betValues[i]});
        }
        return bets;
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
            uint256 totalBetCounts,
            uint8 status,
            bool isLastRound,
            bool isClosestMode
        ) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(totalBetCounts, 0);
        assertEq(uint256(status), uint256(CommonStorage.RoundStatus.BETTING));
        assertFalse(isLastRound);
        assertFalse(isClosestMode);
    }

    /**
     * @notice Tests placing a single bet without a referrer.
     * @dev Validates user bet storage and round updates.
     */
    function testPlaceSingleBet() public {
        CommonStorage.Bet[] memory bets = _makeBet(1, 8797656);

        vm.startPrank(user1);
        pool.placeBets(bets, address(0));
        vm.stopPrank();

        (uint256 id,,,, uint256 totalBetCounts,,,) = pool.getCurrentRound();

        assertEq(id, 1);
        assertEq(totalBetCounts, 1);

        CommonStorage.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 1);
        assertEq(userBets[0].betCounts, 1);
        assertEq(userBets[0].betValue, 8797656);
    }

    /**
     * @notice Tests placing multiple bets in a single transaction.
     * @dev Checks correct bet storage and round accounting.
     */
    function testPlaceMultipleBets() public {
        uint256[] memory counts = new uint256[](3);
        uint256[] memory prices = new uint256[](3);
        for (uint256 i = 0; i < 3; i++) {
            counts[i] = 1;
        }
        prices[0] = 8797656;
        prices[1] = 8800000;
        prices[2] = 8700000;
        CommonStorage.Bet[] memory bets = _makeBets(counts, prices);
        vm.startPrank(user1);
        pool.placeBets(bets, address(0));
        vm.stopPrank();
        (uint256 id,,,, uint256 totalBetCounts,,,) = pool.getCurrentRound();
        assertEq(id, 1);
        assertEq(totalBetCounts, 3);
        CommonStorage.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 3);
        for (uint256 i = 0; i < 3; i++) {
            assertEq(userBets[i].betCounts, 1);
            assertEq(userBets[i].betValue, prices[i]);
        }
    }

    /**
     * @notice Tests placing bets with a referrer address.
     * @dev Ensures referrer is recorded and no instant transfer occurs in bookkeeping mode.
     */
    function testPlaceBetsWithReferrer() public {
        // Prepare bet parameters: two bets with different prices
        uint256[] memory counts = new uint256[](2);
        uint256[] memory prices = new uint256[](2);
        counts[0] = 1;
        counts[1] = 1;
        prices[0] = 8797656;
        prices[1] = 8800000;
        CommonStorage.Bet[] memory bets = _makeBets(counts, prices);

        vm.prank(user1);
        pool.placeBets(bets, referrer);

        // Check that the referrer relationship is recorded correctly
        address recordedReferrer = pool.userReferrers(user1);
        assertEq(recordedReferrer, referrer, "Referrer should be recorded on first bet");
        // Check that user1's bets are recorded for round 1
        CommonStorage.Bet[] memory userBets = pool.getUserBets(1, user1);

        assertEq(userBets.length, 2, "User should have 2 bets recorded");

        // Check totalReferrals for referrer
        (,,, uint256 totalReferrals,) = pool.getUserStats(referrer);
        assertEq(totalReferrals, 1, "Referrer should have 1 referral after user's first bet");
    }

    /**
     * @notice Ensures a user cannot exceed the maximum allowed bets at once.
     * @dev Expects revert on the 21st bet attempt.
     */
    function testCannotPlaceMoreThan20BetsAtOnce() public {
        uint256[] memory counts = new uint256[](21);
        uint256[] memory prices = new uint256[](21);
        for (uint256 i = 0; i < 21; i++) {
            counts[i] = 1;
            prices[i] = 8700000 + i;
        }
        CommonStorage.Bet[] memory bets = _makeBets(counts, prices);

        vm.startPrank(user1);
        vm.expectRevert();
        pool.placeBets(bets, address(0));
        vm.stopPrank();
    }

    /**
     * @notice Ensures a user cannot refer themselves.
     * @dev Expects revert if referrer equals bettor address.
     */
    function testCannotReferSelf() public {
        CommonStorage.Bet[] memory bets = _makeBet(1, 8797656);

        vm.startPrank(user1);
        vm.expectRevert();
        pool.placeBets(bets, user1);
        vm.stopPrank();
    }

    /**
     * @notice Simulates multiple users placing bets, settling, and claiming rewards.
     * @dev Verifies winner and referral reward calculations and claiming logic.
     */
    function testSettleAndDistributeAndClaim() public {
        CommonStorage.Bet[] memory bets1 = _makeBets(new uint256[](2), new uint256[](2));
        bets1[0] = CommonStorage.Bet(1, 8797656);
        bets1[1] = CommonStorage.Bet(1, 8800000);
        CommonStorage.Bet[] memory bets2 = _makeBets(new uint256[](2), new uint256[](2));
        bets2[0] = CommonStorage.Bet(1, 8797656);
        bets2[1] = CommonStorage.Bet(1, 8700000);
        uint256 resultPrice = 8797656;

        vm.startPrank(user1);
        pool.placeBets(bets1, referrer);
        vm.stopPrank();

        vm.startPrank(user2);
        pool.placeBets(bets2, address(0));
        vm.stopPrank();

        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.startPrank(owner);
        pool.submitRoundResult(1, resultPrice);

        pool.settleAndDistribute(1);
        vm.stopPrank();

        // Check rewards
        (,, uint256 w1,,) = pool.getUserRewards(user1);
        (,, uint256 w2,,) = pool.getUserRewards(user2);
        (,,, uint256 refReward,) = pool.getUserRewards(referrer);
        uint256 totalPool = INITIAL_POOL + MIN_BET * 4;
        uint256 winnerPool = (totalPool * 70) / 100;
        uint256 winnerRewardEach = winnerPool / 2;
        uint256 referrerReward = (totalPool * 5) / 100;

        assertEq(w1, winnerRewardEach);
        assertEq(w2, winnerRewardEach);
        assertEq(refReward, referrerReward);

        // User1 claims all rewards (winner)
        uint256 user1InitialBalance = mockUSDT.balanceOf(user1);
        vm.startPrank(user1);
        pool.claimRewards(w1);
        vm.stopPrank();
        assertEq(mockUSDT.balanceOf(user1), user1InitialBalance + winnerRewardEach);

        // User2 claims all rewards (winner, no referral)
        uint256 user2InitialBalance = mockUSDT.balanceOf(user2);
        vm.startPrank(user2);
        pool.claimRewards(w2);
        vm.stopPrank();
        assertEq(mockUSDT.balanceOf(user2), user2InitialBalance + winnerRewardEach);

        // Referrer claims referral reward
        uint256 referrerInitialBalance = mockUSDT.balanceOf(referrer);
        vm.startPrank(referrer);
        pool.claimRewards(refReward);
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
        CommonStorage.Bet[] memory bets1 = _makeBet(1, 8797656);
        CommonStorage.Bet[] memory bets2 = _makeBet(1, 8797656);

        vm.startPrank(user1);
        pool.placeBets(bets1, address(0));
        vm.stopPrank();

        vm.startPrank(user2);
        pool.placeBets(bets2, address(0));
        vm.stopPrank();

        (,,, uint256 resultTime,,,,) = pool.getCurrentRound();

        vm.warp(resultTime + 1);

        vm.startPrank(owner);
        pool.submitRoundResult(1, 8797656);
        setRoundAsLastRound(1);
        pool.settleAndDistribute(1);

        uint256 totalDeposited = INITIAL_POOL + MIN_BET * 2;
        uint256 winnerPool = (totalDeposited * 70) / 100;
        uint256 expectedPlatformFee = totalDeposited - winnerPool;

        uint256 beforeVault = vault.getBalance(address(mockUSDT));
        pool.claimPlatformFee(owner);
        uint256 afterVault = vault.getBalance(address(mockUSDT));
        uint256 fee = beforeVault - afterVault;

        assertEq(fee, expectedPlatformFee);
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
        // - totalBetCounts (uint256): 1 slot
        // - totalBetCounts (uint256): 1 slot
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

        (,,,,,, bool isLastRound,) = pool.getCurrentRound();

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

        CommonStorage.Bet[] memory bets = _makeBet(1, 8797656);

        vm.startPrank(user1);
        vm.expectRevert();
        pool.placeBets(bets, address(0));
        vm.stopPrank();

        vm.startPrank(owner);
        pool.unpause();
        vm.stopPrank();

        vm.startPrank(user1);
        pool.placeBets(bets, address(0));
        vm.stopPrank();

        CommonStorage.Bet[] memory userBets = pool.getUserBets(1, user1);
        assertEq(userBets.length, 1);
        assertEq(userBets[0].betCounts, 1);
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
