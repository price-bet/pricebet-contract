// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BitcoinOddEvenBettingPoolStorage} from "../storage/BitcoinOddEvenBettingPoolStorage.sol";
import {IBitcoinOddEvenBettingPool} from "../interfaces/IBitcoinOddEvenBettingPool.sol";
import {CommonPool} from "./CommonPool.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {AutomationCompatibleInterface} from "@chainlink/contracts/src/v0.8/automation/AutomationCompatible.sol";

/**
 * @title BitcoinOddEvenBettingPool
 * @notice Implements the logic for betting on the odd/even outcome of Bitcoin price digits sum
 * @dev Funds are managed via an external Vault contract. Each bet must be a multiple of the minimum bet amount
 */
contract BitcoinOddEvenBettingPool is
    Initializable,
    PausableUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable,
    BitcoinOddEvenBettingPoolStorage,
    IBitcoinOddEvenBettingPool,
    CommonPool,
    AutomationCompatibleInterface
{
    /// @notice Default round duration in seconds (30 minutes)
    uint256 private constant DEFAULT_ROUND_DURATION = 30 minutes;

    /// @notice Default winner percentage (90% of pool goes to winners)
    uint256 private constant DEFAULT_WINNER_PERCENTAGE = 9000;

    /// @notice Betting phase duration (5 minutes)
    uint256 private constant BETTING_PHASE_DURATION = 5 minutes;

    /// @notice Waiting phase duration (20 minutes)
    uint256 private constant WAITING_PHASE_DURATION = 20 minutes;

    /// @notice Settlement phase duration (5 minutes)
    uint256 private constant SETTLEMENT_PHASE_DURATION = 5 minutes;

    /// @notice Struct to hold bet processing data to reduce stack depth
    struct BetProcessingData {
        uint256 oddTotalCounts;
        uint256 evenTotalCounts;
        uint256 totalBetCounts;
    }
    /// @custom:oz-upgrades-unsafe-allow constructor

    constructor() {}

    /**
     * @notice Initializes the contract and sets up the first betting round
     * @param _owner Address that will be set as the contract owner
     * @param _usdtToken Address of the USDT token contract
     * @param _vault Address of the Vault contract for fund custody
     * @param _platformFeePercentage Platform fee percentage (basis points, 10000 = 100%)
     * @param _referralPercentage Referral reward percentage (basis points, 10000 = 100%)
     * @param _minBetAmount Minimum bet amount per unit
     * @param _btcPriceFeed Chainlink BTC/USD price feed address
     */
    function initialize(
        address _owner,
        address _usdtToken,
        address _vault,
        uint256 _platformFeePercentage,
        uint256 _referralPercentage,
        uint256 _minBetAmount,
        address _btcPriceFeed
    ) external initializer validFees(_platformFeePercentage, _referralPercentage) {
        __CommonPool_init(_usdtToken, _vault, _minBetAmount, _referralPercentage, _btcPriceFeed);
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        platformFeePercentage = _platformFeePercentage;
        roundDuration = DEFAULT_ROUND_DURATION; // Default round duration
        WINNER_PERCENTAGE = DEFAULT_WINNER_PERCENTAGE; // 90% of the pool for winners
        // Start the first round
        _startNewRound();
    }

    // ---------------------- Round Lifecycle ----------------------
    /**
     * @notice Internal function to create a new betting round
     */
    function _startNewRound() internal override {
        // If not the first round, ensure the previous round has ended
        if (currentRoundId > 0) {
            Round storage lastRound = rounds[currentRoundId];
            _checkLastRoundSettled(lastRound.base);
        }

        currentRoundId++;

        // Calculate round timestamps and initialize new round
        RoundTimestamps memory timestamps = _calculateRoundTimestamps();
        Round storage round = rounds[currentRoundId];
        _initializeBaseRound(round.base, timestamps);

        emit RoundCreated(
            currentRoundId,
            timestamps.startTime,
            timestamps.endBettingTime,
            timestamps.resultTime,
            timestamps.settleTime
        );
    }

    /**
     * @notice Start a new prediction round, only owner can start
     */
    function startNewRound() external onlyOwner {
        _startNewRound();
    }

    /**
     * @notice Internal function to lock a round
     * @dev Can only be called ONCE per round, and only if status is BETTING and time threshold is met.
     * @param _roundId The round to lock
     */
    function _lockRound(uint256 _roundId) internal override {
        BaseRound storage baseRound = rounds[_roundId].base;
        _checkRoundCanLock(baseRound);
        baseRound.status = RoundStatus.LOCKED;
        emit RoundLocked(currentRoundId, block.timestamp);
    }

    /**
     * @notice Lock the current round, preventing further bets
     * @dev Can be called by admin or automatically when endBettingTime is reached
     */
    function lockRound() external onlyOwner {
        _lockRound(currentRoundId);
    }

    // ---------------------- Betting Functions ----------------------
    /**
     * @notice Place multiple bets on the odd/even outcome of Bitcoin price digits sum
     * @dev Referrer is only recorded on the user's first bet, and must not be self
     * @param _bets Array of Bet structures: betCounts and betValue (0=EVEN, 1=ODD)
     * @param _referrer Referrer address (zero address if no referrer)
     */
    function placeBets(Bet[] calldata _bets, address _referrer)
        external
        override
        nonReentrant
        whenNotPaused
        validReferrer(_referrer)
        validBets(_bets)
    {
        // Get the current round and validate betting conditions
        Round storage round = rounds[currentRoundId];
        _checkBettingRoundActive(round.base);

        // Handle referrer logic
        address fixedReferrer = _getAndBindReferrer(msg.sender, _referrer);
        // Process bets with optimized structure
        BetProcessingData memory data = _processBetsInternal(_bets);
        // Update round and user statistics
        round.oddTotalCounts += data.oddTotalCounts;
        round.base.totalBetCounts += data.totalBetCounts;
        _updateUserProfilesAndRoundBettors(currentRoundId, msg.sender, data.totalBetCounts);
        emit BetPlaced(currentRoundId, msg.sender, data.evenTotalCounts, data.oddTotalCounts, fixedReferrer);
        // Handle vault deposit
        vault.deposit(msg.sender, data.totalBetCounts * minBetAmount);
    }
    /**
     * @notice Internal function to process bets and reduce stack depth
     * @param _bets Array of bets to process
     * @return data Processed bet data
     */

    function _processBetsInternal(Bet[] calldata _bets) private returns (BetProcessingData memory data) {
        // Get storage references once to save gas
        mapping(uint256 => uint256) storage userBetCountsMap = userBetCounts[currentRoundId][msg.sender];
        Bet[] storage userBetList = userBets[currentRoundId][msg.sender];

        // Process each bet with minimal local variables
        unchecked {
            for (uint256 i = 0; i < _bets.length; ++i) {
                // Access bet data directly to avoid local variable creation
                if (_bets[i].betValue == 0) {
                    data.evenTotalCounts += _bets[i].betCounts;
                    userBetCountsMap[0] += _bets[i].betCounts;
                } else {
                    data.oddTotalCounts += _bets[i].betCounts;
                    userBetCountsMap[1] += _bets[i].betCounts;
                }

                // Store bet in user's bet list
                userBetList.push(Bet({betCounts: _bets[i].betCounts, betValue: _bets[i].betValue}));
                data.totalBetCounts += _bets[i].betCounts;
            }
        }

        return data;
    }

    // ---------------------- Result Submission & Settlement ----------------------
    /**
     * @notice Submit the result for a round based on Bitcoin price
     * @dev Can only be done after the round is locked and result time is reached
     * @param _roundId Round ID
     * @param _bitcoinPrice Bitcoin price at result time
     */
    function submitRoundResult(uint256 _roundId, uint256 _bitcoinPrice) external onlyOwner {
        _processRoundResult(_roundId, _bitcoinPrice);
    }

    /**
     * @notice Internal function to fetch price from Chainlink and settle the round
     * @dev Only callable after round is locked and result time is reached
     * @param _roundId Round ID
     */
    function _revealAndSettle(uint256 _roundId) internal override {
        (, int256 price,, uint256 updatedAt,) = btcPriceFeed.latestRoundData();
        _checkPriceFeed(price, updatedAt);

        _processRoundResult(_roundId, uint256(price));
    }

    /**
     * @notice Processes the round result and triggers settlement
     * @dev Calculates the result based on the digit sum parity of the provided BTC price
     * @param _roundId The unique identifier for the round
     * @param btcPrice The Bitcoin price used for result calculation
     */
    function _processRoundResult(uint256 _roundId, uint256 btcPrice) internal {
        _validRoundId(_roundId);
        Round storage round = rounds[_roundId];
        _checkRoundRevealable(round.base);

        // Calculate result and winner counts
        BetType result = _calculateDigitSumResult(btcPrice);
        uint256 winnerCounts = _calculateWinnerCounts(round, result);

        // Update round with results
        _finalizeRoundResult(round, result, btcPrice, winnerCounts);

        emit RoundResulted(_roundId, btcPrice, uint256(result), winnerCounts);

        // Initiate settlement
        _settleRound(_roundId);
    }

    /**
     * @notice Calculates bet result based on digit sum parity
     * @dev Optimized algorithm for digit sum calculation
     * @param number Input number (Bitcoin price)
     * @return result EVEN if digit sum is even, ODD otherwise
     */
    function _calculateDigitSumResult(uint256 number) internal pure returns (BetType result) {
        uint256 sum = 0;
        // Optimized digit sum calculation
        while (number > 0) {
            unchecked {
                sum += number % 10;
                number /= 10;
            }
        }
        return (sum & 1 == 0) ? BetType.EVEN : BetType.ODD;
    }

    /**
     * @notice Internal function to settle a round and distribute rewards
     * @param _roundId The round to settle
     */
    function _settleRound(uint256 _roundId) internal {
        BaseRound storage baseRound = rounds[_roundId].base;
        _revertIfNotResulted(baseRound);
        _distributeRewards(_roundId);

        baseRound.status = RoundStatus.SETTLED;
        emit RoundSettled(_roundId, baseRound.totalBetCounts * minBetAmount, 0, totalPlatformFees);
    }

    /**
     * @notice Distributes rewards for a specific round
     * @dev The total pool is split as follows:
     * - 90% of the total pool is distributed among the winners proportionally to their bet counts
     * - 5% of each user's bet amount goes to their referrer as a referral reward
     * - The remaining amount is collected as platform service fees
     * @param roundId The ID of the round to distribute rewards for
     */
    function _distributeRewards(uint256 roundId) internal {
        Round memory round = rounds[roundId];
        // Cache commonly used values to memory to reduce storage reads
        uint256 totalBetCounts = round.base.totalBetCounts;
        uint256 totalPool = totalBetCounts * minBetAmount;
        if (totalPool == 0) return;

        uint256 winnerTotalCounts = round.base.winnerTotalCounts;
        uint256 totalWinnerReward = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        uint256 totalReferralReward = 0;

        // Get bettors array
        address[] memory bettors = roundBettors[roundId];
        uint8 resultValue = uint8(round.result);
        // Single pass to process all reward types
        for (uint256 i = 0; i < bettors.length; ++i) {
            uint256 referralReward =
                _processUserRewards(roundId, bettors[i], resultValue, totalWinnerReward, winnerTotalCounts);
            totalReferralReward += referralReward;
        }
        // Process platform service fee
        uint256 platformFee = totalPool - totalWinnerReward - totalReferralReward;
        if (platformFee > 0) {
            vault.unlockBet(owner(), platformFee);
            totalPlatformFees += platformFee;
            emit RewardBooked(roundId, owner(), platformFee, "PlatformFee", address(0));
        }
    }
    /**
     * @notice Process rewards for a single user
     * @param roundId Round ID
     * @param bettor User address
     * @param resultValue Result value (0 or 1)
     * @param totalWinnerReward Total winner reward pool
     * @param winnerTotalCounts Total winning bet counts
     * @return referralReward Referral reward amount
     */

    function _processUserRewards(
        uint256 roundId,
        address bettor,
        uint8 resultValue,
        uint256 totalWinnerReward,
        uint256 winnerTotalCounts
    ) private returns (uint256 referralReward) {
        uint256 userWinBetCounts = userBetCounts[roundId][bettor][resultValue];
        uint256 userLossBetCounts = userBetCounts[roundId][bettor][1 - resultValue];
        uint256 userTotalBet = userWinBetCounts + userLossBetCounts;
        if (userTotalBet == 0) return 0;

        UserProfile storage reward = userProfiles[bettor];
        // 1. Process winner rewards
        if (winnerTotalCounts > 0 && userWinBetCounts > 0) {
            uint256 winnerReward = (totalWinnerReward * userWinBetCounts) / winnerTotalCounts;
            if (winnerReward > 0) {
                reward.pendingRewards += winnerReward;
                reward.winnerReward += winnerReward;
                reward.totalWins += 1;

                vault.unlockBet(bettor, winnerReward);
                emit RewardBooked(roundId, bettor, winnerReward, "Winner", bettor);
            }
        }

        // 2. Update user loss statistics
        if (userLossBetCounts > 0) {
            reward.totalLosses += userLossBetCounts;
        }

        // 3. Process referral rewards
        address referrer = userReferrers[bettor];
        if (referrer != address(0) && userTotalBet > 0) {
            referralReward = (userTotalBet * minBetAmount * referralBetPercentage) / PERCENTAGE_DENOMINATOR;
            if (referralReward > 0) {
                UserProfile storage refRewardStruct = userProfiles[referrer];
                refRewardStruct.referralBetReward += referralReward;
                refRewardStruct.pendingRewards += referralReward;

                vault.unlockBet(referrer, referralReward);
                emit RewardBooked(roundId, referrer, referralReward, "ReferralBet", bettor);
            }
        }

        return referralReward;
    }

    // ---------------------- View & Info Functions ----------------------
    /**
     * @notice Get the current round's reward information
     * @return roundId Current round ID
     * @return totalPool Total pool amount (odd + even bets)
     * @return winnerRewardTotal Total reward allocated for winners (if any)
     * @return oddPotentialReward Potential reward if ODD wins (per minBetAmount)
     * @return evenPotentialReward Potential reward if EVEN wins (per minBetAmount)
     * @return referralRewardTotal Total referral rewards available
     * @return status Current round status
     */
    function getCurrentRoundRewards()
        external
        view
        returns (
            uint256 roundId,
            uint256 totalPool,
            uint256 winnerRewardTotal,
            uint256 oddPotentialReward,
            uint256 evenPotentialReward,
            uint256 referralRewardTotal,
            uint8 status
        )
    {
        Round memory round = rounds[currentRoundId];

        uint256 totalBetCounts = round.base.totalBetCounts;
        uint256 oddTotalCounts = round.oddTotalCounts;
        uint256 evenTotalCounts = totalBetCounts > oddTotalCounts ? totalBetCounts - oddTotalCounts : 0;

        totalPool = totalBetCounts * minBetAmount;
        winnerRewardTotal = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        referralRewardTotal = (totalPool * referralBetPercentage) / PERCENTAGE_DENOMINATOR;

        oddPotentialReward = (oddTotalCounts > 0) ? winnerRewardTotal / oddTotalCounts : 0;
        evenPotentialReward = (evenTotalCounts > 0) ? winnerRewardTotal / evenTotalCounts : 0;

        return (
            currentRoundId,
            totalPool,
            winnerRewardTotal,
            oddPotentialReward,
            evenPotentialReward,
            referralRewardTotal,
            uint8(round.base.status)
        );
    }

    /**
     * @notice Returns detailed information about a round
     * @param roundId The round ID
     * @return Various round fields
     */
    function getRoundInfo(uint256 roundId)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint8, uint256, uint8)
    {
        return _getRoundInfo(roundId);
    }

    /**
     * @notice Returns detailed information about the current round.
     * @return Various round fields.
     */
    function getCurrentRoundInfo()
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint8, uint256, uint8)
    {
        return _getRoundInfo(currentRoundId);
    }

    /**
     * @dev Internal: Returns detailed round info.
     */
    function _getRoundInfo(uint256 _roundId)
        internal
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint256 settleTime,
            uint256 resultBtcPrice,
            uint256 totalBetCounts,
            uint256 winnerTotalCounts,
            uint8 status,
            uint256 oddTotalCounts,
            uint8 result
        )
    {
        Round memory round = rounds[_roundId];
        BaseRound memory base = round.base;
        return (
            base.id,
            base.startTime,
            base.endBettingTime,
            base.resultTime,
            base.settleTime,
            base.resultBtcPrice,
            base.totalBetCounts,
            base.winnerTotalCounts,
            uint8(base.status),
            round.oddTotalCounts,
            uint8(round.result)
        );
    }

    /**
     * @notice Returns the BaseRound struct for a given roundId.
     * @param roundId The round ID.
     * @return base The BaseRound struct.
     */
    function getBaseRound(uint256 roundId) external view override returns (BaseRound memory base) {
        return rounds[roundId].base;
    }

    // ---------------------- Admin Config ----------------------
    /**
     * @notice Set the round duration.
     * @param _roundDuration New round duration in seconds.
     */
    function setRoundDuration(uint256 _roundDuration) external onlyOwner whenNotPaused {
        require(_roundDuration >= 5 minutes, "Duration too short");
        require(_roundDuration <= 24 hours, "Duration too long");
        uint256 oldDuration = roundDuration;
        roundDuration = _roundDuration;
        emit RoundDurationUpdated(oldDuration, _roundDuration);
    }

    /**
     * @notice Calculates timestamps for a new round
     * @return timestamps Structured round timing data
     */
    function _calculateRoundTimestamps() internal view returns (RoundTimestamps memory timestamps) {
        timestamps.startTime = block.timestamp;
        timestamps.endBettingTime = timestamps.startTime + BETTING_PHASE_DURATION;
        timestamps.resultTime = timestamps.endBettingTime + WAITING_PHASE_DURATION;
        timestamps.settleTime = timestamps.resultTime + SETTLEMENT_PHASE_DURATION;
    }

    /**
     * @notice Calculates winner counts based on result
     * @param round Round data
     * @param result Betting result (EVEN/ODD)
     * @return winnerCounts Number of winning bets
     */
    function _calculateWinnerCounts(Round storage round, BetType result) internal view returns (uint256 winnerCounts) {
        uint256 oddTotalCounts = round.oddTotalCounts;
        uint256 totalBetCounts = round.base.totalBetCounts;

        return (result == BetType.ODD) ? oddTotalCounts : (totalBetCounts - oddTotalCounts);
    }

    /**
     * @notice Finalizes round with result data
     * @param round Round to finalize
     * @param result Betting result
     * @param btcPrice Bitcoin price used
     * @param winnerCounts Number of winning bets
     */
    function _finalizeRoundResult(Round storage round, BetType result, uint256 btcPrice, uint256 winnerCounts)
        internal
    {
        round.base.status = RoundStatus.RESULTED;
        round.result = result;
        round.base.resultBtcPrice = btcPrice;
        round.base.resultTime = block.timestamp;
        round.base.winnerTotalCounts = winnerCounts;
    }

    // ---------------------- Chainlink Automation ----------------------
    /**
     * @notice Chainlink Automation check function
     * @dev Only returns true if the current round is in the correct state and the time threshold is met
     * @return upkeepNeeded Boolean indicating if upkeep is needed
     * @return performData Encoded data for performUpkeep
     */
    function checkUpkeep(bytes calldata /* checkData */ )
        external
        view
        override
        returns (bool upkeepNeeded, bytes memory performData)
    {
        BaseRound memory baseRound = rounds[currentRoundId].base;
        return _checkAction(baseRound);
    }

    /**
     * @notice Chainlink Automation perform function
     * @dev Ensures each operation is only executed once for a given round and state
     * @param performData Encoded action data
     */
    function performUpkeep(bytes calldata performData) external override onlyAuthorized {
        _handleAutomation(performData);
    }
}
