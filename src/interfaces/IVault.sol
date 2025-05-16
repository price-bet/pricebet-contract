// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title IVault
/// @notice Interface for a Vault contract handling user bet deposits, withdrawals, and balance management.
/// @dev This interface specifies the required functions for interacting with a bet vault, where each vault manages a specific ERC20 token.
interface IVault {
    function initialize(address underlyingToken, address poolManager) external;
    /// @notice Withdraws a specified amount of bet tokens from the vault for a user.
    /// @param withdrawer The address of the user whose bet balance will be reduced.
    /// @param recipient The address that will receive the withdrawn bet tokens.
    /// @param amount The amount of bet tokens to withdraw.
    function withdraw(address withdrawer, address recipient, uint256 amount) external;

    /// @notice Deposits a specified amount of bet tokens into the vault for a user.
    /// @param depositor The address of the user depositing bet tokens.
    /// @param amount The amount of bet tokens to deposit.
    function deposit(address depositor, uint256 amount) external;

    /// @notice Unlocks and increases the withdrawable bet balance for a user, allowing future withdrawal.
    /// @param bettor The address of the user whose bet balance is being unlocked.
    /// @param amount The amount of bet tokens to unlock.
    function unlockBet(address bettor, uint256 amount) external;

    /// @notice Consume a user's bet amount, making it remove and not able to withdraw.
    /// @param user The address of the user.
    /// @param amount The amount to consume.
    function consumeBet(address user, uint256 amount) external;

    /// @notice Returns the address of the underlying bet token managed by this vault.
    /// @return The address of the bet token (ERC20).
    function getUnderlyingToken() external returns (address);

    /// @notice Gets the current total value locked (consumed TVL) in the vault.
    /// @return The amount of tokens currently held in the vault.
    function getConsumedTvl() external returns (uint256);

    /**
     * @dev Get vault's token balance.
     * @param token Address of the ERC20 token.
     * @return Token balance.
     */
    function getBalance(address token) external view returns (uint256);

    function getWithdrawableBalance(address user) external view returns (uint256);
}
