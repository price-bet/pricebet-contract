// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IVault} from "../interfaces/IVault.sol";
/**
 * @title CommonStorage
 * @dev Contains shared enums, structs, storage variables, and events for betting pools.
 */

contract CommonStorage {
    ///@notice Enum for round status
    enum RoundStatus {
        BETTING, // Round is open for betting
        LOCKED, // Betting is closed, waiting for result
        RESULTED, // Price result has been submitted
        SETTLED // Round is settled and completed

    }

    /// @notice Enum for chainlink actions .
    enum Action {
        LOCK,
        REVEAL_SETTLE,
        START_NEXT
    }

    // Standardized base round struct
    struct BaseRound {
        uint256 id;
        uint256 startTime;
        uint256 endBettingTime;
        uint256 resultTime;
        uint256 settleTime;
        uint256 resultBtcPrice;
        uint256 digitSum;
        uint256 totalBetCounts;
        uint256 winnerTotalCounts;
        RoundStatus status;
    }

    /// @notice Struct for user rewards.
    struct UserRewards {
        uint256 winnerReward; // Accumulated rewards earned from winning predictions
        uint256 winnerReferralReward; // Accumulated rewards earned as a referrer of winners
        uint256 referralBetReward; // Accumulated rewards earned from referring bettors
        uint256 pendingRewards; // Total rewards pending to be claimed
        uint256 claimedRewards; // Total rewards already claimed
    }

    /// @notice Information about a user's bet.
    struct Bet {
        uint256 betCounts; // bet Counts
        uint256 betValue; // User's bet value
    }

    /// @notice Struct for user statistics.
    struct UserStats {
        uint256 totalBetCounts; // Total number of bets placed
        uint256 totalWins; // Total number of wins
        uint256 totalLosses; // Total number of losses
        uint256 totalReferrals; // Total number of referrals
        uint256 totalReferralRewards; // Total referral rewards earned
    }

    // --------------------- Common Storage Variables ---------------------

    /// @notice USDT token contract
    IERC20 public usdtToken;

    /// @notice Chainlink BTC/USD Price Feed interface
    AggregatorV3Interface public btcPriceFeed;

    /// @notice Current round ID
    uint256 public currentRoundId;

    // Constants
    uint256 public constant SECONDS_PER_DAY = 86400;
    uint256 public constant MAX_DURATION_DAYS = 200;

    // Vault and token references
    IVault public vault;

    // Pool configuration
    uint256 public launchTimestamp;
    uint256 public maxBetsPerRound;

    /// @notice Percentage denominator (10000 = 100%)
    uint256 public constant PERCENTAGE_DENOMINATOR = 10000;

    /// @notice winner referral percentage
    uint256 public constant WINNER_REFERRAL_PERCENTAGE = 500; // 5% pool for  prediction

    /// @notice winner percentage
    uint256 public WINNER_PERCENTAGE;

    /// @notice Mapping of user rewards (including pending and referral rewards)
    mapping(address => UserRewards) public userRewards;

    /// @notice Mapping of user => referrer (1-1)
    mapping(address => address) public userReferrers;

    /// @notice Mapping of user statistics
    mapping(address => UserStats) internal userStats;

    /// @notice Mapping from round ID to all bettor addresses.
    mapping(uint256 => address[]) public roundBettors;

    // Mapping of user bets: roundId => user => bets[]
    mapping(uint256 => mapping(address => Bet[])) public userBets;

    /// @notice Platform fee percentage
    uint256 public platformFeePercentage;

    /// @notice referral bets percentage
    uint256 public referralBetPercentage;

    /// @notice Total platform fees collected (can be withdrawn by owner)
    uint256 public totalPlatformFees;

    /// @notice Minimum bet amount (in USDT smallest unit).
    uint256 public minBetAmount;

    // --------------------- Common Events ---------------------
    event MaxBetsPerRoundChanged(uint256 newMaxBets);

    /// @notice Emitted when a user claims rewards
    event RewardClaimed(address indexed user, uint256 amount);

    /// @notice Emitted when the platform fee is claimed.
    event PlatformFeeClaimed(address indexed to, uint256 amount);

    /// @notice Emitted when a referral reward is paid
    event ReferralRewardPaid(address indexed referrer, address indexed bettor, uint256 amount);

    /// @notice Emitted when platform fee percentage is updated
    event PlatformFeePercentageUpdated(uint256 oldPercentage, uint256 newPercentage);

    /// @notice Emitted when referral percentage is updated
    event ReferralPercentageUpdated(uint256 oldPercentage, uint256 newPercentage);

    /// @notice Emitted when a new vault is created
    event VaultCreated(address underlyingToken, address vault);

    /// @notice Emitted when round status is updated by automation
    event RoundStatusUpdated(uint256 indexed roundId, RoundStatus newStatus);

    /// @notice Emitted when a round result is set.
    event RoundResulted(uint256 indexed roundId, uint256 resultPrice, uint256 winnerTotalCounts);

    /// @notice Emitted when price update is triggered by automation
    event PriceUpdateTriggered(uint256 indexed roundId, uint256 timestamp);

    /// @notice Emitted when automation check is performed
    event AutomationCheckPerformed(uint256 indexed roundId, uint256 timestamp, uint8 action);
}
