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
        bool isLastRound;
        bool isClosestMode;
    }

    /// @notice Current pool amount (rollover pool for the next round)
    uint256 public currentInitialPoolAmount;

    /// @notice Mapping from round ID to round information.
    mapping(uint256 => Round) public rounds;

    /// @notice Mapping from round ID to closest price difference (for closest mode).
    mapping(uint256 => uint256) public closestPriceDiff;

    /// @notice Mapping from round ID to closest predicted price (for closest mode).
    mapping(uint256 => uint256) public closestPrice;

    // ---------------- Events ----------------

    /// @notice Emitted when the pool is initialized.
    event PoolInitialized(uint256 timestamp);

    /// @notice Emitted when a user places a bet.
    event BetPlaced(
        uint256 indexed roundId,
        address indexed user,
        uint256 betCounts,
        uint256 betValue,
        address referrer,
        uint256 betTime
    );

    /// @notice Emitted when the pool is replenished by the owner.
    event PoolReplenished(uint256 amount, uint256 newBalance);

    /// @notice Emitted when the final round is activated.
    event FinalRoundActivated(uint256 indexed roundId, uint256 activationTime);

    /// @notice Emitted when the platform fee is collected for a specific round.
    event PlatformFeeCollected(uint256 indexed roundId, uint256 amount);

    /// @notice Emitted when the pool rolls over from one round to another.
    event PoolRollover(uint256 fromRoundId, uint256 toRoundId, uint256 amount);
}
