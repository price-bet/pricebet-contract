// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title VaultStorage
/// @author price-bet
/// @notice Storage contract for the Vault contract, tracking user betting balances.
contract VaultStorage {
    /// @notice Mapping to record withdrawable bet balances for each user.
    mapping(address => uint256) public withdrawableBetBalances;

    /// @notice Mapping to record total bet amounts deposited by each user.
    mapping(address => uint256) public totalDepositedBetAmount;

    /// @notice Mapping to record total unlocked bet amounts for each user.
    mapping(address => uint256) public totalUnlockedBetAmount;

    /// @notice Address of the underlying token (e.g., USDT).
    IERC20 public underlyingToken;

    /// @notice Consumed TVL, representing the current vault usage.
    uint256 public consumedTvl;

    /// @dev Address of the PoolManager contract that controls this vault.
    address public poolManager;

    /// @notice Emitted when a user's bet amount is deposited.
    /// @param bettor The address of the user depositing.
    /// @param amount The amount deposited.
    event BetDeposited(address indexed bettor, uint256 amount);

    /// @notice Emitted when a user's bet amount is unlocked for withdrawal.
    /// @param bettor The address of the user unlocking funds.
    /// @param amount The amount unlocked.
    event BetUnlocked(address indexed bettor, uint256 amount);

    /// @notice Emitted when a user's bet amount is consumed while settle.
    /// @param bettor The address of the user consuming funds.
    /// @param amount The amount consumed.
    event BetConsumed(address indexed bettor, uint256 amount);

    /// @notice Emitted when a user's bet amount is withdrawn.
    /// @param src The address of the withdrawing user.
    /// @param dst The address receiving the withdrawn funds.
    /// @param amount The amount withdrawn.
    event BetWithdrawn(address indexed src, address indexed dst, uint256 amount);

    /// @notice Emitted when the TVL limit consumed so far changes.
    /// @param consumed The total amount consumed, including the current transaction.
    event ConsumedTvlChanged(uint256 consumed);

    event VaultCreated(address underlyingToken, address vault);

    /// @dev Storage gap for future upgrade compatibility.
    uint256[40] private __gap;
}
