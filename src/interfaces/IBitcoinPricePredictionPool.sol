// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../storage/BitcoinPricePredictionPoolStorage.sol";
import "./IUserStats.sol";

/// @title Interface for Bitcoin Price Prediction Pool
/// @notice Declares all external user/admin functions for the prediction pool.
interface IBitcoinPricePredictionPool is IUserStats {
    /// @notice Place multiple bets for the current round.
    /// @param predictedPrices Array of predicted prices (one per bet).
    /// @param referrer Referrer address (zero address if none).
    function placeBets(uint256[] calldata predictedPrices, address referrer) external;

    /// @notice Claim the accumulated platform fee (owner only).
    /// @param to Address to receive the platform fee.
    function claimPlatformFee(address to) external;

    /// @notice Replenish the pool with additional funds (owner only).
    /// @param amount Amount to add to the pool.
    function replenishPool(uint256 amount) external;

    /// @notice Set the minimum bet amount (owner only).
    /// @param minBetAmount New minimum bet amount.
    function setMinBetAmount(uint256 minBetAmount) external;

    /// @notice Set the maximum number of bets per user per round (owner only).
    /// @param maxBets New maximum bets per round.
    function setMaxBetsPerRound(uint256 maxBets) external;

    /// @notice Pause the contract (owner only).
    function pause() external;

    /// @notice Unpause the contract (owner only).
    function unpause() external;

    /// @notice Get information of the current round.
    /// @return id Round ID
    /// @return startTime Round start time
    /// @return endBettingTime End of betting period
    /// @return resultTime Time when result will be announced
    /// @return totalBets Total bet amount in this round
    /// @return totalBetCount Number of bets in this round
    /// @return status Current round status
    /// @return isLastRound Whether this is the last round
    /// @return isClosestMode Whether closest prediction mode is active
    function getCurrentRound()
        external
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint256 totalBets,
            uint256 totalBetCount,
            uint8 status,
            bool isLastRound,
            bool isClosestMode
        );

    /// @notice Get all bets of a user in a specific round.
    /// @param roundId Round ID.
    /// @param user User address.
    /// @return betsArray Array of user's bets in this round.
    function getUserBets(uint256 roundId, address user)
        external
        view
        returns (BitcoinPricePredictionPoolStorage.Bet[] memory betsArray);

    /// @notice Check if the contract is nearing the 200-day deadline.
    /// @return nearing Whether nearing deadline.
    function isNearingDeadline() external view returns (bool nearing);

    /// @notice Get the number of days the contract has been running.
    /// @return daysElapsed Number of days.
    function getContractRunDays() external view returns (uint256 daysElapsed);

    /// @notice Get the number of bettors for a specific round.
    /// @param roundId Round ID.
    /// @return count Number of bettors.
    function getRoundBettorCount(uint256 roundId) external view returns (uint256 count);

    /// @notice Get the number of bettors for a specific price in a round.
    /// @param roundId Round ID.
    /// @param price Predicted price.
    /// @return count Number of bettors for that price.
    function getPriceBettorCount(uint256 roundId, uint256 price) external view returns (uint256 count);

    /// @notice Get overall pool statistics for frontend/statistical use.
    /// @return poolTotalBalance Current pool balance (including initialPoolAmount and all bets)
    /// @return totalPlatformFee Total platform fee accumulated
    /// @return runningDays Number of days since contract launch
    /// @return minBetAmount_ Current minimum bet amount
    /// @return maxBetsPerRound_ Current max bets per user per round
    function getPoolStatistics()
        external
        view
        returns (
            uint256 poolTotalBalance,
            uint256 totalPlatformFee,
            uint256 runningDays,
            uint256 minBetAmount_,
            uint256 maxBetsPerRound_
        );

    /**
     * @notice Get the current round's reward information
     * @return roundId Current round ID
     * @return totalPool Total pool amount (initial pool + current round bets)
     * @return winnerRewardTotal Total reward allocated for winners (if any)
     * @return winnerRewardPerBet Estimated reward per winning bet (if winners exist)
     * @return referralRewardTotal Total referral rewards available
     * @return status Current round status
     */
    function getCurrentRoundRewards()
        external
        view
        returns (
            uint256 roundId,
            uint256 totalPool,
            uint256 winnerRewardTotal,
            uint256 winnerRewardPerBet,
            uint256 referralRewardTotal,
            CommonStorage.RoundStatus status
        );
}
