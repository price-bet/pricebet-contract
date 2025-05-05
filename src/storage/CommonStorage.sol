// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title CommonStorage
 * @dev Contains shared enums, structs, storage variables, and events for betting pools.
 */
abstract contract CommonStorage {
    /**
     * @dev Enum for round state
     */
    enum RoundStatus {
        BETTING,
        LOCKED,
        RESULTED,
        SETTLED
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

    // --------------------- Common Storage Variables ---------------------

    /// @notice USDT token contract
    IERC20 public usdtToken;

    /// @notice Current round ID
    uint256 public currentRoundId;

    /// @notice Referral reward percentage
    uint256 public referralPercentage;

    /// @notice Percentage denominator (10000 = 100%)
    uint256 public constant PERCENTAGE_DENOMINATOR = 10000;

    /// @notice Winner reward percentage
    uint256 public constant WINNER_PERCENTAGE = 9000;

    /// @notice referral percentage
    uint256 public constant REFERRAL_PERCENTAGE = 5; // 5% for  prediction

    /// @notice Mapping of user rewards (including pending and referral rewards)
    mapping(address => UserRewards) public userRewards;

    /// @notice Mapping of user => referrer (1-1)
    mapping(address => address) public userReferrers;

    /// @notice Mapping of user statistics
    mapping(address => UserStats) internal userStats;

    /// @notice Platform fee percentage
    uint256 public platformFeePercentage;

    /// @notice Total platform fees collected (can be withdrawn by owner)
    uint256 public totalPlatformFees;

    // --------------------- Common Events ---------------------
    /// @notice Emitted when round status changed
    event RoundStatusChanged(uint256 indexed roundId, RoundStatus newStatus);

    /// @notice Emitted when a user claims rewards
    event RewardClaimed(address indexed user, uint256 amount);

    /// @notice Emitted when a referral reward is paid
    event ReferralRewardPaid(address indexed referrer, address indexed bettor, uint256 amount);

    /// @notice Emitted when platform fee percentage is updated
    event PlatformFeePercentageUpdated(uint256 oldPercentage, uint256 newPercentage);

    /// @notice Emitted when referral percentage is updated
    event ReferralPercentageUpdated(uint256 oldPercentage, uint256 newPercentage);

    /// @notice Emitted when platform fees are withdrawn
    event PlatformFeesWithdrawn(address indexed to, uint256 amount);

    /// @notice Emitted when a new vault is created
    event VaultCreated(address underlyingToken, address vault);
}
