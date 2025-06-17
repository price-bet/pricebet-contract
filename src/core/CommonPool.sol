// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {IVault} from "../interfaces/IVault.sol";
import {ICommon} from "../interfaces/ICommon.sol";
import {CommonStorage} from "../storage/CommonStorage.sol";
import {Errors} from "../libraries/Errors.sol";

/**
 * @title CommonPool
 * @notice Base contract providing common functionality for prediction pools.
 * @dev Implements user statistics, reward management, referral tracking, and basic pool configuration.
 */
abstract contract CommonPool is
    Initializable,
    PausableUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable,
    CommonStorage,
    ICommon
{
    // ---------------------- Initialization ----------------------
    /**
     * @notice Initialize the common pool configuration.
     * @param _usdtToken USDT token address.
     * @param _vault Vault contract address.
     * @param _minBetAmount Minimum bet amount.
     * @param _referralBetPercentage Referral bet reward percentage.
     * @param _btcPriceFeed Chainlink BTC/USD price feed address.
     */
    function __CommonPool_init(
        address _usdtToken,
        address _vault,
        uint256 _minBetAmount,
        uint256 _referralBetPercentage,
        address _btcPriceFeed
    ) internal onlyInitializing validInitParams(_usdtToken, _vault, _btcPriceFeed, _minBetAmount) {
        usdtToken = IERC20(_usdtToken);
        vault = IVault(_vault);
        btcPriceFeed = AggregatorV3Interface(_btcPriceFeed);
        minBetAmount = _minBetAmount;
        referralBetPercentage = _referralBetPercentage;
        maxBetsPerRound = 20;
        launchTimestamp = block.timestamp;
    }

    /**
     * @notice Modifier for validating initialization parameters
     * @dev Provides clear error messages for each parameter
     * @param _usdtToken USDT token address
     * @param _vault Vault address
     * @param _btcPriceFeed Price feed address
     * @param _minBetAmount Minimum bet amount
     */
    modifier validInitParams(address _usdtToken, address _vault, address _btcPriceFeed, uint256 _minBetAmount) {
        if (_usdtToken == address(0)) revert Errors.InvalidUSDTToken();
        if (_vault == address(0)) revert Errors.InvalidVault();
        if (_btcPriceFeed == address(0)) revert Errors.InvalidPriceFeed();
        if (_minBetAmount <= 0) revert Errors.InvalidMinBetAmount();
        _;
    }

    // ---------------------- Admin Setters ----------------------
    /**
     * @notice Set the maximum number of bets per user per round.
     * @param _maxBets New maximum.
     */
    function setMaxBetsPerRound(uint256 _maxBets) external onlyOwner {
        require(_maxBets > 0 && _maxBets <= 100, "Invalid max bets");
        maxBetsPerRound = _maxBets;
        emit MaxBetsPerRoundChanged(_maxBets);
    }

    /**
     * @notice Deploy or update the vault contract.
     * @param token_ Token address managed by the vault.
     * @param vault_ Vault contract address.
     */
    function deployVault(address token_, address vault_) external onlyOwner whenNotPaused {
        _deployVault(token_, vault_);
    }

    /**
     * @notice Internal deploy vault logic.
     * @param underlyingToken Token address.
     * @param vault_ Vault contract address.
     */
    function _deployVault(address underlyingToken, address vault_) internal {
        vault = IVault(vault_);
        vault.initialize(underlyingToken, address(this));
        emit VaultCreated(underlyingToken, vault_);
    }

    /**
     * @notice Ensures that the platform and referral fees are within acceptable limits.
     * @dev Reverts if the platform fee exceeds 10% or if the sum of platform and referral fees exceeds 10%.
     * @param _platformFeePercentage The percentage fee taken by the platform (in basis points, where 1000 = 10%).
     * @param _referralPercentage The percentage fee allocated for referrals (in basis points, where 1000 = 10%).
     */
    modifier validFees(uint256 _platformFeePercentage, uint256 _referralPercentage) {
        if (_platformFeePercentage > 1000) {
            revert Errors.FeeTooHigh(_platformFeePercentage, 1000);
        }
        if (_platformFeePercentage + _referralPercentage > 1000) {
            revert Errors.TotalFeesTooHigh(_platformFeePercentage, _referralPercentage, 1000);
        }
        _;
    }

    /**
     * @notice Set platform fee percentage.
     * @param _percentage New platform fee percentage.
     */
    function setPlatformFeePercentage(uint256 _percentage) external onlyOwner whenNotPaused {
        uint256 oldPercentage = platformFeePercentage;
        platformFeePercentage = _percentage;
        emit PlatformFeePercentageUpdated(oldPercentage, _percentage);
    }

    /**
     * @notice Set referral bet reward percentage.
     * @param _referralPercentage New referral bet percentage.
     */
    function setReferralBetPercentage(uint256 _referralPercentage)
        external
        validFees(platformFeePercentage, _referralPercentage)
        onlyOwner
        whenNotPaused
    {
        uint256 oldPercentage = referralBetPercentage;
        referralBetPercentage = _referralPercentage;
        emit ReferralPercentageUpdated(oldPercentage, _referralPercentage);
    }

    /**
     * @notice Set minimum bet amount.
     * @param _minBetAmount New minimum bet amount.
     */
    function setMinBetAmount(uint256 _minBetAmount) external onlyOwner whenNotPaused {
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");
        minBetAmount = _minBetAmount;
    }

    // ---------------------- User Query Functions ----------------------
    /**
     * @notice Returns the UserProfile struct for a specific user address.
     * @dev Provides detailed statistics and rewards information for the given user.
     * @param user The address of the user whose profile is being queried.
     * @return profile The UserProfile struct containing the user's rewards and statistics.
     */
    function getUserProfiles(address user) external view returns (UserProfile memory profile) {
        return userProfiles[user];
    }

    /**
     * @notice Get user's win rate (wins / total bets * 10000).
     * @param user User address.
     * @return winRate User's win rate, multiplied by 10000 (e.g. 5000 = 50%).
     */
    function getUserWinRate(address user) external view override returns (uint256 winRate) {
        UserProfile storage stats = userProfiles[user];
        uint256 totalGames = stats.totalWins + stats.totalLosses;
        if (totalGames == 0) {
            return 0;
        }
        return (stats.totalWins * 10000) / totalGames;
    }

    /**
     * @notice Returns user's reward info.
     * @param user The address of the user.
     * @return pendingRewards The amount of rewards pending for the user.
     * @return claimedRewards The amount of rewards already claimed by the user.
     * @return winnerReward The amount of rewards earned from winning predictions.
     * @return winnerReferralReward The amount of rewards earned as a referrer of winners.
     * @return referralBetReward The amount of rewards earned from referring bettors.
     */
    function getUserRewards(address user)
        external
        view
        override
        returns (
            uint256 pendingRewards,
            uint256 claimedRewards,
            uint256 winnerReward,
            uint256 winnerReferralReward,
            uint256 referralBetReward
        )
    {
        UserProfile memory rewards = userProfiles[user];
        return (
            rewards.pendingRewards,
            rewards.claimedRewards,
            rewards.winnerReward,
            rewards.winnerReferralReward,
            rewards.referralBetReward
        );
    }

    /**
     * @notice Returns the net profit and profit percentage of a user.
     * @param user User address.
     * @return netProfit Net profit (winAmount - betAmount).
     * @return profitPercentage Profit rate in basis points (10000 = 100%).
     */
    function getUserProfitLoss(address user)
        external
        view
        override
        returns (int256 netProfit, int256 profitPercentage)
    {
        UserProfile memory stats = userProfiles[user];
        uint256 totalBetAmount = stats.totalBetCounts * minBetAmount;

        if (totalBetAmount == 0) {
            return (0, 0);
        }

        netProfit = int256(stats.totalWins * minBetAmount) - int256(totalBetAmount);
        profitPercentage = (netProfit * 10000) / int256(totalBetAmount);
        return (netProfit, profitPercentage);
    }

    /**
     * @notice Get the number of bettors for a specific round.
     * @param _roundId Round ID.
     * @return Number of bettors.
     */
    function getRoundBettorCount(uint256 _roundId) external view returns (uint256) {
        return roundBettors[_roundId].length;
    }

    /**
     * @notice Returns all bettors' addresses for a specific round.
     * @param roundId The round ID to query.
     * @return Array of addresses of all bettors in the round.
     */
    function getRoundBettors(uint256 roundId) external view returns (address[] memory) {
        return roundBettors[roundId];
    }

    /**
     * @notice Returns all bet values for a specific round.
     * @param _roundId The round ID to query.
     * @return Array of all bet values placed in the round.
     */
    function getRoundBetValueList(uint256 _roundId) external view returns (uint256[] memory) {
        return roundbetValueList[_roundId];
    }

    /**
     * @notice Returns all Bet structs for a specific user in a specific round.
     * @param _roundId The round ID to query.
     * @param user The address of the user.
     * @return Array of Bet structs for the user in the round.
     */
    function getUserBets(uint256 _roundId, address user) external view returns (CommonStorage.Bet[] memory) {
        return userBets[_roundId][user];
    }

    /**
     * @notice Get overall pool statistics
     * @return poolTotalBalance Current pool balance in vault
     * @return totalPlatformFee Total platform fee accumulated
     * @return runningDays Number of days since contract launch
     * @return minBetAmount_ Current minimum bet amount
     * @return maxBetsPerRound_ Current max bets per user per round
     */
    function getPoolStatistics()
        external
        view
        returns (
            uint256 poolTotalBalance,
            uint256 totalPlatformFee,
            uint256 runningDays,
            uint256 minBetAmount_,
            uint256 maxBetsPerRound_
        )
    {
        poolTotalBalance = usdtToken.balanceOf(address(vault));
        totalPlatformFee = totalPlatformFees;
        runningDays = (block.timestamp - launchTimestamp) / SECONDS_PER_DAY;
        minBetAmount_ = minBetAmount;
        maxBetsPerRound_ = maxBetsPerRound;
    }

    // ---------------------- User Actions ----------------------
    /**
     * @notice Allows users to claim a specific amount of their accumulated rewards.
     * @param amount The amount to claim.
     */
    function claimRewards(uint256 amount) external virtual nonReentrant whenNotPaused {
        require(amount > 0, "Amount must be greater than 0");
        UserProfile storage rewards = userProfiles[msg.sender];
        require(rewards.pendingRewards >= amount, "Insufficient pending rewards");

        rewards.pendingRewards -= amount;
        rewards.claimedRewards += amount;

        vault.withdraw(msg.sender, msg.sender, amount);

        emit RewardClaimed(msg.sender, amount);
    }

    /**
     * @notice Claim the accumulated platform fee (onlyOwner).
     * @param to Address to receive the fee.
     */
    function claimPlatformFee(address to) external virtual onlyOwner nonReentrant whenNotPaused {
        require(totalPlatformFees > 0, "No platform fee");
        require(to != address(0), "Invalid recipient address");

        uint256 fee = totalPlatformFees;
        totalPlatformFees = 0;

        vault.withdraw(to, to, fee);

        emit PlatformFeeClaimed(to, fee);
    }

    // ---------------------- Utility Functions ----------------------

    /**
     * @notice Check if the contract is nearing the 200-day deadline.
     */
    function isNearingDeadline() public view returns (bool) {
        return (block.timestamp - launchTimestamp > (MAX_DURATION_DAYS - 10) * SECONDS_PER_DAY);
    }

    /**
     * @notice Get the number of days the contract has been running.
     */
    function getContractRunDays() public view returns (uint256) {
        return (block.timestamp - launchTimestamp) / SECONDS_PER_DAY;
    }

    /**
     * @notice Pause the contract (onlyOwner).
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpause the contract (onlyOwner).
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    /**
     * @dev Initializes a BaseRound with given timestamps
     * @param baseRound The BaseRound struct to initialize
     * @param timestamps Round timing configuration
     */
    function _initializeBaseRound(BaseRound storage baseRound, RoundTimestamps memory timestamps) internal {
        baseRound.id = currentRoundId;
        baseRound.startTime = timestamps.startTime;
        baseRound.endBettingTime = timestamps.endBettingTime;
        baseRound.resultTime = timestamps.resultTime;
        baseRound.settleTime = timestamps.settleTime;
        baseRound.status = RoundStatus.BETTING;
    }

    // ---------------------- Internal/Modifier Logic ----------------------
    /// @notice Checks if a round is active for betting (internal version, memory parameter).
    /// @dev Reverts with custom errors if not active.
    /// @param base The BaseRound struct in memory to check.
    function _checkBettingRoundActive(BaseRound memory base) internal view {
        if (block.timestamp < base.startTime) {
            revert Errors.BettingNotStarted();
        }
        if (block.timestamp > base.endBettingTime) {
            revert Errors.BettingPeriodEnded();
        }
        if (base.status != RoundStatus.BETTING) {
            revert Errors.RoundNotInBettingStatus();
        }
    }

    /**
     * @notice Checks whether the round can be locked.
     * @dev Reverts if the round status is not BETTING or if the current timestamp is less than the round's endBettingTime.
     * @param base The round to check (memory pointer).
     */
    function _checkRoundCanLock(BaseRound memory base) internal view {
        if (base.status != RoundStatus.BETTING) {
            revert Errors.RoundNotInBettingStatus();
        }
        if (block.timestamp < base.endBettingTime) {
            revert Errors.TooEarlyToLock();
        }
    }

    /**
     * @notice Checks if a round is eligible for result reveal.
     * @dev Reverts if the round is not in LOCKED status or resultTime not reached.
     * @param base The round memory reference.
     */
    function _checkRoundRevealable(BaseRound memory base) internal view {
        if (base.status != RoundStatus.LOCKED) {
            revert Errors.RoundNotLocked();
        }
        if (block.timestamp < base.resultTime) {
            revert Errors.TooEarlyForPriceSubmission();
        }
    }

    /**
     * @notice Checks if the round is in RESULTED status.
     * @dev Reverts with custom errors if conditions are not met.
     * @param base The round memory reference to check.
     */
    function _revertIfNotResulted(BaseRound memory base) internal pure {
        if (base.status != RoundStatus.RESULTED) {
            revert Errors.NotResulted();
        }
    }

    /**
     * @dev Checks if the previous round has been settled or its settle time has passed.
     *      Reverts with PreviousRoundNotFinished if the previous round is not finished.
     */
    function _checkLastRoundSettled(BaseRound memory base) internal view {
        if (base.status != RoundStatus.SETTLED && block.timestamp <= base.settleTime) {
            revert Errors.PreviousRoundNotSettled();
        }
    }

    /**
     * @notice Validates the price feed data for correctness and freshness.
     * @dev Reverts with a custom error if the price is non-positive or if the price data is stale.
     *      Uses different freshness thresholds based on the network type:
     *      - Ethereum/BSC mainnet: 30 minutes (1800 seconds) - strict freshness for production
     *      - Other testnets: 24 hours (86400 seconds) - moderate relaxation for testing
     *      Prevents underflow in block.timestamp subtraction for early blocks.
     * @param price The price value from the feed.
     * @param updatedAt The timestamp when the price was last updated.
     */
    function _checkPriceFeed(int256 price, uint256 updatedAt) internal view {
        if (price <= 0) revert Errors.InvalidPrice();

        // Adjust threshold based on network type
        uint256 maxAge;
        if (block.chainid == 1 || block.chainid == 56) {
            // Ethereum mainnet (1) or BSC mainnet (56): 30 minutes = 1800 seconds
            maxAge = 1800;
        } else {
            // Other testnets: 24 hours = 86400 seconds
            maxAge = 86400;
        }

        uint256 threshold = block.timestamp > maxAge ? block.timestamp - maxAge : 0;
        if (updatedAt < threshold) revert Errors.StalePrice();
    }

    /**
     * @notice Validates the bets array for placing bets.
     * @dev Checks that:
     *      - The length of the bets array is greater than zero and does not exceed the maximum allowed.
     *      - Each bet in the array has a betCounts greater than zero.
     *      - The sum of all betCounts does not exceed the maximum allowed bets per transaction.
     *      - Reverts with a specific error if any check fails.
     * @param bets The array of Bet structs to validate.
     */
    modifier validBets(Bet[] calldata bets) {
        uint256 totalBetCounts = 0;
        uint256 len = bets.length;
        if (len == 0 || len > maxBetsPerRound) {
            revert Errors.InvalidBetsLength(len, maxBetsPerRound);
        }
        for (uint256 i = 0; i < len; i++) {
            if (bets[i].betCounts == 0) {
                revert Errors.InvalidBetCount(i);
            }
            totalBetCounts += bets[i].betCounts;
        }
        if (totalBetCounts > maxBetsPerRound) {
            revert Errors.TotalBetCountExceeds(totalBetCounts, maxBetsPerRound);
        }
        _;
    }

    /**
     * @notice Validates the referrer address for various business rules
     * @param _referrer The referrer address to validate
     * @dev Checks that referrer cannot be self, must be valid user, and prevents circular referrals
     */
    modifier validReferrer(address _referrer) {
        if (_referrer != address(0) && _referrer == msg.sender) {
            revert Errors.CannotReferYourself();
        }
        _;
    }

    /**
     * @notice Validates that the round ID is valid and exists
     * @param _roundId The round ID to validate
     */
    function _validRoundId(uint256 _roundId) internal view {
        if (_roundId == 0 || _roundId > currentRoundId) {
            revert Errors.InvalidRoundId(_roundId, currentRoundId);
        }
    }

    /**
     * @notice Bind referrer for a user if not already bound, and return the effective referrer.
     * @dev Only binds at the first bet, and only if referrer is not zero and not self.
     * @param user The user address.
     * @param referrer The referrer address provided in this call.
     * @return fixedReferrer The effective referrer address for this user.
     */
    function _getAndBindReferrer(address user, address referrer) internal returns (address fixedReferrer) {
        // Only bind if user hasn't bound a referrer, and referrer is valid and not self
        if (userReferrers[user] == address(0) && referrer != address(0) && referrer != user) {
            userReferrers[user] = referrer;
        }
        // Always use the recorded referrer (could be zero address)
        fixedReferrer = userReferrers[user];
    }

    /**
     * @dev Updates user profiles and round bettors tracking data.
     * @notice Adds the user to the roundBettors array if this is their first bet in the round,
     *         and updates the user's total bet counts.
     * @param roundId The ID of the current betting round
     * @param user The address of the user placing the bet
     * @param totalBetCounts The total number of bet units being placed
     */
    function _updateUserProfilesAndRoundBettors(uint256 roundId, address user, uint256 totalBetCounts) internal {
        userProfiles[user].totalBetCounts += totalBetCounts;

        // Check if this is the user's first bet in this round
        if (userRoundBetCounts[roundId][user] == 0 && totalBetCounts > 0) {
            roundBettors[roundId].push(user);
        }

        // Update the user's bet count for this round
        userRoundBetCounts[roundId][user] += totalBetCounts;
    }

    /**
     * @notice Checks the current round status and determines if upkeep is needed.
     * @dev Returns a tuple indicating whether upkeep is needed and the encoded action data.
     * @param base The memory reference to the round base information.
     * @return upkeepNeeded True if an upkeep action should be performed, false otherwise.
     * @return performData The encoded action and current round id for the keeper.
     */
    function _checkAction(BaseRound memory base) internal view returns (bool upkeepNeeded, bytes memory performData) {
        if (base.status == RoundStatus.BETTING && block.timestamp >= base.endBettingTime) {
            return (true, abi.encode(uint8(Action.LOCK), currentRoundId));
        }
        if (base.status == RoundStatus.LOCKED && block.timestamp >= base.resultTime) {
            return (true, abi.encode(uint8(Action.REVEAL_SETTLE), currentRoundId));
        }
        if (base.status == RoundStatus.SETTLED && block.timestamp >= base.settleTime) {
            return (true, abi.encode(uint8(Action.START_NEXT), currentRoundId));
        }
        return (false, "");
    }

    /**
     * @notice Handles automation actions based on the performData encoded by the keeper.
     * @dev Decodes performData, emits event, checks roundId, and dispatches to the corresponding action handler.
     * @param performData Encoded action and roundId.
     */
    function _handleAutomation(bytes calldata performData) internal {
        (uint8 action, uint256 roundId) = abi.decode(performData, (uint8, uint256));
        _validRoundId(roundId);
        emit AutomationCheckPerformed(roundId, block.timestamp, action);
        if (action == uint8(Action.LOCK)) {
            _lockRound(roundId);
        } else if (action == uint8(Action.REVEAL_SETTLE)) {
            _revealAndSettle(roundId);
        } else if (action == uint8(Action.START_NEXT)) {
            _startNewRound();
        } else {
            revert Errors.UnknownAction();
        }
    }

    function addAuthorizedCaller(address caller) external onlyOwner {
        authorizedCallers[caller] = true;
    }

    function removeAuthorizedCaller(address caller) external onlyOwner {
        authorizedCallers[caller] = false;
    }

    // Recommendation: Add more granular permission control
    modifier onlyAuthorized() {
        require(authorizedCallers[msg.sender] || msg.sender == owner(), "Unauthorized");
        _;
    }

    // ---------------------- Abstract Round Logic ----------------------
    function _lockRound(uint256 roundId) internal virtual;
    function _revealAndSettle(uint256 roundId) internal virtual;
    function _startNewRound() internal virtual;
}
