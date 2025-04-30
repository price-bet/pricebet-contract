// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {IVault} from "../interfaces/IVault.sol";

/// @title Storage for Bitcoin Price Prediction Pool
/// @notice Defines all state variables, types, and events used in the logic contract.
abstract contract BitcoinPricePredictionPoolStorage {
    /// @notice Status of each prediction round.
    enum RoundStatus {
        BETTING, // Bets are open
        WAITING, // Waiting for result
        RESULTED, // Result has been set
        CANCELLED // Round cancelled

    }

    /// @notice Information about each prediction round.
    struct Round {
        uint256 id; // Round ID
        uint256 startTime; // Start timestamp
        uint256 endBettingTime; // End of betting period
        uint256 resultTime; // Timestamp when result can be set
        uint256 settleTime; // Timestamp when settlement can occur
        uint256 totalBets; // Total bet amount in this round
        uint256 totalBetCount; // Total number of bets (not unique users)
        uint256 resultPrice; // Result price (multiplied by 100, e.g. 8797656 means 87976.56)
        bool hasWinner; // Whether there is a winner in this round
        uint256 winnerCount; // Number of winners
        RoundStatus status; // Current status of the round
        bool isLastRound; // Whether this is the final round (close to 200 days)
        bool isClosestMode; // Whether closest prediction mode is active
    }

    /// @notice Information about a user's bet.
    struct Bet {
        uint256 amount; // Bet amount (always minBetAmount)
        uint256 predictedPrice; // User's predicted price
        bool claimed; // Whether the reward has been claimed (legacy, not used in new model)
        address referrer; // Referrer address
    }

    /// @notice Vault contract for all user funds and reward management.
    IVault public pricePredictionVault;

    /// @notice USDT token contract address.
    address public usdtToken;

    /// @notice Minimum bet amount (in USDT smallest unit).
    uint256 public minBetAmount;

    /// @notice Total pool balance (including initial and all bets).
    uint256 public poolBalance;

    /// @notice Initial pool amount (at contract deployment).
    uint256 public initialPoolAmount;

    /// @notice Current round ID.
    uint256 public currentRoundId;

    /// @notice Contract launch timestamp.
    uint256 public launchTimestamp;

    /// @notice Maximum running days (constant, e.g. 200).
    uint256 public constant MAX_DURATION_DAYS = 200;

    /// @notice Number of seconds in one day.
    uint256 public constant SECONDS_PER_DAY = 86400;

    /// @notice Winner reward percentage (e.g. 70%).
    uint256 public constant WINNER_PERCENTAGE = 70;

    /// @notice Referral reward percentage (e.g. 5%).
    uint256 public constant REFERRAL_PERCENTAGE = 5;

    /// @notice Claimable reward for winners.
    mapping(address => uint256) public claimableWinnerReward;

    /// @notice Claimable reward for winner's referrers.
    mapping(address => uint256) public claimableWinnerReferralReward;

    /// @notice Claimable reward for referrers of all bets.
    mapping(address => uint256) public claimableReferralBetReward;

    /// @notice Accumulated platform fee.
    uint256 public platformFee;

    /// @notice Maximum number of bets allowed per user per round.
    uint256 public maxBetsPerRound;

    /// @notice Mapping from round ID to round information.
    mapping(uint256 => Round) public rounds;

    /// @notice Mapping from round ID and user address to user's bets.
    mapping(uint256 => mapping(address => Bet[])) public bets;

    /// @notice Mapping from round ID and predicted price to user addresses.
    mapping(uint256 => mapping(uint256 => address[])) public priceToUsers;

    /// @notice Mapping from round ID to all bettor addresses.
    mapping(uint256 => address[]) public roundBettors;

    /// @notice Mapping from round ID to closest price difference (for closest mode).
    mapping(uint256 => uint256) public closestPriceDiff;

    /// @notice Mapping from round ID to closest predicted price (for closest mode).
    mapping(uint256 => uint256) public closestPrice;

    /// @notice  Mapping of user => referrer (1-1)
    mapping(address => address) public userReferrers;

    // ---------------- Events ----------------

    /// @notice Emitted when the vault address is set.
    event VaultSet(address indexed vault);

    /// @notice Emitted when the pool is initialized.
    event PoolInitialized(uint256 amount, uint256 timestamp);

    /// @notice Emitted when a new round starts.
    event RoundStarted(uint256 indexed roundId, uint256 startTime, uint256 endBettingTime, uint256 resultTime);

    /// @notice Emitted when a user places a bet.
    event BetPlaced(
        uint256 indexed roundId, address indexed user, uint256 amount, uint256 predictedPrice, address referrer
    );

    /// @notice Emitted when a round result is set.
    event RoundResulted(uint256 indexed roundId, uint256 resultPrice, bool hasWinner, uint256 winnerCount);

    /// @notice Emitted when a reward is booked for a user.
    event RewardBooked(uint256 indexed roundId, address indexed user, uint256 amount, string rewardType);

    /// @notice Emitted when a user claims rewards.
    event RewardClaimed(address indexed user, uint256 amount);

    /// @notice Emitted when the pool is replenished by the owner.
    event PoolReplenished(uint256 amount, uint256 newBalance);

    /// @notice Emitted when the final round is activated.
    event FinalRoundActivated(uint256 indexed roundId, uint256 activationTime);

    /// @notice Emitted when the platform fee is claimed.
    event PlatformFeeClaimed(address indexed to, uint256 amount);

    /// @notice Emitted when the maximum bets per round is changed.
    event MaxBetsPerRoundChanged(uint256 newMax);

    /// @dev Emitted when a new vault is created.
    /// @param vault The address of the vault that has been added.
    /// @param underlyingToken The underlying token of vault.
    event VaultCreated(address underlyingToken, address vault);
}
