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
        CommonStorage.BaseRound base;
        uint256 oddTotalCounts;
        uint256 evenTotalCounts;
        BetType result;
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
