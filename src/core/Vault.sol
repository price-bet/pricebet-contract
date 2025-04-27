// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {IVault} from "../interfaces/IVault.sol";
import {VaultStorage} from "../storage/VaultStorage.sol";
import {Errors} from "../libraries/Errors.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title Vault
/// @author price-bet
/// @notice Implementation of IVault, used to store user bet tokens. Each Vault is unique to an
/// underlying token and is controlled by a PoolManager.
contract Vault is Initializable, VaultStorage, IVault {
    using SafeERC20 for IERC20;

    /// @dev Address of the PoolManager contract that controls this vault.
    address public poolManager;

    /// @dev Restricts access to only the PoolManager contract.
    modifier onlyPoolManager() {
        if (msg.sender != poolManager) {
            revert Errors.VaultCallerIsNotPoolManager();
        }
        _;
    }

    /// @dev Disables initializers to ensure the contract can only be initialized once (proxy pattern).
    constructor() {
        _disableInitializers();
    }

    /// @notice Initializes the Vault contract.
    /// @param underlyingToken_ The address of the bet token.
    /// @param tvlLimit_ The TVL limit for the vault.
    /// @param poolManager_ The address of the PoolManager contract.
    /// @dev Only standard ERC20 tokens are supported. Not suitable for rebasing or fee-on-transfer tokens.
    function initialize(address underlyingToken_, uint256 tvlLimit_, address poolManager_) external initializer {
        if (underlyingToken_ == address(0) || poolManager_ == address(0)) {
            revert Errors.ZeroAddress();
        }

        underlyingToken = IERC20(underlyingToken_);
        tvlLimit = tvlLimit_;
        poolManager = poolManager_;
        consumedTvl = 0;
    }

    /// @inheritdoc IVault
    function getUnderlyingToken() public view returns (address) {
        return address(underlyingToken);
    }

    /// @notice Returns the withdrawable bet balance for a user.
    /// @param withdrawer Address of the user.
    function getWithdrawableBalance(address withdrawer) external view returns (uint256 balance) {
        return withdrawableBetBalances[withdrawer];
    }

    /// @inheritdoc IVault
    function withdraw(address withdrawer, address recipient, uint256 amount) external onlyPoolManager {
        if (amount > withdrawableBetBalances[withdrawer]) {
            revert Errors.VaultWithdrawalAmountExceeds();
        }
        if (amount > consumedTvl) {
            revert Errors.VaultTvlLimitExceeded();
        }

        withdrawableBetBalances[withdrawer] -= amount;
        consumedTvl -= amount;
        underlyingToken.safeTransfer(recipient, amount);

        emit ConsumedTvlChanged(consumedTvl);
        emit BetWithdrawn(withdrawer, recipient, amount);
    }

    /// @inheritdoc IVault
    /// @dev Only the PoolManager can call this function. Deposits bet tokens into the vault.
    function deposit(address depositor, uint256 amount) external onlyPoolManager {
        underlyingToken.safeTransferFrom(depositor, address(this), amount);
        totalDepositedBetAmount[depositor] += amount;
        consumedTvl += amount;
        if (consumedTvl > tvlLimit) {
            revert Errors.VaultTvlLimitExceeded();
        }
        emit ConsumedTvlChanged(consumedTvl);
        emit BetDeposited(depositor, amount);
    }

    /// @inheritdoc IVault
    /// @notice Unlocks a user's bet amount, making it withdrawable.
    /// @param user The address of the user.
    /// @param amount The amount to unlock.
    function unlockBet(address user, uint256 amount) external onlyPoolManager {
        uint256 totalDeposited = totalDepositedBetAmount[user];
        if (amount > totalDeposited) {
            revert Errors.VaultBetExceedsTotalDeposit();
        }

        totalUnlockedBetAmount[user] += amount;
        if (totalUnlockedBetAmount[user] > totalDeposited) {
            revert Errors.VaultTotalUnlockBetExceedsDeposit();
        }

        withdrawableBetBalances[user] = withdrawableBetBalances[user] + amount;

        emit BetUnlocked(user, amount);
    }

    /// @inheritdoc IVault
    function getTvlLimit() external view returns (uint256) {
        return tvlLimit;
    }

    /// @inheritdoc IVault
    function getConsumedTvl() external view returns (uint256) {
        return consumedTvl;
    }

    /**
     * @notice Returns the balance of a specific ERC20 token held by this Vault.
     * @param token The address of the ERC20 token.
     * @return The token balance held by the Vault.
     */
    function getBalance(address token) external view override returns (uint256) {
        return IERC20(token).balanceOf(address(this));
    }
}
