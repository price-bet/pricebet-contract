// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../storage/BitcoinOddEvenBettingPoolStorage.sol";
import "./IUserStats.sol";

/**
 * @title IBitcoinOddEvenBettingPool
 * @dev Interface for the BitcoinOddEvenBettingPool contract.
 *      Only function declarations, no struct/enum definitions.
 *      This version is optimized for the simplified betting model (no poolType, only odd/even).
 */
interface IBitcoinOddEvenBettingPool is IUserStats {
    /**
     * @dev Get all bets placed by a user in a specific round.
     * @param roundId The round identifier.
     * @param user The address of the user.
     * @return Array of Bet structs for the user in the round.
     */
    function getUserBets(uint256 roundId, address user)
        external
        view
        returns (BitcoinOddEvenBettingPoolStorage.Bet[] memory);

    /**
     * @dev Get detailed information for a specific round.
     * @param roundId The round identifier.
     * @return id Round id.
     * @return startTime Round start timestamp.
     * @return lockTime Betting lock timestamp.
     * @return resultTime Result reveal timestamp.
     * @return settleTime Settlement timestamp.
     * @return state Current round state.
     * @return oddTotal Total amount bet on odd.
     * @return evenTotal Total amount bet on even.
     * @return result The result (odd/even).
     * @return bitcoinPrice Bitcoin price at result time.
     * @return digitSum Digit sum of the price.
     * @return isSettled Whether the round is settled.
     */
    function getRoundInfo(uint256 roundId)
        external
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 lockTime,
            uint256 resultTime,
            uint256 settleTime,
            BitcoinOddEvenBettingPoolStorage.RoundStatus state,
            uint256 oddTotal,
            uint256 evenTotal,
            BitcoinOddEvenBettingPoolStorage.BetType result,
            uint256 bitcoinPrice,
            uint256 digitSum,
            bool isSettled
        );

    /**
     * @dev Get info for the current round.
     * @return id Round id.
     * @return startTime Round start timestamp.
     * @return lockTime Betting lock timestamp.
     * @return resultTime Result reveal timestamp.
     * @return state Current round state.
     * @return oddTotal Total amount bet on odd.
     * @return evenTotal Total amount bet on even.
     * @return timeRemaining Time in seconds to next phase or 0 if ended.
     */
    function getCurrentRound()
        external
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 lockTime,
            uint256 resultTime,
            BitcoinOddEvenBettingPoolStorage.RoundStatus state,
            uint256 oddTotal,
            uint256 evenTotal,
            uint256 timeRemaining
        );

    /**
     * @dev Get the number of unique bettors in a round.
     * @param roundId The round identifier.
     * @return Number of unique bettors.
     */
    function getRoundBettorCount(uint256 roundId) external view returns (uint256);

    /**
     * @dev Get the total amount bet in a round.
     * @param roundId The round identifier.
     * @return Total amount bet.
     */
    function getRoundTotalBets(uint256 roundId) external view returns (uint256);
}
