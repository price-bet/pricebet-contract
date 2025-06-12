// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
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
 * @notice Implements the logic for betting on the odd/even outcome of Bitcoin price digits sum.
 *      Funds are managed via an external Vault contract.
 *      Each bet must be a multiple of the minimum bet amount, and each unit is treated as an independent bet.
 *      Optimized for settlement using userBetCounts and roundBettors, not userBets.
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

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {}

    /**
     * @notice Initializes the contract and sets up the first betting round.
     * @param _owner Address that will be set as the contract owner.
     * @param _usdtToken Address of the USDT token contract.
     * @param _vault Address of the Vault contract for fund custody.
     * @param _platformFeePercentage Platform fee percentage (basis points, 10000 = 100%).
     * @param _referralPercentage Referral reward percentage (basis points, 10000 = 100%).
     * @param _minBetAmount Minimum bet amount per unit.
     * @param _btcPriceFeed Chainlink BTC/USD price feed address.
     * @param _automationRegistry Chainlink automation registry address.
     */
    function initialize(
        address _owner,
        address _usdtToken,
        address _vault,
        uint256 _platformFeePercentage,
        uint256 _referralPercentage,
        uint256 _minBetAmount,
        address _btcPriceFeed,
        address _automationRegistry
    ) external initializer validFees(_platformFeePercentage, _referralPercentage) {
        __CommonPool_init(_usdtToken, _vault, _minBetAmount, _referralPercentage, _btcPriceFeed, _automationRegistry);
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
     * @dev Internal function to create a new betting round.
     */
    function _startNewRound() internal override {
        // If not the first round, ensure the previous round has ended
        if (currentRoundId > 0) {
            Round storage lastRound = rounds[currentRoundId];
            _checkLastRoundSettled(lastRound.base);
        }

        currentRoundId++;

        // Calculate round timestamps
        RoundTimestamps memory timestamps = _calculateRoundTimestamps();
        // Initialize new round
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
     * @notice Start a new prediction round, only owner or contract can start.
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
     * @notice Lock the current round, preventing further bets.
     * @dev Can be called by admin or automatically when endBettingTime is reached.
     */
    function lockRound() external onlyOwner {
        _lockRound(currentRoundId);
    }

    // ---------------------- Betting Functions ----------------------
    /**
     * @notice Place multiple bets on the odd/even outcome of Bitcoin price digits sum.
     * @dev Referrer is only recorded on the user's first bet, and must not be self.
     *      Each bet is treated as an independent unit with the minimum bet amount.
     *      userBets is only used for history, not for settlement.
     * @param _bets Array of Bet structures: betCounts and betValue (0=EVEN, 1=ODD).
     * @param _referrer Referrer address (zero address if no referrer).
     */
    function placeBets(Bet[] calldata _bets, address _referrer)
        external
        override
        nonReentrant
        whenNotPaused
        validReferrer(_referrer)
        validBets(_bets)
    {
        // Get the current round
        Round storage round = rounds[currentRoundId];
        // Validate round and betting conditions
        _checkBettingRoundActive(round.base);

        // Handle referrer logic
        address fixedReferrer = _getAndBindReferrer(msg.sender, _referrer);
        uint256 betsLength = _bets.length;
        uint256 oddTotalCounts;
        uint256 evenTotalCounts;
        uint256 totalBetCounts;
        Bet[] storage userBetList = userBets[currentRoundId][msg.sender];

        // Efficiently accumulate bet counts and store user bets
        unchecked {
            for (uint256 i = 0; i < betsLength; ++i) {
                uint256 betCounts = _bets[i].betCounts;
                uint256 betValue = _bets[i].betValue;
                if (betValue == 0) {
                    evenTotalCounts += betCounts;
                    userBetCounts[currentRoundId][msg.sender][0] += betCounts;
                } else {
                    oddTotalCounts += betCounts;
                    userBetCounts[currentRoundId][msg.sender][1] += betCounts;
                }
                userBetList.push(Bet({betCounts: betCounts, betValue: betValue}));
                totalBetCounts += betCounts;
            }
        }

        round.oddTotalCounts += oddTotalCounts;
        round.base.totalBetCounts += totalBetCounts;
        _updateUserProfilesAndRoundBettors(currentRoundId, msg.sender, totalBetCounts);

        emit BetPlaced(currentRoundId, msg.sender, evenTotalCounts, oddTotalCounts, fixedReferrer);

        vault.deposit(msg.sender, totalBetCounts * minBetAmount);
    }

    // ---------------------- Result Submission & Settlement ----------------------
    /**
     * @notice Submit the result for a round based on Bitcoin price.
     * @dev Can only be done after the round is locked and result time is reached.
     *      Automatically settles the round after result submission.
     * @param _roundId Round ID.
     * @param _bitcoinPrice Bitcoin price at result time
     */
    function submitRoundResult(uint256 _roundId, uint256 _bitcoinPrice) external onlyOwner {
        _processRoundResult(_roundId, _bitcoinPrice);
    }

    /**
     * @dev Internal function to fetch price from Chainlink and settle the round.
     *      Only callable after round is locked and result time is reached.
     * @param _roundId Round ID.
     */
    function _revealAndSettle(uint256 _roundId) internal override {
        (, int256 price,, uint256 updatedAt,) = btcPriceFeed.latestRoundData();
        _checkPriceFeed(price, updatedAt);

        _processRoundResult(_roundId, uint256(price));
    }

    /**
     * @notice Processes the round result and triggers settlement.
     * @dev Calculates the result based on the digit sum parity of the provided BTC price,
     *      updates round status, emits relevant events, and initiates settlement.
     * @param _roundId The unique identifier for the round.
     * @param btcPrice The Bitcoin price used for result calculation.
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
     * @dev Internal function to settle a round and distribute rewards.
     * @param _roundId The round to settle.
     */
    function _settleRound(uint256 _roundId) internal {
        BaseRound storage baseRound = rounds[_roundId].base;
        _revertIfNotResulted(baseRound);
        _distributeRewards(_roundId);
        baseRound.status = RoundStatus.SETTLED;

        emit RoundSettled(_roundId, baseRound.totalBetCounts, totalPlatformFees);
    }

    /**
     * @dev Distributes rewards for a specific round.
     *
     * The total pool is split as follows:
     * - 90% of the total pool is distributed among the winners proportionally to their bet counts.
     * - 5% of each user's bet amount goes to their referrer as a referral reward.
     * - The remaining amount is collected as platform service fees.
     *
     * @param roundId The ID of the round to distribute rewards for.
     */
    function _distributeRewards(uint256 roundId) internal {
        Round memory round = rounds[roundId];
        // Cache commonly used values to memory to reduce storage reads
        uint256 totalBetCounts = round.base.totalBetCounts;
        uint256 minBet = minBetAmount;
        uint256 totalPool = totalBetCounts * minBet;
        if (totalPool == 0) return;

        uint256 winnerTotalCounts = round.base.winnerTotalCounts;
        uint256 TotalWinnerReward = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        uint256 totalReferralReward = 0;
        // memory type, avoid unnecessary sload
        address[] memory bettors = roundBettors[roundId];
        uint256 bettorsLen = bettors.length;
        uint8 resultValue = uint8(round.result);
        // Single pass to process all reward types
        for (uint256 i = 0; i < bettorsLen; ++i) {
            address bettor = bettors[i];
            uint256 userWinBetCounts = userBetCounts[roundId][bettor][resultValue];
            uint256 userLossBetCounts = userBetCounts[roundId][bettor][1 - resultValue];
            uint256 userTotalBet = userWinBetCounts + userLossBetCounts;
            if (userTotalBet == 0) continue;

            UserProfile storage reward = userProfiles[bettor];
            // 1. Process winner rewards
            if (winnerTotalCounts > 0 && userWinBetCounts > 0) {
                uint256 winnerReward = (TotalWinnerReward * userWinBetCounts) / winnerTotalCounts;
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
                uint256 refReward = (userTotalBet * minBet * referralBetPercentage) / PERCENTAGE_DENOMINATOR;
                if (refReward > 0) {
                    UserProfile storage refRewardStruct = userProfiles[referrer];
                    refRewardStruct.referralBetReward += refReward;
                    refRewardStruct.pendingRewards += refReward;
                    totalReferralReward += refReward;
                    vault.unlockBet(referrer, refReward);
                    emit RewardBooked(roundId, referrer, refReward, "ReferralBet", bettor);
                }
            }
        }
        // 4. Process platform service fee
        uint256 platformFee = totalPool - TotalWinnerReward - totalReferralReward;
        if (platformFee > 0) {
            vault.unlockBet(owner(), platformFee);
            totalPlatformFees += platformFee;
            emit RewardBooked(roundId, owner(), platformFee, "PlatformFee", address(0));
        }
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
        uint8 roundStatus = uint8(round.base.status);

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
            roundStatus
        );
    }

    /**
     * @notice Returns detailed information about a round.
     * @param roundId The round ID.
     * @return Various round fields.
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
     * @dev Calculates timestamps for a new round
     * @return timestamps Structured round timing data
     */
    function _calculateRoundTimestamps() internal view returns (RoundTimestamps memory timestamps) {
        timestamps.startTime = block.timestamp;
        timestamps.endBettingTime = timestamps.startTime + BETTING_PHASE_DURATION;
        timestamps.resultTime = timestamps.endBettingTime + WAITING_PHASE_DURATION;
        timestamps.settleTime = timestamps.resultTime + SETTLEMENT_PHASE_DURATION;
    }

    /**
     * @dev Calculates winner counts based on result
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
     * @dev Finalizes round with result data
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
     * @dev Only returns true if the current round is in the correct state and the time threshold is met.
     *      This prevents unnecessary or duplicate upkeeps.
     * @return upkeepNeeded Boolean indicating if upkeep is needed
     * @return performData Encoded data for performUpkeep
     */
    function checkUpkeep(bytes calldata /* checkData */ )
        external
        view
        override
        onlyAutomation
        returns (bool upkeepNeeded, bytes memory performData)
    {
        BaseRound memory baseRound = rounds[currentRoundId].base;
        return _checkAction(baseRound);
    }

    /**
     * @notice Chainlink Automation perform function
     * @dev Ensures each operation is only executed once for a given round and state.
     *      If performUpkeep is called multiple times, subsequent calls will revert due to status checks.
     * @param performData Encoded action data
     */
    function performUpkeep(bytes calldata performData) external override onlyAutomation {
        _handleAutomation(performData);
    }
}
