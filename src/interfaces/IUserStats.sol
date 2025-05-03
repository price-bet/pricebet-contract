// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {CommonStorage} from "../storage/CommonStorage.sol";
/**
 * @title IUserStats
 * @dev Common interface for user statistics across betting pools.
 *      Contains shared user-related state queries.
 */

interface IUserStats {
    /**
     * @dev Get pending, claimed, and referral rewards for a user.
     * @param user The address of the user.
     * @return pendingRewards Unclaimed rewards.
     * @return claimedRewards Already claimed rewards.
     * @return referralRewards Total referral rewards earned.
     */
    function getUserRewards(address user)
        external
        view
        returns (uint256 pendingRewards, uint256 claimedRewards, uint256 referralRewards);

    /**
     * @dev Get betting and reward statistics for a user.
     * @param user The address of the user.
     * @return totalBets Total number of bets.
     * @return totalBetAmount Total amount bet.
     * @return totalWins Total number of winning bets.
     * @return totalWinAmount Total amount won.
     * @return totalLosses Total number of losing bets.
     * @return totalReferrals Total number of referral bets.
     * @return totalReferralRewards Total referral rewards earned.
     */
    function getUserStats(address user)
        external
        view
        returns (
            uint256 totalBets,
            uint256 totalBetAmount,
            uint256 totalWins,
            uint256 totalWinAmount,
            uint256 totalLosses,
            uint256 totalReferrals,
            uint256 totalReferralRewards
        );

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
}
