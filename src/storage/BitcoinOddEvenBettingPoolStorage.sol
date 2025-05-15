// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {CommonStorage} from "./CommonStorage.sol";
import {IVault} from "../interfaces/IVault.sol";

/**
 * @title BitcoinOddEvenBettingPoolStorage
 * @notice Storage contract for Bitcoin Odd/Even betting pool.
 * @dev Contains enums, structs, storage variables, and events for the Odd/Even betting pool.
 *      Inherits base round and common pool storage from CommonStorage.
 */
contract BitcoinOddEvenBettingPoolStorage is CommonStorage {
    /**
     * @notice Enum representing the bet type: EVEN or ODD.
     * @dev EVEN = 0, ODD = 1.
     */
    enum BetType {
        EVEN,
        ODD
    }

    /**
     * @notice Struct representing a betting round.
     * @dev Includes base round info, total odd/even bets, and the result.
     * @param base The base round struct from CommonStorage.
     * @param oddTotalCounts Total number of ODD bets in this round.
     * @param evenTotalCounts Total number of EVEN bets in this round.
     * @param result The result of the round (EVEN/ODD).
     */
    struct Round {
        CommonStorage.BaseRound base;
        uint256 oddTotalCounts;
        uint256 evenTotalCounts;
        BetType result;
    }

    /// @notice Duration of each round in seconds.
    uint256 public roundDuration;

    /// @notice Mapping of roundId to round details.
    mapping(uint256 => Round) public rounds;

    // -------------------------------- Events --------------------------------

    /**
     * @notice Emitted when a user places a bet on the current round.
     * @param roundId The round ID.
     * @param user The address of the user placing the bet.
     * @param evenTotalCounts The total EVEN bets after this bet.
     * @param oddTotalCounts The total ODD bets after this bet.
     * @param referrer The referrer address (if any).
     * @param betTime The timestamp of the bet.
     */

    event BetPlaced(
        uint256 indexed roundId,
        address indexed user,
        uint256 evenTotalCounts,
        uint256 oddTotalCounts,
        address referrer,
        uint256 betTime
    );

    /**
     * @notice Emitted when a round is locked and betting is closed.
     * @param roundId The round ID that is locked.
     * @param endBettingTime The timestamp when betting ended.
     */
    event RoundLocked(uint256 indexed roundId, uint256 endBettingTime);

    /**
     * @notice Emitted when the result of a round is submitted.
     * @param roundId The round ID.
     * @param result The result of the round (EVEN or ODD).
     * @param resultBtcPrice The BTC price used to determine the result.
     */
    event ResultSubmitted(uint256 indexed roundId, BetType result, uint256 resultBtcPrice);

    /**
     * @notice Emitted when a round is settled and rewards are distributed.
     * @param roundId The round ID.
     * @param poolTotal The total pool amount for this round.
     * @param platformFees The platform fees collected from this round.
     */
    event RoundSettled(uint256 indexed roundId, uint256 poolTotal, uint256 platformFees);

    /**
     * @notice Emitted when the round duration is updated by the owner.
     * @param oldDuration The old round duration (in seconds).
     * @param newDuration The new round duration (in seconds).
     */
    event RoundDurationUpdated(uint256 oldDuration, uint256 newDuration);
}
