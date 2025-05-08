// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IVault} from "../interfaces/IVault.sol";
import {IUserStats} from "../interfaces/IUserStats.sol";
import {CommonStorage} from "../storage/CommonStorage.sol";

/**
 * @title CommonPool
 * @notice Base contract providing common functionality for prediction pools
 * @dev Implements common user statistics, reward management, and referral tracking
 */
abstract contract CommonPool is
    Initializable,
    PausableUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable,
    CommonStorage,
    IUserStats
{
    // Constants
    uint256 public constant SECONDS_PER_DAY = 86400;
    uint256 public constant MAX_DURATION_DAYS = 200;

    // Vault and token references
    IVault public vault;

    // Pool configuration
    uint256 public initialPoolAmount;
    uint256 public launchTimestamp;
    uint256 public maxBetsPerRound;

    // Events
    event PoolInitialized(uint256 initialAmount, uint256 timestamp);
    event MaxBetsPerRoundChanged(uint256 newMaxBets);
    event PoolReplenished(uint256 amount, uint256 newBalance);

    /**
     * @notice Initialize the common pool functionality
     * @param _usdtToken USDT token contract address
     * @param _vault Vault contract address for asset custody
     * @param _initialPoolAmount Initial pool amount
     * @param _minBetAmount Minimum bet amount
     * @param _referralBetPercentage Percentage for referral bet rewards
     */
    function __CommonPool_init(
        address _usdtToken,
        address _vault,
        uint256 _initialPoolAmount,
        uint256 _minBetAmount,
        uint256 _referralBetPercentage
    ) internal onlyInitializing {
        require(_usdtToken != address(0), "Invalid USDT token address");
        require(_vault != address(0), "Invalid vault address");
        require(_initialPoolAmount > 0, "Initial pool must be greater than 0");
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");

        usdtToken = IERC20(_usdtToken);
        vault = IVault(_vault);
        initialPoolAmount = _initialPoolAmount;
        minBetAmount = _minBetAmount;
        launchTimestamp = block.timestamp;
        referralBetPercentage = _referralBetPercentage;
        maxBetsPerRound = 20; // Default value
    }

    /**
     * @notice Set the maximum number of bets per user per round (onlyOwner)
     * @param _maxBets New maximum bets per round
     */
    function setMaxBetsPerRound(uint256 _maxBets) external onlyOwner {
        require(_maxBets > 0 && _maxBets <= 100, "Invalid max bets");
        maxBetsPerRound = _maxBets;
        emit MaxBetsPerRoundChanged(_maxBets);
    }

    /**
     * @notice Set minimum bet amount (only callable by owner)
     * @param _minBetAmount New minimum bet amount
     */
    function setMinBetAmount(uint256 _minBetAmount) external override onlyOwner whenNotPaused {
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");
        minBetAmount = _minBetAmount;
    }

    /**
     * @notice Replenish the pool (only callable by owner)
     * @param _amount Amount to add
     */
    function replenishPool(uint256 _amount) external onlyOwner whenNotPaused {
        require(_amount > 0, "Amount must be greater than 0");
        usdtToken.approve(address(vault), _amount);
        vault.deposit(msg.sender, _amount);

        if (_amount > initialPoolAmount) {
            initialPoolAmount = _amount;
        }

        emit PoolReplenished(_amount, usdtToken.balanceOf(address(vault)));
    }

    /**
     * @notice Deploy the vault contract
     * @param token_ Token address
     * @param vault_ Vault address
     */
    function deployVault(address token_, address vault_) external onlyOwner whenNotPaused {
        _deployVault(token_, vault_);
    }

    /**
     * @notice Deploy the vault contract (internal implementation)
     * @param underlyingToken Token address
     * @param vault_ Vault address
     */
    function _deployVault(address underlyingToken, address vault_) internal {
        vault = IVault(vault_);
        vault.initialize(underlyingToken, address(this));
        emit VaultCreated(underlyingToken, vault_);
    }

    /**
     * @notice Get comprehensive statistics for a user
     * @param user Address of the user
     * @return totalBetCounts Total number of bets placed by the user
     * @return totalWins Total number of winning bets
     * @return totalWinAmount Total amount won by the user
     * @return totalLosses Total number of losing bets
     * @return totalReferrals Total number of referrals made by the user
     * @return totalReferralRewards Total referral rewards earned by the user
     */
    function getUserStats(address user)
        external
        view
        override
        returns (
            uint256 totalBetCounts,
            uint256 totalWins,
            uint256 totalWinAmount,
            uint256 totalLosses,
            uint256 totalReferrals,
            uint256 totalReferralRewards
        )
    {
        UserStats storage stats = userStats[user];
        return (
            stats.totalBetCounts,
            stats.totalWins,
            stats.totalWinAmount,
            stats.totalLosses,
            stats.totalReferrals,
            stats.totalReferralRewards
        );
    }

    /**
     * @notice Get user's win rate (wins / total bets * 10000)
     * @param user Address of the user
     * @return winRate User's win rate, multiplied by 10000 (e.g. 5000 = 50%)
     */
    function getUserWinRate(address user) external view override returns (uint256 winRate) {
        UserStats storage stats = userStats[user];
        uint256 totalGames = stats.totalWins + stats.totalLosses;
        if (totalGames == 0) {
            return 0;
        }
        return (stats.totalWins * 10000) / totalGames;
    }

    /**
     * @notice Returns user's reward info.
     * @param user The address of the user.
     * @return pendingRewards The amount of rewards pending for the user.
     * @return claimedRewards The amount of rewards already claimed by the user.
     * @return winnerReward The amount of rewards earned from winning predictions.
     * @return winnerReferralReward The amount of rewards earned as a referrer of winners.
     * @return referralBetReward The amount of rewards earned from referring bettors.
     */
    function getUserRewards(address user)
        external
        view
        override
        returns (
            uint256 pendingRewards,
            uint256 claimedRewards,
            uint256 winnerReward,
            uint256 winnerReferralReward,
            uint256 referralBetReward
        )
    {
        UserRewards storage rewards = userRewards[user];
        return (
            rewards.pendingRewards,
            rewards.claimedRewards,
            rewards.winnerReward,
            rewards.winnerReferralReward,
            rewards.referralBetReward
        );
    }

    /**
     * @notice Returns the net profit and profit percentage of a user
     * @param user The address of the user
     * @return netProfit Net profit (winAmount - betAmount)
     * @return profitPercentage Profit rate in basis points (10000 = 100%)
     */
    function getUserProfitLoss(address user)
        external
        view
        override
        returns (int256 netProfit, int256 profitPercentage)
    {
        UserStats storage stats = userStats[user];
        uint256 totalBetAmount = stats.totalBetCounts * minBetAmount;

        if (totalBetAmount == 0) {
            return (0, 0);
        }

        netProfit = int256(stats.totalWinAmount) - int256(totalBetAmount);
        profitPercentage = (netProfit * 10000) / int256(totalBetAmount);
        return (netProfit, profitPercentage);
    }

    /**
     * @notice Allows users to claim a specific amount of their accumulated rewards
     * @dev This includes winner rewards, winner referral rewards, and referral bet rewards
     * @param amount The specific amount of rewards to claim
     */
    function claimRewards(uint256 amount) external override nonReentrant whenNotPaused {
        require(amount > 0, "Amount must be greater than 0");

        UserRewards storage rewards = userRewards[msg.sender];
        require(rewards.pendingRewards >= amount, "Insufficient pending rewards");

        rewards.pendingRewards -= amount;
        rewards.claimedRewards += amount;

        vault.withdraw(msg.sender, msg.sender, amount);

        emit RewardClaimed(msg.sender, amount);
    }

    /**
     * @notice Claim the accumulated platform fee (owner only)
     * @param to Address to receive the platform fee
     */
    function claimPlatformFee(address to) external override onlyOwner nonReentrant {
        require(totalPlatformFees > 0, "No platform fee");
        require(to != address(0), "Invalid recipient address");

        uint256 fee = totalPlatformFees;
        totalPlatformFees = 0;

        vault.withdraw(to, to, fee);

        emit PlatformFeesWithdrawn(to, fee);
    }

    /**
     * @notice Check if the contract is nearing the 200-day deadline
     * @return Whether nearing deadline
     */
    function isNearingDeadline() public view returns (bool) {
        return (block.timestamp - launchTimestamp > (MAX_DURATION_DAYS - 10) * SECONDS_PER_DAY);
    }

    /**
     * @notice Get the number of days the contract has been running
     * @return Number of days
     */
    function getContractRunDays() public view returns (uint256) {
        return (block.timestamp - launchTimestamp) / SECONDS_PER_DAY;
    }

    /**
     * @notice Set platform fee percentage (only callable by owner)
     * @param _percentage New platform fee percentage
     */
    function setPlatformFeePercentage(uint256 _percentage) external onlyOwner {
        require(_percentage <= 3000, "Percentage cannot exceed 30%");
        uint256 oldPercentage = platformFeePercentage;
        platformFeePercentage = _percentage;
        emit PlatformFeePercentageUpdated(oldPercentage, _percentage);
    }

    /**
     * @notice Set referral bet percentage (only callable by owner)
     * @param _percentage New referral bet percentage
     */
    function setReferralBetPercentage(uint256 _percentage) external onlyOwner {
        require(_percentage <= 1000, "Percentage cannot exceed 10%");
        uint256 oldPercentage = referralBetPercentage;
        referralBetPercentage = _percentage;
        emit ReferralPercentageUpdated(oldPercentage, _percentage);
    }

    /**
     * @notice Get overall pool statistics
     * @return poolTotalBalance Current pool balance in vault
     * @return totalPlatformFee Total platform fee accumulated
     * @return runningDays Number of days since contract launch
     * @return minBetAmount_ Current minimum bet amount
     * @return maxBetsPerRound_ Current max bets per user per round
     */
    function getPoolStatistics()
        external
        view
        returns (
            uint256 poolTotalBalance,
            uint256 totalPlatformFee,
            uint256 runningDays,
            uint256 minBetAmount_,
            uint256 maxBetsPerRound_
        )
    {
        poolTotalBalance = usdtToken.balanceOf(address(vault));
        totalPlatformFee = totalPlatformFees;
        runningDays = (block.timestamp - launchTimestamp) / SECONDS_PER_DAY;
        minBetAmount_ = minBetAmount;
        maxBetsPerRound_ = maxBetsPerRound;
    }

    /**
     * @notice Pause the contract (only callable by owner)
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpause the contract (only callable by owner)
     */
    function unpause() external onlyOwner {
        _unpause();
    }
}
