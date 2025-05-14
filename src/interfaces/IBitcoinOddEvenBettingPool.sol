// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ICommon} from "./ICommon.sol";
import {CommonStorage} from "../storage/CommonStorage.sol";

/**
 * @title IBitcoinOddEvenBettingPool
 * @dev Interface for the BitcoinOddEvenBettingPool contract.
 *      Only function declarations, no struct/enum definitions.
 *      This version is optimized for the simplified betting model (no poolType, only odd/even).
 */
interface IBitcoinOddEvenBettingPool is ICommon {
    /**
     * @notice Returns detailed information about a round.
     * @param roundId The round ID.
     * @return id The round ID.
     * @return startTime The round's start timestamp.
     * @return endBettingTime The timestamp when betting locks.
     * @return resultTime The timestamp when result is submitted.
     * @return settleTime The timestamp when settlement is allowed.
     * @return resultBtcPrice The Bitcoin price at result time.
     * @return digitSum The digit sum of the Bitcoin price.
     * @return totalBetCounts The total bet counts in this round.
     * @return winnerTotalCounts The total winner bet counts in this round.
     * @return status The current status of the round.
     * @return oddTotalCounts Total amount bet on odd.
     * @return evenTotalCounts Total amount bet on even.
     * @return result The result of the round (0 = EVEN, 1 = ODD).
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
            uint256 digitSum,
            uint256 totalBetCounts,
            uint256 winnerTotalCounts,
            uint8 status,
            uint256 oddTotalCounts,
            uint256 evenTotalCounts,
            uint8 result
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
            uint256 digitSum,
            uint256 totalBetCounts,
            uint256 winnerTotalCounts,
            uint8 status,
            uint256 oddTotalCounts,
            uint256 evenTotalCounts,
            uint8 result
        );

    /**
     * @notice Get the current round's reward information
     * @return roundId Current round ID
     * @return totalPool Total pool amount (odd + even bets)
     * @return winnerRewardTotal Total reward allocated for winners (if any)
     * @return oddPotentialReward Potential reward if ODD wins (per MIN_BET_AMOUNT)
     * @return evenPotentialReward Potential reward if EVEN wins (per MIN_BET_AMOUNT)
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
            uint256 oddPotentialReward,
            uint256 evenPotentialReward,
            uint256 referralRewardTotal,
            uint8 status
        );
}
