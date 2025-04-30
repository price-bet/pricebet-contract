// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IVault} from "../interfaces/IVault.sol";

/**
 * @title BitcoinOddEvenBettingPoolStorage
 * @dev Contains enums, structs, storage variables, and events for BitcoinOddEvenBettingPool.
 */
abstract contract BitcoinOddEvenBettingPoolStorage {
    // Enum for bet type: ODD or EVEN
    enum BetType {
        ODD,
        EVEN
    }

    // Enum for round state
    enum RoundState {
        BETTING,
        LOCKED,
        RESULTED,
        SETTLED
    }

    /**
     * @dev Struct for individual bet information.
     */
    struct Bet {
        address user; // Address of bettor
        BetType betType; // ODD or EVEN
        uint256 amount; // Amount bet
        bool claimed; // Whether reward has been claimed
        address referrer; // Referrer address, if any
    }

    /**
     * @dev Struct for round information.
     */
    struct Round {
        uint256 id; // Round ID
        uint256 startTime; // Start timestamp
        uint256 lockTime; // Betting lock timestamp
        uint256 resultTime; // Result announcement timestamp
        uint256 settleTime; // Settlement time
        RoundState state; // Current round state
        uint256 oddTotal; // Total ODD bets in  pool
        uint256 evenTotal; // Total EVEN bets in pool
        BetType result; // Actual result: ODD or EVEN
        uint256 bitcoinPrice; // Bitcoin price at result time
        uint256 digitSum; // Sum of all digits in the Bitcoin price
        uint256 winnerTotal; // Total winning bet amount in SMALL pool
        bool isSettled; // Whether the round is settled
    }

    /**
     * @dev Struct for user rewards.
     */
    struct UserRewards {
        uint256 pendingRewards; // Pending rewards to be claimed
        uint256 claimedRewards; // Total rewards claimed
        uint256 referralRewards; // Total referral rewards earned
    }

    /**
     * @dev Struct for user statistics.
     */
    struct UserStats {
        uint256 totalBets; // Total number of bets placed
        uint256 totalBetAmount; // Total amount bet
        uint256 totalWins; // Total number of wins
        uint256 totalWinAmount; // Total amount won
        uint256 totalLosses; // Total number of losses
        uint256 totalReferrals; // Total number of referrals
        uint256 totalReferralRewards; // Total referral rewards earned
    }

    /// @notice Vault contract for all user funds and reward management.
    IVault public oddEvenVault;

    // USDT token contract
    IERC20 public usdtToken;

    // Pool threshold: 100 USDT (6 decimals for USDT)
    uint256 public constant POOL_THRESHOLD = 100 * 10 ** 6;

    // Platform fee percentage (e.g. 5% = 500)
    uint256 public platformFeePercentage;

    // Referral reward percentage (e.g. 5% = 500)
    uint256 public referralPercentage;

    // Percentage denominator (10000 = 100%)
    uint256 public constant PERCENTAGE_DENOMINATOR = 10000;

    // Winner reward percentage (90% = 9000)
    uint256 public constant WINNER_PERCENTAGE = 9000;

    // Current round ID
    uint256 public currentRoundId;

    // Round duration (default 30 minutes)
    uint256 public roundDuration;

    // Mapping of round information
    mapping(uint256 => Round) public rounds;

    // Mapping of user bets: roundId => user => bets[]
    mapping(uint256 => mapping(address => Bet[])) public userBets;

    // Mapping of round users: roundId => users[]
    mapping(uint256 => address[]) public roundUsers;

    // Mapping of user rewards (including pending and referral rewards)
    mapping(address => UserRewards) public userRewards;

    // Mapping of user => referrer (1-1)
    mapping(address => address) public userReferrers;

    // Mapping of admin addresses
    mapping(address => bool) public admins;

    // Total platform fees collected (can be withdrawn by owner)
    uint256 public totalPlatformFees;

    // Mapping of user statistics
    mapping(address => UserStats) internal userStats;

    // ----------- Events -----------

    event RoundCreated(uint256 indexed roundId, uint256 startTime, uint256 lockTime, uint256 resultTime);
    event BetPlaced(uint256 indexed roundId, address indexed user, BetType betType, uint256 amount, address referrer);
    event RoundLocked(uint256 indexed roundId, uint256 lockTime);
    event ResultSubmitted(uint256 indexed roundId, BetType result, uint256 bitcoinPrice, uint256 digitSum);
    event RoundSettled(uint256 indexed roundId, uint256 poolTotal, uint256 platformFees);
    event RewardClaimed(uint256 indexed roundId, address indexed user, uint256 amount);
    event ReferralRewardPaid(address indexed referrer, address indexed bettor, uint256 amount);
    event PlatformFeePercentageUpdated(uint256 oldPercentage, uint256 newPercentage);
    event ReferralPercentageUpdated(uint256 oldPercentage, uint256 newPercentage);
    event RoundDurationUpdated(uint256 oldDuration, uint256 newDuration);
    event AdminAdded(address indexed admin);
    event AdminRemoved(address indexed admin);
    event PlatformFeesWithdrawn(address indexed to, uint256 amount);
    event EmergencyWithdrawal(address indexed token, address indexed to, uint256 amount);
}
