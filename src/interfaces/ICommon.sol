// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {CommonStorage} from "../storage/CommonStorage.sol";

/**
 * @title ICommon
 * @dev Common interface for user statistics across betting pools.
 *      Contains shared user-related state queries.
 */
interface ICommon {
    /// @notice Place multiple bets for the current round.
    /// @param _bets Array of bet values (one per bet).
    /// @param referrer Referrer address (zero address if none).
    function placeBets(CommonStorage.Bet[] calldata _bets, address referrer) external;

    /**
     * @dev Get all bets placed by a user in a specific round.
     * @param _roundId The round identifier.
     * @param user The address of the user.
     * @return Array of Bet structs for the user in the round.
     */
    function getUserBets(uint256 _roundId, address user) external view returns (CommonStorage.Bet[] memory);

    /**
     * @notice Get the number of bettors for a specific round.
     * @param _roundId Round ID.
     * @return Number of bettors.
     */
    function getRoundBettorCount(uint256 _roundId) external view returns (uint256);

    /**
     * @notice Returns all bettors' addresses for a specific round.
     * @param _roundId The round ID to query.
     * @return Array of addresses of all bettors in the round.
     */
    function getRoundBettors(uint256 _roundId) external view returns (address[] memory);

    /**
     * @notice Returns all bet values for a specific round.
     * @param roundId The round ID to query.
     * @return Array of all bet values placed in the round.
     */
    function getRoundBetValueList(uint256 roundId) external view returns (uint256[] memory);

    /// @notice Claim the accumulated platform fee (owner only).
    /// @param to Address to receive the platform fee.
    function claimPlatformFee(address to) external;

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
        returns (
            uint256 pendingRewards,
            uint256 claimedRewards,
            uint256 winnerReward,
            uint256 winnerReferralReward,
            uint256 referralBetReward
        );

    /**
     * @dev Get betting and reward statistics for a user.
     * @param user The address of the user.
     * @return totalBetCounts Total number of bets.
     * @return totalWins Total number of winning bets.
     * @return totalLosses Total number of losing bets.
     * @return totalReferrals Total number of referral bets.
     * @return totalReferralRewards Total referral rewards earned.
     */
    function getUserStats(address user)
        external
        view
        returns (
            uint256 totalBetCounts,
            uint256 totalWins,
            uint256 totalLosses,
            uint256 totalReferrals,
            uint256 totalReferralRewards
        );

    /**
     * @notice Returns the BaseRound struct for a specific round.
     * @param roundId The round ID to query.
     * @return base The BaseRound struct for the given round.
     */
    function getBaseRound(uint256 roundId) external view returns (CommonStorage.BaseRound memory base);

    /**
     * @dev Get the user's win rate (×10000, e.g., 5000 = 50%).
     * @param user The address of the user.
     * @return winRate Win rate in basis points.
     */
    function getUserWinRate(address user) external view returns (uint256 winRate);

    /**
     * @dev Get user's net profit and profit percentage (×10000, e.g., 5000 = 50%).
     * @param user The address of the user.
     * @return netProfit Net profit (win - bet).
     * @return profitPercentage Profit percentage in basis points.
     */
    function getUserProfitLoss(address user) external view returns (int256 netProfit, int256 profitPercentage);

    /**
     * @dev Claim a specific amount of pending rewards.
     * @param amount The amount of rewards to claim (cannot exceed available pending rewards).
     */
    function claimRewards(uint256 amount) external;

    /// @notice Set the minimum bet amount (owner only).
    /// @param minBetAmount New minimum bet amount.
    function setMinBetAmount(uint256 minBetAmount) external;

    function submitRoundResult(uint256 _roundId, uint256 _resultPrice) external;

    /// @notice start new round on the base of last round.
    function startNewRound() external;
}
