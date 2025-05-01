// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {CommonStorage} from "./CommonStorage.sol";
import {IVault} from "../interfaces/IVault.sol";
/**
 * @title BitcoinOddEvenBettingPoolStorage
 * @dev Contains enums, structs, storage variables, and events for BitcoinOddEvenBettingPool.
 */

abstract contract BitcoinOddEvenBettingPoolStorage is CommonStorage {
    // Enum for bet type: ODD or EVEN
    enum BetType {
        ODD,
        EVEN
    }

    /**
     * @dev Struct for individual bet information.
     */
    struct Bet {
        address user; // Address of bettor
        BetType betType; // ODD or EVEN
        uint256 amount; // Amount bet
        bool claimed; // Whether reward has been claimed
        address referrer; // Referrer address, if any
    }

    /**
     * @dev Struct for round information.
     */
    struct Round {
        uint256 id; // Round ID
        uint256 startTime; // Start timestamp
        uint256 lockTime; // Betting lock timestamp
        uint256 resultTime; // Result announcement timestamp
        uint256 settleTime; // Settlement time
        RoundStatus state; // Current round state
        uint256 oddTotal; // Total ODD bets in  pool
        uint256 evenTotal; // Total EVEN bets in pool
        BetType result; // Actual result: ODD or EVEN
        uint256 bitcoinPrice; // Bitcoin price at result time
        uint256 digitSum; // Sum of all digits in the Bitcoin price
        uint256 winnerTotal; // Total winning bet amount in SMALL pool
        bool isSettled; // Whether the round is settled
    }

    /// @notice Vault contract for all user funds and reward management.
    IVault public oddEvenVault;

    // Pool threshold: 100 USDT (6 decimals for USDT)
    uint256 public constant POOL_THRESHOLD = 100 * 10 ** 6;

    // Round duration (default 30 minutes)
    uint256 public roundDuration;

    // Mapping of round information
    mapping(uint256 => Round) public rounds;

    // Mapping of user bets: roundId => user => bets[]
    mapping(uint256 => mapping(address => Bet[])) public userBets;

    // Mapping of round users: roundId => users[]
    mapping(uint256 => address[]) public roundUsers;

    // Mapping of admin addresses
    mapping(address => bool) public admins;

    // ----------- Events -----------

    event RoundCreated(uint256 indexed roundId, uint256 startTime, uint256 lockTime, uint256 resultTime);
    event BetPlaced(uint256 indexed roundId, address indexed user, BetType betType, uint256 amount, address referrer);
    event RoundLocked(uint256 indexed roundId, uint256 lockTime);
    event ResultSubmitted(uint256 indexed roundId, BetType result, uint256 bitcoinPrice, uint256 digitSum);
    event RoundSettled(uint256 indexed roundId, uint256 poolTotal, uint256 platformFees);
    event RoundDurationUpdated(uint256 oldDuration, uint256 newDuration);
    event AdminAdded(address indexed admin);
    event AdminRemoved(address indexed admin);
}
