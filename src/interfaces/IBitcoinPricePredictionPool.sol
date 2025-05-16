// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ICommon} from "./ICommon.sol";
import {CommonStorage} from "../storage/CommonStorage.sol";

/// @title Interface for Bitcoin Price Prediction Pool
/// @notice Declares all external user/admin functions for the prediction pool.
interface IBitcoinPricePredictionPool is ICommon {
    /// @notice Replenish the pool with additional funds (owner only).
    /// @param amount Amount to add to the pool.
    function replenishPool(uint256 amount) external;

    /**
     * @notice Get all information of a specific round
     * @param roundId The ID of the round to query
     * @return id The round ID
     * @return startTime The start time of the round
     * @return endBettingTime The time when betting ends
     * @return resultTime The time when the result is determined
     * @return settleTime The time when the round is settled
     * @return resultBtcPrice The BTC price result for the round
     * @return totalBetCounts Total number of bets in the round
     * @return winnerTotalCounts Total number of winners in the round
     * @return status The status of the round (uint8)
     * @return isLastRound Whether this is the last round
     * @return isClosestMode Whether this round is in "closest mode"
     */
    function getRoundInfo(uint256 roundId)
        external
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint256 settleTime,
            uint256 resultBtcPrice,
            uint256 totalBetCounts,
            uint256 winnerTotalCounts,
            uint8 status,
            bool isLastRound,
            bool isClosestMode
        );

    function getCurrentRoundInfo()
        external
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint256 settleTime,
            uint256 resultBtcPrice,
            uint256 totalBetCounts,
            uint256 winnerTotalCounts,
            uint8 status,
            bool isLastRound,
            bool isClosestMode
        );

    /// @notice Get the number of bettors for a specific price in a round.
    /// @param roundId Round ID.
    /// @param price Predicted price.
    /// @return count Number of bettors for that price.
    function getPriceBettorCount(uint256 roundId, uint256 price) external view returns (uint256 count);

    /**
     * @notice Get the current round's reward information
     * @return roundId Current round ID
     * @return totalPool Total pool amount (initial pool + current round bets)
     * @return winnerRewardTotal Total reward allocated for winners (if any)
     * @return winnerReferralReward Estimated reward per winning bet (if winners exist)
     * @return status Current round status
     */
    function getCurrentRoundRewards()
        external
        view
        returns (
            uint256 roundId,
            uint256 totalPool,
            uint256 winnerRewardTotal,
            uint256 winnerReferralReward,
            uint8 status
        );
    /**
     * @notice Shifts the BTC price right by (decimals - 2) digits and rounds based on the next digit, keeping only 2 decimals.
     * @dev The precision is automatically obtained from btcPriceFeed.decimals(). For example, if decimals is 8 and price is 1234567890, the result will be 1235 (representing 12.35).
     * @param _originBtcprice The original BTC price with btcPriceFeed.decimals() precision.
     * @return resultBtcPrice The BTC price rounded to 2 decimals (as integer, e.g. 12.35 => 1235).
     */
    function getResultBtcPrice(uint256 _originBtcprice) external view returns (uint256 resultBtcPrice);
}
