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
     * @dev Get all bets placed by a user in a specific round.
     * @param roundId The round identifier.
     * @param user The address of the user.
     * @return Array of Bet structs for the user in the round.
     */
    function getUserBets(uint256 roundId, address user) external view returns (CommonStorage.Bet[] memory);

    /**
     * @dev Get detailed information for a specific round.
     * @param roundId The round identifier.
     * @return id Round id.
     * @return startTime Round start timestamp.
     * @return endBettingTime Betting lock timestamp.
     * @return resultTime Result reveal timestamp.
     * @return settleTime Settlement timestamp.
     * @return status Current round status.
     * @return oddTotalCounts Total amount bet on odd.
     * @return evenTotalCounts Total amount bet on even.
     * @return result The result (odd/even).
     * @return bitcoinPrice Bitcoin price at result time.
     * @return digitSum Digit sum of the price.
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
            uint8 status,
            uint256 oddTotalCounts,
            uint256 evenTotalCounts,
            uint256 result,
            uint256 bitcoinPrice,
            uint256 digitSum
        );

    /**
     * @dev Get info for the current round.
     * @return id Round id.
     * @return startTime Round start timestamp.
     * @return endBettingTime Betting lock timestamp.
     * @return resultTime Result reveal timestamp.
     * @return status Current round status.
     * @return oddTotalCounts Total amount bet on odd.
     * @return evenTotalCounts Total amount bet on even.
     */
    function getCurrentRound()
        external
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint8 status,
            uint256 oddTotalCounts,
            uint256 evenTotalCounts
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
