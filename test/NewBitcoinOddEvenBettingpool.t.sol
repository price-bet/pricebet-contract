// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {BitcoinOddEvenBettingPool} from "../src/core/BitcoinOddEvenBettingPool.sol";
import {MockERC20} from "./mocks/MockERC20.sol";
import {MockChainlinkAggregator} from "./mocks/MockChainlinkAggregator.sol";
import {MockVault} from "./mocks/MockVault.sol";
import {CommonStorage} from "../src/storage/CommonStorage.sol";

contract BitcoinOddEvenBettingPoolTest is Test {
    BitcoinOddEvenBettingPool public pool;
    MockERC20 public usdtToken_mock;
    MockChainlinkAggregator public btcPriceFeed_mock;
    MockVault public vault_mock;
    
    address public owner;
    address public user1;
    address public user2;
    address public user3;
    
    uint256 public constant MIN_BET_AMOUNT = 100;
    uint256 public constant PLATFORM_FEE_PERCENTAGE = 500; // 5%
    uint256 public constant REFERRAL_PERCENTAGE = 500; // 5%
    
    function setUp() public {
        owner = makeAddr("owner");
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");
        user3 = makeAddr("user3");
        
        vm.startPrank(owner);
        
        // Deploy mock contracts
        usdtToken_mock = new MockERC20("USDT", "USDT", 6);
        btcPriceFeed_mock = new MockChainlinkAggregator(8);
        vault_mock = new MockVault();
        
        // Deploy and initialize pool
        pool = new BitcoinOddEvenBettingPool();
        pool.initialize(
            owner,
            address(usdtToken_mock),
            address(vault_mock),
            PLATFORM_FEE_PERCENTAGE,
            REFERRAL_PERCENTAGE,
            MIN_BET_AMOUNT,
            address(btcPriceFeed_mock)
        );
        
        // Initialize vault
        vault_mock.initialize(address(usdtToken_mock), address(pool));
        
        // Mint USDT to users
        usdtToken_mock.mint(user1, 1000000);
        usdtToken_mock.mint(user2, 1000000);
        usdtToken_mock.mint(user3, 1000000);
        
        vm.stopPrank();
    }
    
    // ---------------------- Initialization Tests ----------------------
    function test_Initialization() public {
        assertEq(address(pool.usdtToken()), address(usdtToken_mock));
        assertEq(pool.minBetAmount(), MIN_BET_AMOUNT);
        assertEq(pool.platformFeePercentage(), PLATFORM_FEE_PERCENTAGE);
        assertEq(pool.referralBetPercentage(), REFERRAL_PERCENTAGE);
        assertEq(pool.currentRoundId(), 1);
        
        (uint256 id, uint256 startTime, uint256 endBettingTime, uint256 resultTime, uint256 settleTime, 
         uint256 resultBtcPrice, uint256 totalBetCounts, uint256 winnerTotalCounts, uint8 status,
         uint256 oddTotalCounts, uint8 result) = pool.getRoundInfo(1);
         
        assertEq(id, 1);
        assertEq(status, 0); // BETTING = 0
        assertEq(endBettingTime - startTime, 5 minutes);
        assertEq(resultTime - startTime, 25 minutes);
        assertEq(settleTime - startTime, 30 minutes);
        assertEq(oddTotalCounts, 0);
        assertEq(totalBetCounts, 0);
    }
    
    // ---------------------- Betting Tests ----------------------
    function test_PlaceBet() public {
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
        
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({
            betCounts: 1,
            betValue: 0 // EVEN
        });
        
        pool.placeBets(bets, address(0));
        
        assertEq(pool.getUserBets(1, user1).length, 1);
        assertEq(pool.getUserBets(1, user1)[0].betCounts, 1);
        assertEq(pool.getUserBets(1, user1)[0].betValue, 0);
        
        vm.stopPrank();
    }
    
    function test_PlaceMultipleBets() public {
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT * 3);
        
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](3);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // EVEN
        bets[1] = CommonStorage.Bet({betCounts: 1, betValue: 1}); // ODD
        bets[2] = CommonStorage.Bet({betCounts: 1, betValue: 0}); // EVEN
        
        pool.placeBets(bets, address(0));
        
        assertEq(pool.getUserBets(1, user1).length, 3);
        assertEq(pool.getRoundBettorCount(1), 1);
        
        vm.stopPrank();
    }
    
    function test_InvalidBet() public {
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
        
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({
            betCounts: 0, // Invalid bet count
            betValue: 0
        });
        
        vm.expectRevert();
        pool.placeBets(bets, address(0));
        
        vm.stopPrank();
    }
    
    // ---------------------- Referral System Tests ----------------------
    function test_ReferralReward() public {
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
        
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({
            betCounts: 1,
            betValue: 0
        });
        
        pool.placeBets(bets, user2); // user2 is referrer
        
        (uint256 totalBetCounts, uint256 totalWins, uint256 totalLosses, uint256 totalReferrals, uint256 totalReferralRewards) = pool.getUserStats(user2);
        assertEq(totalReferrals, 1);
        
        vm.stopPrank();
    }
    
    // ---------------------- Round Lifecycle Tests ----------------------
    function test_RoundLifecycle() public {
        // Place bets
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0});
        pool.placeBets(bets, address(0));
        vm.stopPrank();
        
        // Lock round
        vm.warp(block.timestamp + 5 minutes);
        vm.startPrank(owner);
        pool.lockRound();
        
        // Set result
        btcPriceFeed_mock.setPrice(50000 * 1e8); // Even number
        vm.warp(block.timestamp + 20 minutes);
        pool.submitRoundResult(1, 50000 * 1e8);
        
        // Verify round status and result
        (,,,,,,,,uint8 status, uint256 oddTotalCounts, uint8 result) = pool.getRoundInfo(1);
        assertEq(uint8(status), 2); // RESULTED
        assertEq(result, 0); // EVEN
    }
    
    // ---------------------- Platform Fee Tests ----------------------
    function test_PlatformFee() public {
        // Place bets
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0});
        pool.placeBets(bets, address(0));
        vm.stopPrank();
        
        // Complete round
        vm.warp(block.timestamp + 5 minutes);
        vm.startPrank(owner);
        pool.lockRound();
        btcPriceFeed_mock.setPrice(50000 * 1e8);
        vm.warp(block.timestamp + 20 minutes);
        pool.submitRoundResult(1, 50000 * 1e8);
        
        // Claim platform fee
        uint256 expectedFee = MIN_BET_AMOUNT * PLATFORM_FEE_PERCENTAGE / 10000;
        pool.claimPlatformFee(owner);
        assertEq(usdtToken_mock.balanceOf(owner), expectedFee);
        vm.stopPrank();
    }
    
    // ---------------------- Automation Tests ----------------------
    function test_Automation() public {
        // Place bets
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0});
        pool.placeBets(bets, address(0));
        vm.stopPrank();
        
        // Check upkeep
        (bool needsUpkeep, bytes memory performData) = pool.checkUpkeep("");
        assertTrue(needsUpkeep);
        
        // Perform upkeep
        vm.warp(block.timestamp + 5 minutes);
        vm.startPrank(owner);
        pool.performUpkeep(performData);
        vm.stopPrank();
        
        // Verify round is locked
        (,,,,,,,,uint8 status,,) = pool.getRoundInfo(1);
        assertEq(uint8(status), 1); // LOCKED
    }
    
    // ---------------------- Price Feed Tests ----------------------
    function test_PriceFeed() public {
        // Set price
        btcPriceFeed_mock.setPrice(50000 * 1e8);
        
        // Complete round
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
        CommonStorage.Bet[] memory bets = new CommonStorage.Bet[](1);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 0});
        pool.placeBets(bets, address(0));
        vm.stopPrank();
        
        vm.warp(block.timestamp + 5 minutes);
        vm.startPrank(owner);
        pool.lockRound();
        vm.warp(block.timestamp + 20 minutes);
        pool.submitRoundResult(1, 50000 * 1e8);
        
        // Check result
        (,,,,,,,uint256 winnerTotalCounts,,,) = pool.getRoundInfo(1);
        assertEq(winnerTotalCounts, 1); // Should win because price is even
    }
    
    // ---------------------- Reward Claiming Tests ----------------------
    function test_ClaimRewards() public {
        // Place bets
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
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
        vm.stopPrank();
        
        // Claim rewards
        vm.startPrank(user1);
        uint256 balanceBefore = usdtToken_mock.balanceOf(user1);
        pool.claimRewards(MIN_BET_AMOUNT);
        uint256 balanceAfter = usdtToken_mock.balanceOf(user1);
        assertGt(balanceAfter, balanceBefore);
    }
    
    // ---------------------- Multiple Rounds Tests ----------------------
    function test_MultipleRounds() public {
        // First round
        vm.startPrank(user1);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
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
        
        // Start new round
        pool.startNewRound();
        assertEq(pool.currentRoundId(), 2);
        
        // Place bet in new round
        vm.startPrank(user2);
        usdtToken_mock.approve(address(vault_mock), MIN_BET_AMOUNT);
        bets[0] = CommonStorage.Bet({betCounts: 1, betValue: 1});
        pool.placeBets(bets, address(0));
        vm.stopPrank();
        
        // Verify new round state
        (uint256 id,,,,,,,uint256 totalBetCounts,,uint256 oddTotalCounts,) = pool.getRoundInfo(2);
        assertEq(id, 2);
        assertEq(oddTotalCounts, 1);
        assertEq(totalBetCounts, 1);
    }
}