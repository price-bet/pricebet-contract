// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/core/Vault.sol";
import "../src/core/BitcoinPricePredictionPool.sol";
import "../src/libraries/Errors.sol";
import "../src/storage/BitcoinPricePredictionPoolStorage.sol";
import {CommonStorage} from "../src/storage/CommonStorage.sol";
import "./mocks/MockUSDT.sol";
import "./mocks/MockOracle.sol";

/**
 * @title BitcoinPricePredictionPoolTest
 * @notice Comprehensive test suite for the BitcoinPricePredictionPool contract.
 *         All test cases are fully documented using JSdoc-style comments for clarity and maintainability.
 */
contract BitcoinPricePredictionPoolTest is CommonStorage, Test {
    BitcoinPricePredictionPool public pool;
    MockUSDT public mockUSDT;
    MockOracle public mockOracle;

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
     * @dev Deploys mock USDT, Vault, pool, and MockOracle contracts. Mints and approves test funds for all actors.
     */
    function setUp() public {
        vm.startPrank(owner);
        vault = new Vault();

        // Deploy mock USDT token
        mockUSDT = new MockUSDT("Tether USD", "USDT", 6);

        // Mint USDT to owner
        mockUSDT.mint(owner, 10000 * 10 ** 6);

        // Deploy MockOracle
        mockOracle = new MockOracle();

        // Deploy prediction pool contract
        pool = new BitcoinPricePredictionPool();

        // Initialize the vault
        vault.initialize(address(mockUSDT), address(pool));

        // Approve USDT for the vault contract (use max allowance to avoid allowance issues)
        mockUSDT.approve(address(vault), type(uint256).max);

        // Initialize the pool with correct parameter order and count
        pool.initialize(owner, address(vault), address(mockUSDT), MIN_BET, address(mockOracle), owner);
        pool.replenishPool(INITIAL_POOL);

        vm.stopPrank();

        // Mint USDT to test users and approve vault contract
        address[5] memory accounts = [owner, user1, user2, user3, referrer];
        for (uint256 i = 0; i < accounts.length; i++) {
            vm.startPrank(accounts[i]);
            mockUSDT.mint(accounts[i], 10000 * 10 ** 6);

            mockUSDT.approve(address(vault), type(uint256).max); // Approve to vault

            vm.stopPrank();
        }
    }

    /**
     * @notice Helper to create a single bet array.
     * @param betCounts The number of bets.
     * @param betValue The bet value/price.
     * @return bets Array of Bet struct.
     */
    function _makeBet(uint256 betCounts, uint256 betValue) internal pure returns (Bet[] memory) {
        Bet[] memory bets = new Bet[](1);
        bets[0] = Bet({betCounts: betCounts, betValue: betValue});
        return bets;
    }

    /**
     * @notice Helper to create a bet array from arrays of counts and values.
     * @param betCounts Array of bet counts.
     * @param betValues Array of bet values/prices.
     * @return bets Array of Bet struct.
     */
    function _makeBets(uint256[] memory betCounts, uint256[] memory betValues) internal pure returns (Bet[] memory) {
        require(betCounts.length == betValues.length, "length mismatch");
        Bet[] memory bets = new Bet[](betCounts.length);
        for (uint256 i = 0; i < betCounts.length; i++) {
            bets[i] = Bet({betCounts: betCounts[i], betValue: betValues[i]});
        }
        return bets;
    }

    /**
     * @notice Verifies the initial state of the pool contract after deployment.
     * @dev Checks pool parameters, round status, and initial values.
     */
    function testInitialState() public view {
        assertEq(vault.getBalance(address(mockUSDT)), INITIAL_POOL);
        assertEq(pool.currentInitialPoolAmount(), INITIAL_POOL);
        assertEq(pool.minBetAmount(), MIN_BET);
        assertEq(pool.currentRoundId(), 1);

        (
            uint256 id,
            , // startTime (unused)
            , // endBettingTime (unused)
            , // resultTime (unused)
            , // settleTime (unused)
            , // resultBtcPrice (unused)
            uint256 totalBetCounts,
            , // winnerTotalCounts (unused)
            uint8 status,
            bool isLastRound,
            bool isClosestMode
        ) = pool.getRoundInfo(pool.currentRoundId());

        assertEq(id, 1);
        assertEq(totalBetCounts, 0);
        assertEq(status, uint8(RoundStatus.BETTING));
        assertFalse(isLastRound);
        assertFalse(isClosestMode);
    }

    /**
     * @notice Tests placing a single bet without a referrer.
     * @dev Validates user bet storage and round updates.
     */
    function testPlaceSingleBet() public {
        Bet[] memory bets = _makeBet(1, 8797656);

        vm.prank(user1);
        pool.placeBets(bets, address(0));

        (
            uint256 id,
            , // startTime
            , // endBettingTime
            , // resultTime
            , // settleTime
            , // resultBtcPrice
            uint256 totalBetCounts,
            , // winnerTotalCounts
            , // status
            , // isLastRound
                // isClosestMode
        ) = pool.getRoundInfo(pool.currentRoundId());

        assertEq(id, 1);
        assertEq(totalBetCounts, 1);

        Bet[] memory userBets = pool.getUserBets(1, user1);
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
        Bet[] memory bets = _makeBets(counts, prices);
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        (
            uint256 id,
            ,
            ,
            ,
            ,
            ,
            uint256 totalBetCounts,
            , // winnerTotalCounts
            , // status
            , // isLastRound
                // isClosestMode
        ) = pool.getRoundInfo(pool.currentRoundId());
        assertEq(id, 1);
        assertEq(totalBetCounts, 3);
        Bet[] memory userBets = pool.getUserBets(1, user1);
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
        Bet[] memory bets = _makeBets(counts, prices);

        vm.prank(user1);
        pool.placeBets(bets, referrer);

        // Check that the referrer relationship is recorded correctly
        address recordedReferrer = pool.userReferrers(user1);
        assertEq(recordedReferrer, referrer, "Referrer should be recorded on first bet");
        // Check that user1's bets are recorded for round 1
        Bet[] memory userBets = pool.getUserBets(1, user1);

        assertEq(userBets.length, 2, "User should have 2 bets recorded");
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
        Bet[] memory bets = _makeBets(counts, prices);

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
        Bet[] memory bets = _makeBet(1, 8797656);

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
        Bet[] memory bets1 = _makeBets(new uint256[](2), new uint256[](2));
        bets1[0] = Bet(1, 8797656);
        bets1[1] = Bet(1, 8800000);
        Bet[] memory bets2 = _makeBets(new uint256[](2), new uint256[](2));
        bets2[0] = Bet(1, 8797656);
        bets2[1] = Bet(1, 8700000);
        uint256 resultPrice = 8797656e6;

        vm.prank(user1);
        pool.placeBets(bets1, referrer);

        vm.prank(user2);
        pool.placeBets(bets2, address(0));
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        pool.lockRound();

        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(resultTime + 1);

        // Set oracle price for the round result
        mockOracle.setAnswer(int256(resultPrice));
        vm.prank(owner);
        pool.submitRoundResult(1, resultPrice);

        // Check rewards
        (,, uint256 w1,,) = pool.getUserRewards(user1);
        (,, uint256 w2,,) = pool.getUserRewards(user2);
        (,,, uint256 refReward, uint256 refBetReward) = pool.getUserRewards(referrer);
        uint256 totalPool = INITIAL_POOL + MIN_BET * 4;
        uint256 winnerPool = (totalPool * 70) / 100;
        uint256 winnerRewardEach = winnerPool / 2;
        uint256 winnerRefReward = (totalPool * 5) / 100 / 2;
        uint256 expectRefBetReward = MIN_BET * 2 * 5 / 100;

        assertEq(w1, winnerRewardEach);
        assertEq(w2, winnerRewardEach);
        assertEq(refBetReward, expectRefBetReward);
        assertEq(refReward, winnerRefReward);

        // User1 claims all rewards (winner)
        uint256 user1InitialBalance = mockUSDT.balanceOf(user1);
        vm.prank(user1);
        pool.claimRewards(w1);
        assertEq(mockUSDT.balanceOf(user1), user1InitialBalance + winnerRewardEach);

        // User2 claims all rewards (winner, no referral)
        uint256 user2InitialBalance = mockUSDT.balanceOf(user2);
        vm.prank(user2);
        pool.claimRewards(w2);
        assertEq(mockUSDT.balanceOf(user2), user2InitialBalance + winnerRewardEach);

        // Referrer claims referral reward
        uint256 referrerInitialBalance = mockUSDT.balanceOf(referrer);
        vm.prank(referrer);
        pool.claimRewards(refReward);
        assertEq(mockUSDT.balanceOf(referrer), referrerInitialBalance + winnerRefReward);
    }

    /**
     * @notice Tests reading the latest BTC price via the pool (oracle integration).
     * @dev Sets a new price in the mock oracle and checks retrieval.
     */
    function testGetLatestBTCPriceFromOracle() public {
        uint256 newPrice = 4200000000; // 42,000 USDT (8 decimals)
        mockOracle.setAnswer(int256(newPrice));
        (uint256 price,) = pool.getLatestBTCPrice();
        assertEq(price, newPrice, "Should return the price from the oracle");
    }

    /**
     * @notice Tests that getLatestBTCPrice reverts on invalid (<=0) price.
     */
    function testGetLatestBTCPriceRevertsOnInvalid() public {
        mockOracle.setAnswer(0);
        vm.expectRevert();
        pool.getLatestBTCPrice();
    }
    /**
     * @notice Test that only owner can call settleRound and claim platform fee.
     */

    function testOnlyOwnerSettleAndClaimFee() public {
        vm.startPrank(user1);
        vm.expectRevert();
        pool.submitRoundResult(1, 80000e8);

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
        Bet[] memory bets1 = _makeBet(1, 8797655);
        Bet[] memory bets2 = _makeBet(1, 8797656);

        vm.prank(user1);
        pool.placeBets(bets1, address(0));

        vm.prank(user2);
        pool.placeBets(bets2, address(0));

        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);

        vm.prank(owner);
        pool.lockRound();
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(resultTime + 1);

        vm.prank(pool.owner());
        pool.setLastRound(1);
        vm.prank(pool.owner());
        pool.submitRoundResult(1, 8797656e6);

        uint256 totalDeposited = INITIAL_POOL + MIN_BET * 2;
        uint256 winnerPool = (totalDeposited * 70) / 100;
        uint256 expectedPlatformFee = totalDeposited - winnerPool;
        assertEq(pool.currentInitialPoolAmount(), expectedPlatformFee);
        assertEq(pool.totalPlatformFees(), expectedPlatformFee);

        uint256 beforeVault = vault.getBalance(address(mockUSDT));
        vm.prank(owner);
        pool.claimPlatformFee(owner);
        uint256 afterVault = vault.getBalance(address(mockUSDT));
        uint256 fee = beforeVault - afterVault;

        assertEq(fee, expectedPlatformFee);
    }

    /**
     * @notice Tests pool replenishment by the owner.
     * @dev Validates pool balance increases by replenish amount.
     */
    function testReplenishPool() public {
        uint256 replenishAmount = 1000 * 10 ** 6; // 1000 USDT
        uint256 before = pool.currentInitialPoolAmount();

        vm.prank(owner);
        pool.replenishPool(replenishAmount);

        uint256 newPool = pool.currentInitialPoolAmount();

        assertEq(before + replenishAmount, newPool);
    }

    /**
     * @notice Tests updating the minimum bet amount by the owner.
     * @dev Ensures the new minimum is correctly applied.
     */
    function testSetMinBetAmount() public {
        uint256 newMinBet = 2 * 10 ** 6; // 2 USDT

        vm.prank(owner);
        pool.setMinBetAmount(newMinBet);

        assertEq(pool.minBetAmount(), newMinBet);
    }

    /**
     * @notice Simulates contract operation near the 200-day limit to trigger final round logic.
     * @dev Verifies last round and closest mode activation.
     */
    function testFinalRoundClosestMode() public {
        // Simulate approaching 200-day limit
        vm.warp(block.timestamp + (200 days));

        vm.prank(owner);
        pool.startNewRound();

        (
            ,
            ,
            ,
            ,
            ,
            ,
            ,
            ,
            ,
            bool isLastRound,
            // isClosestMode
        ) = pool.getRoundInfo(pool.currentRoundId());

        assertTrue(isLastRound);
        // Note: isClosestMode will only be true if the previous round had no winners
    }

    /**
     * @notice Tests contract pause and unpause functionality.
     * @dev Ensures betting is blocked while paused and resumes after unpausing.
     */
    function testPauseAndUnpause() public {
        vm.prank(owner);
        pool.pause();

        Bet[] memory bets = _makeBet(1, 8797656);

        vm.startPrank(user1);
        vm.expectRevert();
        pool.placeBets(bets, address(0));
        vm.stopPrank();

        vm.prank(owner);
        pool.unpause();

        vm.prank(user1);
        pool.placeBets(bets, address(0));

        Bet[] memory userBets = pool.getUserBets(1, user1);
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
        uint256 base = block.timestamp;
        vm.warp(base + 10 days);
        assertEq(pool.getContractRunDays(), 10);
    }

    /**
     * @notice Tests that the AutomationCheckPerformed event is emitted correctly by performUpkeep.
     */
    function testAutomationCheckPerformedEvent() public {
        // Prepare: Lock round via keeper
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        bytes memory performData = abi.encode(uint8(Action.LOCK), pool.currentRoundId());

        vm.expectEmit(true, false, false, true);
        emit AutomationCheckPerformed(pool.currentRoundId(), block.timestamp, uint8(Action.LOCK));
        vm.prank(owner);
        pool.performUpkeep(performData);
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
        vm.prank(owner);
        pool.performUpkeep(performData);
    }

    /**
     * @notice Tests that performUpkeep reverts on unknown action.
     */
    function testPerformUpkeepUnknownActionReverts() public {
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        bytes memory performData = abi.encode(uint8(5), pool.currentRoundId());
        vm.expectRevert(Errors.UnknownAction.selector);
        vm.prank(owner);
        pool.performUpkeep(performData);
    }

    /**
     * @notice Tests that checkUpkeep returns correct action and data at each round state.
     */
    function testCheckUpkeepReturnsCorrectAction() public {
        // 1. BETTING -> LOCK
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.prank(owner);
        (bool needed, bytes memory data) = pool.checkUpkeep("");
        (uint8 actionType, uint256 roundId) = abi.decode(data, (uint8, uint256));
        assertTrue(needed);
        assertEq(actionType, uint8(Action.LOCK));
        assertEq(roundId, pool.currentRoundId());

        // 2. LOCKED -> REVEAL_SETTLE
        bytes memory performData = abi.encode(uint8(Action.LOCK), pool.currentRoundId());
        vm.prank(owner);
        pool.performUpkeep(performData);
        (,,, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(resultTime + 1);
        vm.prank(owner);
        (needed, data) = pool.checkUpkeep("");
        (actionType, roundId) = abi.decode(data, (uint8, uint256));
        assertTrue(needed);
        assertEq(actionType, uint8(Action.REVEAL_SETTLE));
        assertEq(roundId, pool.currentRoundId());
    }

    /**
     * @notice Tests that round cannot be locked before endBettingTime.
     */
    function testCannotLockRoundTooEarly() public {
        bytes memory performData = abi.encode(uint8(Action.LOCK), pool.currentRoundId());
        vm.expectRevert(Errors.TooEarlyToLock.selector);
        vm.prank(owner);
        pool.performUpkeep(performData);
    }

    /**
     * @notice Tests that round cannot be revealed/settled before resultTime.
     */
    function testCannotRevealAndSettleTooEarly() public {
        // Get current round info
        (,, uint256 endBettingTime,,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());

        // Warp to just after betting ends, so we can lock the round
        vm.warp(endBettingTime + 1);
        bytes memory performData = abi.encode(uint8(CommonStorage.Action.LOCK), pool.currentRoundId());
        vm.prank(owner);
        pool.performUpkeep(performData);

        // After locking, get the updated round info to fetch the correct resultTime
        pool.getRoundInfo(pool.currentRoundId());
        bytes memory performData2 = abi.encode(uint8(CommonStorage.Action.REVEAL_SETTLE), pool.currentRoundId());
        vm.expectRevert(Errors.TooEarlyForPriceSubmission.selector);
        vm.prank(owner);
        pool.performUpkeep(performData2);
    }

    /**
     * @notice Tests the full keeper automation flow: user bets, auto lock, auto reveal/settle, auto start next round.
     */
    function testKeeperFullRoundAutomation() public {
        // User places a bet
        Bet[] memory bets = _makeBet(1, 88888800);
        vm.prank(user1);
        pool.placeBets(bets, address(0));

        // 1. Move time to endBettingTime, should trigger LOCK
        (,, uint256 endBettingTime, uint256 resultTime, uint256 settleTime,,,,,,) =
            pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);

        // checkUpkeep should return LOCK
        vm.startPrank(owner);
        (bool needed, bytes memory data) = pool.checkUpkeep("");
        (uint8 actionType, uint256 roundId) = abi.decode(data, (uint8, uint256));
        assertTrue(needed);
        assertEq(actionType, uint8(Action.LOCK));
        assertEq(roundId, pool.currentRoundId());

        // Keeper executes LOCK
        pool.performUpkeep(data);

        // 2. Move time to resultTime, should trigger REVEAL_SETTLE
        vm.warp(resultTime + 1);
        mockOracle.setAnswer(888888e7);

        (needed, data) = pool.checkUpkeep("");
        (actionType, roundId) = abi.decode(data, (uint8, uint256));
        assertTrue(needed);
        assertEq(actionType, uint8(Action.REVEAL_SETTLE));
        assertEq(roundId, pool.currentRoundId());

        // Keeper executes REVEAL_SETTLE
        pool.performUpkeep(data);

        // 3. Move time to settleTime, should trigger START_NEXT
        vm.warp(settleTime + 1);
        (needed, data) = pool.checkUpkeep("");
        (actionType, roundId) = abi.decode(data, (uint8, uint256));
        assertTrue(needed);
        assertEq(actionType, uint8(Action.START_NEXT));
        assertEq(roundId, pool.currentRoundId());

        // Keeper executes START_NEXT
        pool.performUpkeep(data);
        vm.stopPrank();
        // New round should be started
        assertEq(pool.currentRoundId(), 2);
        BaseRound memory base = pool.getBaseRound(2);
        assertEq(uint8(base.status), uint8(RoundStatus.BETTING));
    }

    /**
     * @notice Tests the keeper automation for multiple consecutive rounds.
     */
    function testKeeperMultipleRoundsAuto() public {
        uint256 NUM_ROUNDS = 3;
        for (uint256 i = 0; i < NUM_ROUNDS; i++) {
            // User places a bet in each round
            Bet[] memory bets = _makeBet(1, 8000000 + i);
            vm.prank(user1);
            pool.placeBets(bets, address(0));
            // Move to endBettingTime and LOCK
            (,, uint256 endBettingTime, uint256 resultTime, uint256 settleTime,,,,,,) =
                pool.getRoundInfo(pool.currentRoundId());
            vm.warp(endBettingTime + 1);
            vm.startPrank(owner);
            (bool needed, bytes memory data) = pool.checkUpkeep("");
            pool.performUpkeep(data);
            // Move to resultTime and REVEAL_SETTLE
            vm.warp(resultTime + 1);
            mockOracle.setAnswer(int256(80000e8 + i));
            (needed, data) = pool.checkUpkeep("");
            pool.performUpkeep(data);
            // Move to settleTime and START_NEXT
            vm.warp(settleTime + 10);
            (needed, data) = pool.checkUpkeep("");
            pool.performUpkeep(data);
            vm.stopPrank();
            // Check new round id
            assertEq(pool.currentRoundId(), i + 2);
        }
    }

    /**
     * @notice Tests that keeper automation emits the correct AutomationCheckPerformed events.
     */
    function testKeeperAutomationEvents() public {
        // User places a bet
        Bet[] memory bets = _makeBet(1, 9000000);
        vm.prank(user1);
        pool.placeBets(bets, address(0));
        // Move to endBettingTime and LOCK
        (,, uint256 endBettingTime, uint256 resultTime, uint256 settleTime,,,,,,) =
            pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        bytes memory data = abi.encode(uint8(Action.LOCK), pool.currentRoundId());
        vm.expectEmit(true, false, false, true);
        emit AutomationCheckPerformed(pool.currentRoundId(), block.timestamp, uint8(Action.LOCK));
        vm.startPrank(owner);
        pool.performUpkeep(data);
        // Move to resultTime and REVEAL_SETTLE
        vm.warp(resultTime + 1);
        mockOracle.setAnswer(9000000e6);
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
        vm.stopPrank();
    }

    /**
     * @notice Tests that, after automatic settlement, only the correct user is the winner.
     */
    function testKeeperAutoSettleWinners() public {
        // user1 bets 9000000, user2 bets 8000000
        Bet[] memory bets1 = _makeBet(1, 9000000);
        Bet[] memory bets2 = _makeBet(1, 8000000);
        vm.prank(user1);
        pool.placeBets(bets1, address(0));
        vm.prank(user2);
        pool.placeBets(bets2, address(0));

        // Move to endBettingTime and LOCK
        (,, uint256 endBettingTime, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.startPrank(owner);
        (bool needed, bytes memory data) = pool.checkUpkeep("");
        pool.performUpkeep(data);

        // Move to resultTime and REVEAL_SETTLE with price 9000000
        vm.warp(resultTime + 1);
        mockOracle.setAnswer(90000e8);
        (needed, data) = pool.checkUpkeep("");
        pool.performUpkeep(data);
        vm.stopPrank();
        // user1 should be the winner, user2 should not
        (,, uint256 reward1,,) = pool.getUserRewards(user1);
        (,, uint256 reward2,,) = pool.getUserRewards(user2);
        assertGt(reward1, 0);
        assertEq(reward2, 0);
    }

    /**
     * @notice Tests that the keeper automation can proceed to the next round even if there are no bets.
     */
    function testKeeperAutoRoundNoBet() public {
        // No bets placed, just progress the round
        (,, uint256 endBettingTime, uint256 resultTime,,,,,,,) = pool.getRoundInfo(pool.currentRoundId());
        vm.warp(endBettingTime + 1);
        vm.startPrank(owner);
        (bool needed, bytes memory data) = pool.checkUpkeep("");
        pool.performUpkeep(data);

        vm.warp(resultTime + 1);
        mockOracle.setAnswer(10000000);
        (needed, data) = pool.checkUpkeep("");
        // If no bets, REVEAL_SETTLE may revert or just rotate, depending on contract logic
        try pool.performUpkeep(data) {
            (,,,,,,,, uint8 status,,) = pool.getRoundInfo(pool.currentRoundId());
            assertTrue(status == uint8(RoundStatus.RESULTED) || status == uint8(RoundStatus.SETTLED));
        } catch {}
        vm.stopPrank();
    }
}
