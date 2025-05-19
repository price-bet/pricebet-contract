// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {IVault} from "../interfaces/IVault.sol";

/**
 * @title CommonStorage
 * @notice Contains shared enums, structs, storage variables, and events for betting pools.
 * @dev Storage variables are organized for gas efficiency and clarity.
 */
contract CommonStorage {
    // ---------------------- Type Definitions ----------------------

    /**
     * @notice Enum representing the current status of a betting round.
     * @dev BETTING: open for bets, LOCKED: closed for bets, RESULTED: result submitted, SETTLED: round settled.
     */
    enum RoundStatus {
        BETTING,
        LOCKED,
        RESULTED,
        SETTLED
    }

    /**
     * @notice Enum for Chainlink automation actions.
     * @dev LOCK: lock round, REVEAL_SETTLE: reveal result and settle, START_NEXT: start next round.
     */
    enum Action {
        LOCK,
        REVEAL_SETTLE,
        START_NEXT
    }

    /**
     * @notice Struct with base round information.
     * @dev Contains round IDs, timestamps, results, and status.
     */
    struct BaseRound {
        uint256 id; // Unique identifier for the round
        uint256 startTime; // Round start timestamp
        uint256 endBettingTime; // Betting close timestamp
        uint256 resultTime; // Result reveal timestamp
        uint256 settleTime; // Settlement timestamp
        uint256 resultBtcPrice; // Final BTC price for this round
        uint256 totalBetCounts; // Total bets placed
        uint256 winnerTotalCounts; // Total winning bets
        RoundStatus status; // Current round status
    }

    /**
     * @notice Struct for tracking user rewards.
     * @dev Tracks winner, referral, and pending/claimed rewards.
     */
    struct UserRewards {
        uint256 winnerReward;
        uint256 winnerReferralReward;
        uint256 referralBetReward;
        uint256 pendingRewards;
        uint256 claimedRewards;
    }

    /**
     * @notice Struct for information about a user's bet.
     * @dev Stores bet count and value.
     */
    struct Bet {
        uint256 betCounts;
        uint256 betValue;
    }

    /**
     * @notice Struct for user statistics.
     * @dev Tracks history and performance.
     */
    struct UserStats {
        uint256 totalBetCounts;
        uint256 totalWins;
        uint256 totalLosses;
        uint256 totalReferrals;
        uint256 totalReferralRewards;
    }

    // ---------------------- Constants ----------------------

    /// @notice Number of seconds in a day (for time calculations).
    uint256 public constant SECONDS_PER_DAY = 86400;

    /// @notice Maximum duration in days for a round.
    uint256 public constant MAX_DURATION_DAYS = 200;

    /// @notice Percentage denominator (10000 = 100%).
    uint256 public constant PERCENTAGE_DENOMINATOR = 10000;

    /// @notice Winner referral percentage (5% of pool for winner referrers).
    uint256 public constant WINNER_REFERRAL_PERCENTAGE = 500;

    // ---------------------- Contract References ----------------------

    /// @notice ERC20 token used for betting (e.g., USDT).
    IERC20 public usdtToken;

    /// @notice Chainlink BTC/USD price feed.
    AggregatorV3Interface public btcPriceFeed;

    /// @notice Vault contract reference.
    IVault public vault;

    // ---------------------- Configuration Variables ----------------------

    /// @notice Current round ID, incremented for each new round.
    uint256 public currentRoundId;

    /// @notice Timestamp of pool launch.
    uint256 public launchTimestamp;

    /// @notice Maximum bets per transaction/round (anti-DoS).
    uint256 public maxBetsPerRound;

    /// @notice Minimum bet amount (in smallest USDT unit).
    uint256 public minBetAmount;

    /// @notice Winner pool percentage (configurable).
    uint256 public WINNER_PERCENTAGE;

    /// @notice Platform fee percentage.
    uint256 public platformFeePercentage;

    /// @notice Referral bet reward percentage.
    uint256 public referralBetPercentage;

    // ---------------------- Accounting Variables ----------------------

    /// @notice Total platform fees collected (withdrawable by owner).
    uint256 public totalPlatformFees;

    // ---------------------- Mappings ----------------------

    /// @notice User address => UserRewards struct.
    mapping(address => UserRewards) public userRewards;

    /// @notice User address => their referrer address.
    mapping(address => address) public userReferrers;

    /// @notice User address => UserStats struct.
    mapping(address => UserStats) public userStats;

    /// @notice roundId => array of bettor addresses.
    mapping(uint256 => address[]) public roundBettors;

    /// @notice roundId => (user => hasBet).
    mapping(uint256 => mapping(address => bool)) public isBettorInRound;

    /// @notice roundId => array of all bet values in that round.
    mapping(uint256 => uint256[]) public roundbetValueList;

    /// @notice roundId => (betValue => exists).
    mapping(uint256 => mapping(uint256 => bool)) public isBetValueInRound;

    /// @notice roundId => (user => (betValue => betCounts)).
    mapping(uint256 => mapping(address => mapping(uint256 => uint256))) public userBetCounts;

    /**
     * @notice roundId => (user => array of Bet structs).
     * @dev Each Bet contains bet amount, price, timestamp, etc.
     */
    mapping(uint256 => mapping(address => Bet[])) public userBets;

    // ---------------------- Events ----------------------

    /**
     * @notice Emitted when maximum bets per round is updated.
     * @param newMaxBets The new maximum allowed.
     */
    event MaxBetsPerRoundChanged(uint256 newMaxBets);

    /**
     * @notice Emitted when a user claims rewards.
     * @param user The user claiming.
     * @param amount The claimed amount.
     */
    event RewardClaimed(address indexed user, uint256 amount);

    /**
     * @notice Emitted when platform fee is claimed.
     * @param to The recipient.
     * @param amount The fee amount.
     */
    event PlatformFeeClaimed(address indexed to, uint256 amount);

    /**
     * @notice Emitted when a referral reward is paid.
     * @param referrer The referrer.
     * @param bettor The bettor who triggered the reward.
     * @param amount The reward amount.
     */
    event ReferralRewardPaid(address indexed referrer, address indexed bettor, uint256 amount);

    /**
     * @notice Emitted when platform fee percentage is updated.
     * @param oldPercentage Previous value.
     * @param newPercentage New value.
     */
    event PlatformFeePercentageUpdated(uint256 oldPercentage, uint256 newPercentage);

    /**
     * @notice Emitted when referral percentage is updated.
     * @param oldPercentage Previous value.
     * @param newPercentage New value.
     */
    event ReferralPercentageUpdated(uint256 oldPercentage, uint256 newPercentage);

    /**
     * @notice Emitted when a new vault is created.
     * @param underlyingToken The token managed.
     * @param vault The vault address.
     */
    event VaultCreated(address indexed underlyingToken, address indexed vault);

    /**
     * @notice Emitted when a new round is created.
     * @param roundId The round ID.
     * @param startTime Start timestamp.
     * @param endBettingTime Betting close timestamp.
     * @param resultTime Result reveal timestamp.
     * @param settleTime Settlement timestamp.
     */
    event RoundCreated(
        uint256 indexed roundId, uint256 startTime, uint256 endBettingTime, uint256 resultTime, uint256 settleTime
    );

    /**
     * @notice Emitted when a round is locked and betting is closed.
     * @param roundId The round ID that is locked.
     * @param endBettingTime The timestamp when betting ended.
     */
    event RoundLocked(uint256 indexed roundId, uint256 endBettingTime);

    /**
     * @notice Emitted when a round result is set.
     * @param roundId The round ID.
     * @param originBtcPrice Origin BTC price.
     * @param result Final result.
     * @param winnerTotalCounts Number of winning bets.
     */
    event RoundResulted(uint256 indexed roundId, uint256 originBtcPrice, uint256 result, uint256 winnerTotalCounts);

    /**
     * @notice Emitted when a round is settled and rewards are distributed.
     * @param roundId The round ID.
     * @param poolTotal The total pool amount for this round.
     * @param platformFees The platform fees collected from this round.
     */
    event RoundSettled(uint256 indexed roundId, uint256 poolTotal, uint256 platformFees);

    /**
     * @notice Emitted when automation check is performed.
     * @param roundId The round ID.
     * @param timestamp The check time.
     * @param action The action type.
     */
    event AutomationCheckPerformed(uint256 indexed roundId, uint256 timestamp, uint8 action);
}
