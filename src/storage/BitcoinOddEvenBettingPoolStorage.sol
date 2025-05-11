// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {CommonStorage} from "./CommonStorage.sol";
import {IVault} from "../interfaces/IVault.sol";
/**
 * @title BitcoinOddEvenBettingPoolStorage
 * @dev Contains enums, structs, storage variables, and events for BitcoinOddEvenBettingPool.
 */

contract BitcoinOddEvenBettingPoolStorage is CommonStorage {
    /**
     * @dev Struct for round information.
     */
    struct Round {
        uint256 id; // Round ID
        uint256 startTime; // Start timestamp
        uint256 endBettingTime; // End Betting timestamp
        uint256 resultTime; // Result announcement timestamp
        uint256 settleTime; // Settlement time
        RoundStatus status; // Current round status
        uint256 oddTotalCounts; // Total ODD bets counts
        uint256 evenTotalCounts; // Total EVEN bets counts
        BetType result; // Actual result: ODD or EVEN
        uint256 bitcoinPrice; // Bitcoin price at result time
        uint256 digitSum; // Sum of all digits in the Bitcoin price
        uint256 winnerTotalCounts; // Total winning bet counts
    }

    // Enum for bet type: ODD or EVEN
    enum BetType {
        ODD,
        EVEN
    }

    uint256 public roundDuration;
    // Mapping of round information
    mapping(uint256 => Round) public rounds;

    // Mapping of round users: roundId => users[]
    mapping(uint256 => address[]) public roundUsers;

    // ----------- Events -----------

    event RoundCreated(uint256 indexed roundId, uint256 startTime, uint256 endBettingTime, uint256 resultTime);
    event BetPlaced(
        uint256 indexed roundId, address indexed user, BetType betType, uint256 betCounts, address referrer
    );
    event RoundLocked(uint256 indexed roundId, uint256 endBettingTime);
    event ResultSubmitted(uint256 indexed roundId, BetType result, uint256 bitcoinPrice, uint256 digitSum);
    event RoundSettled(uint256 indexed roundId, uint256 poolTotal, uint256 platformFees);
    event RoundDurationUpdated(uint256 oldDuration, uint256 newDuration);
}
