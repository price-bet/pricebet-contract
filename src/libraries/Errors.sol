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
    /// @notice Error for invalid round status
    error RoundNotLocked();
    /// @notice Error for submitting result too early
    error TooEarlyForPriceSubmission();
    /// @notice Error for invalid price feed value
    error InvalidPrice();
    /// @notice Error for stale price feed data
    /// @notice Error for invalid round status
    error NotResulted();
    /// @notice Error for no bets to settle
    error InvalidRoundId(uint256 input, uint256 current);
    error NoBets();
    error PreviousRoundNotSettled();
    error StalePrice();
    error InvalidPriceFeed();
    error PriceUpdateTooFrequent();
    error InvalidTimeSettings();
    error InvalidRoundStatus();
    error RoundNotActive();
    error NotAuthorized();
    error InvalidAmount();
    error TransferFailed();
    error UnknownAction();
    error TooEarlyToLock();
    // Custom errors for gas efficiency
    error BettingNotStarted();
    error BettingPeriodEnded();
    error RoundNotInBettingStatus();
    error InvalidBetsLength(uint256 betsLength, uint256 maxBetsPerRound);
    error CannotReferYourself();
    error InvalidBetCount(uint256 index);
    error TotalBetCountExceeds(uint256 total, uint256 max);

    error FeeTooHigh(uint256 platformFee, uint256 max);
    error TotalFeesTooHigh(uint256 platformFee, uint256 referral, uint256 maxTotal);

    error InvalidUSDTToken();
    error InvalidVault();
    error InvalidMinBetAmount();
    error InvalidAutomationRegistry();
}
