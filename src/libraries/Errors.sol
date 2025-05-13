// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

library Errors {
    /// @dev Thrown when the passed-in address is the zero address, i.e. address(0)
    error ZeroAddress();

    /// @dev Thrown when passed-in amount is zero
    error ZeroAmount();

    /// @dev Thrown when the passed-in msg.value is not zero but should be
    error NonZeroValue();

    /// @dev insufficient balance
    error InsufficientBalance();

    /// @dev Vault: caller is not the gateway
    error VaultCallerIsNotPoolManager();

    /// @dev Vault: withdrawal amount is larger than user's withdrawable balance
    error VaultUserWithdrawalAmountExceeds();

    /// @dev Vault: total bet unlock amount is larger than the total bet amount
    error VaultTotalUnlockBetExceedsDeposit();

    /// @dev Vault: user total bet unlock amount is larger than the total amount
    error VaultBetExceedsTotalDeposit();

    /// @dev Vault: withdrawal amount is larger than the total amount
    error VaultTvlLimitExceeded();

    error InvalidPriceFeed();
    error PriceUpdateTooFrequent();
    error StalePrice();
    error InvalidTimeSettings();
    error InvalidRoundStatus();
    error RoundNotActive();
    error NotAuthorized();
    error InvalidAmount();
    error TransferFailed();
    error UnknownAction();
}
