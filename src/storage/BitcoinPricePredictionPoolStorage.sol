// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {CommonStorage} from "./CommonStorage.sol";
import {IVault} from "../interfaces/IVault.sol";
/// @title Storage for Bitcoin Price Prediction Pool
/// @notice Defines all state variables, types, and events used in the logic contract.

abstract contract BitcoinPricePredictionPoolStorage is CommonStorage {
    /// @notice Information about each prediction round.
    struct Round {
        BaseRound base;
        bool hasWinner;
        bool isLastRound;
        bool isClosestMode;
    }

    /// @notice Current pool amount (rollover pool for the next round)
    uint256 public currentInitialPoolAmount;

    /// @notice Mapping from round ID to round information.
    mapping(uint256 => Round) public rounds;

    /// @notice Mapping from round ID and predicted price to user addresses.
    mapping(uint256 => mapping(uint256 => address[])) public priceToUsers;

    /// @notice Mapping from round ID to closest price difference (for closest mode).
    mapping(uint256 => uint256) public closestPriceDiff;

    /// @notice Mapping from round ID to closest predicted price (for closest mode).
    mapping(uint256 => uint256) public closestPrice;

    // ---------------- Events ----------------

    /// @notice Emitted when the pool is initialized.
    event PoolInitialized(uint256 timestamp);

    /// @notice Emitted when a new round starts.
    event RoundStarted(uint256 indexed roundId, uint256 startTime, uint256 endBettingTime, uint256 resultTime);

    /// @notice Emitted when a user places a bet.
    event BetPlaced(uint256 indexed roundId, address indexed user, uint256 amount, uint256 betValue, address referrer);

    /// @notice Emitted when a reward is booked for a user.
    event RewardBooked(uint256 indexed roundId, address indexed user, uint256 amount, string rewardType);

    /// @notice Emitted when the pool is replenished by the owner.
    event PoolReplenished(uint256 amount, uint256 newBalance);

    /// @notice Emitted when the final round is activated.
    event FinalRoundActivated(uint256 indexed roundId, uint256 activationTime);
}
