// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {IBitcoinPricePredictionPool} from "../interfaces/IBitcoinPricePredictionPool.sol";
import {BitcoinPricePredictionPoolStorage} from "../storage/BitcoinPricePredictionPoolStorage.sol";
import {CommonPool} from "./CommonPool.sol";
import {Errors} from "../libraries/Errors.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {AutomationCompatibleInterface} from "@chainlink/contracts/src/v0.8/automation/AutomationCompatible.sol";

/**
 * @title BitcoinPricePredictionPool
 * @notice Bitcoin price prediction pool with Chainlink integration for automation and price feeds
 * @dev Extends the base pool with Chainlink functionality for automated round management and price submission
 */
contract BitcoinPricePredictionPool is
    Initializable,
    PausableUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable,
    IBitcoinPricePredictionPool,
    BitcoinPricePredictionPoolStorage,
    CommonPool,
    AutomationCompatibleInterface
{
    /// @notice Minimum time between price updates.
    uint256 public constant PRICE_UPDATE_INTERVAL = 5 minutes;
    /// @notice Last price update timestamp.
    uint256 public lastPriceUpdateTime;

    // Temporary arrays to store unique referrers, clear data after use
    /// @notice Mapping to accumulate total referred bet amount for each referrer
    mapping(address => uint256) private refBetSum;

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {}

    /**
     * @notice Contract initializer with Chainlink integration.
     * @param _owner Contract owner address.
     * @param _vault Vault contract address.
     * @param _usdtToken USDT token contract address.
     * @param _minBetAmount Minimum bet amount.
     * @param _btcPriceFeed Chainlink BTC/USD price feed address.
     */
    function initialize(
        address _owner,
        address _vault,
        address _usdtToken,
        uint256 _minBetAmount,
        address _btcPriceFeed
    ) external initializer {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();
        __CommonPool_init(_usdtToken, _vault, _minBetAmount, 500, _btcPriceFeed);

        WINNER_PERCENTAGE = 7000;
        emit PoolInitialized(launchTimestamp);
        _startNewRound();
    }

    /**
     * @notice Internal function to lock a round.
     * @dev Can only be called ONCE per round, and only if status is BETTING and time threshold is met.
     * @param _roundId The round to lock.
     */
    function _lockRound(uint256 _roundId) internal override {
        Round storage round = rounds[_roundId];
        _checkRoundCanLock(round.base);
        round.base.status = RoundStatus.LOCKED;
        emit RoundLocked(currentRoundId, block.timestamp);
    }

    /**
     * @notice Lock the current round, preventing further bets.
     * @dev Can be called by admin or automatically when endBettingTime is reached.
     */
    function lockRound() external onlyOwner {
        _lockRound(currentRoundId);
    }

    /**
     * @notice Get latest BTC price from Chainlink oracle.
     * @return price Latest BTC price.
     * @return timestamp Timestamp of the price.
     */
    function getLatestBTCPrice() external view returns (uint256 price, uint256 timestamp) {
        (, int256 _price,, uint256 updatedAt,) = btcPriceFeed.latestRoundData();
        _checkPriceFeed(_price, updatedAt);
        return (uint256(_price), updatedAt);
    }

    /**
     * @notice Start a new prediction round, only owner or contract can start.
     * @dev Only allowed if previous round is SETTLED or expired.
     */
    function startNewRound() external onlyOwner {
        _startNewRound();
    }

    /**
     * @notice Internal function to start a new prediction round.
     * @dev Ensures previous round is finished (either SETTLED or expired).
     */
    function _startNewRound() internal override {
        if (currentRoundId > 0) {
            BaseRound memory lastBaseRound = rounds[currentRoundId].base;
            _checkLastRoundSettled(lastBaseRound);
        }

        currentRoundId++;

        uint256 startTime = block.timestamp;
        uint256 endBettingTime = startTime + 15 minutes;
        uint256 resultTime = endBettingTime + 2 hours;
        uint256 settleTime = resultTime + 15 minutes;

        // Check if approaching 200-day limit
        bool isLastRound = false;
        if (block.timestamp - launchTimestamp > (MAX_DURATION_DAYS - 10) * SECONDS_PER_DAY) {
            isLastRound = true;
        }

        // Create new round
        rounds[currentRoundId] = Round({
            base: BaseRound({
                id: currentRoundId,
                startTime: startTime,
                endBettingTime: endBettingTime,
                resultTime: resultTime,
                settleTime: settleTime,
                resultBtcPrice: 0,
                totalBetCounts: 0,
                winnerTotalCounts: 0,
                status: RoundStatus.BETTING
            }),
            isLastRound: isLastRound,
            isClosestMode: isLastRound && currentRoundId > 1
        });

        if (isLastRound) {
            emit FinalRoundActivated(currentRoundId, block.timestamp);
        }

        emit RoundCreated(currentRoundId, startTime, endBettingTime, resultTime, settleTime);
    }

    /**
     * @notice Allows a user to place multiple bets in the current betting round.
     * @dev
     * - Does NOT deduplicate userBets: every bet is appended, even if betValue already exists.
     * - Validates each bet and ensures the round is active.
     * - Handles referral logic: records the referrer if it's the user's first bet.
     * - Updates user and round statistics.
     * - Ensures each bettor is only added once to roundBettors using isBettorInRound mapping.
     * - Updates userBetCounts mapping for each bet.
     * - Updates roundbetValueList and isBetValueInRound for unique price tracking.
     * - Emits BetPlaced events for each bet.
     * @param _bets An array of Bet structs, each containing betCounts (number of bets) and betValue (predicted price).
     * @param _referrer The address of the referrer (cannot be the sender themself).
     */
    function placeBets(Bet[] calldata _bets, address _referrer)
        external
        override
        nonReentrant
        whenNotPaused
        validReferrer(_referrer)
        validBets(_bets)
    {
        BaseRound storage baseRound = rounds[currentRoundId].base;
        _checkBettingRoundActive(baseRound);

        // Handle referrer logic
        address fixedReferrer = _getAndBindReferrer(msg.sender, _referrer);

        // Storage pointers for efficient access
        mapping(uint256 => uint256) storage userBetCountsMap = userBetCounts[currentRoundId][msg.sender];
        mapping(uint256 => bool) storage betValueInRound = isBetValueInRound[currentRoundId];
        Bet[] storage userBetList = userBets[currentRoundId][msg.sender];
        uint256[] storage roundBetValueArr = roundbetValueList[currentRoundId];
        uint256 totalBetCounts = 0;

        // Use unchecked to save gas (safe if betCounts never overflow uint256)
        unchecked {
            for (uint256 i = 0; i < _bets.length; ++i) {
                uint256 betValue = _bets[i].betValue;
                uint256 betCounts = _bets[i].betCounts;
                userBetCountsMap[betValue] += betCounts;
                // Store each individual bet
                userBetList.push(Bet({betCounts: betCounts, betValue: betValue}));

                // Track unique bet values for the round
                if (!betValueInRound[betValue]) {
                    betValueInRound[betValue] = true;
                    roundBetValueArr.push(betValue);
                }

                // Emit event for each bet
                emit BetPlaced(currentRoundId, msg.sender, betCounts, betValue, fixedReferrer, block.timestamp);
                totalBetCounts += betCounts;
            }
        }

        baseRound.totalBetCounts += totalBetCounts;
        _updateUserProfilesAndRoundBettors(currentRoundId, msg.sender, totalBetCounts);

        uint256 totalAmount = totalBetCounts * minBetAmount;
        vault.deposit(msg.sender, totalAmount);
    }

    /**
     * @notice Internal function to process round result: calculates total winning bets, handles closest prediction, emits events.
     * @dev Used by both manual result submission and Chainlink oracle result.
     * @param _roundId The round ID.
     * @param _originBtcPrice The result price (Decimals).
     */
    function _processRoundResult(uint256 _roundId, uint256 _originBtcPrice) internal {
        Round storage round = rounds[_roundId];
        _checkRoundRevealable(round.base);

        uint256 _resultBtcPrice = getResultBtcPrice(_originBtcPrice);
        // Get the list of all bettors for this round
        uint256 winnerTotalCounts = 0;
        address[] memory bettors = roundBettors[_roundId];
        uint256 bettorsLength = bettors.length; // Cache length for gas saving
        // Use unchecked for gas optimization (safe if userBetCounts are reasonable)
        unchecked {
            for (uint256 i = 0; i < bettorsLength; ++i) {
                winnerTotalCounts += userBetCounts[_roundId][bettors[i]][_resultBtcPrice];
            }
        }

        round.base.winnerTotalCounts = winnerTotalCounts;
        round.base.resultBtcPrice = _resultBtcPrice;
        round.base.resultTime = block.timestamp;
        round.base.status = RoundStatus.RESULTED;

        if (round.isLastRound && round.isClosestMode) {
            _findClosestPrediction(_roundId, _resultBtcPrice);
        }

        emit RoundResulted(_roundId, _originBtcPrice, _resultBtcPrice, winnerTotalCounts);
    }

    /**
     * @notice Submit the result of a round (only callable by owner).
     * @dev
     * - Can only be called if the round is in BETTING or LOCKED status and resultTime has passed.
     * - Updates the round's result price, result time, and status to RESULTED.
     * - Determines winners by matching predicted prices with the result price.
     * - Records the total number of winning bets (not unique winners).
     * - If the round is the last round and in closest mode, invokes closest prediction logic.
     * - Emits a RoundResulted event and triggers round settlement and rewards distribution.
     * @param _roundId The ID of the round to submit the result for.
     * @param _originBtcPrice The origin price (integer, 8 decimals).
     */
    function submitRoundResult(uint256 _roundId, uint256 _originBtcPrice) external onlyOwner whenNotPaused {
        _processRoundResult(_roundId, _originBtcPrice);
        _settleRound(_roundId);
    }

    /**
     * @notice Internal function to submit price from Chainlink oracle and then settle.
     * @dev
     * - Can only be called ONCE per round, and only if status is LOCKED and time threshold is met.
     * - Gets latest price from Chainlink, validates and formats it, then processes and settles the round.
     * @param _roundId The round to submit price for.
     */
    function _revealAndSettle(uint256 _roundId) internal override {
        (, int256 price,, uint256 updatedAt,) = btcPriceFeed.latestRoundData();
        _checkPriceFeed(price, updatedAt);

        // Process winners, closest prediction and emit event
        _processRoundResult(_roundId, uint256(price));

        // Call existing settle logic
        _settleRound(_roundId);
    }

    /**
     * @notice Shifts the price right by (decimals - 2) digits and rounds based on the next digit, keeping only 2 decimals.
     * @dev The precision is automatically obtained from btcPriceFeed.decimals(). For example, if decimals is 8 and price is 1234567890, the result will be 1235 (representing 12.35).
     * @param price The original price with btcPriceFeed.decimals() precision.
     * @return resultBtcPrice The price rounded to 2 decimals (as integer, e.g. 12.35 => 1235).
     */
    function getResultBtcPrice(uint256 price) public view returns (uint256 resultBtcPrice) {
        uint8 decimals = btcPriceFeed.decimals();
        require(decimals >= 3, "decimals must be at least 3");
        assembly {
            // factor = 10 ** (decimals - 2)
            let shift := sub(decimals, 2)
            let factor := 1
            for { let i := 0 } lt(i, shift) { i := add(i, 1) } { factor := mul(factor, 10) }
            // rounder = 10 ** (decimals - 3) * 5
            let roundShift := sub(decimals, 3)
            let rounder := 1
            for { let i := 0 } lt(i, roundShift) { i := add(i, 1) } { rounder := mul(rounder, 10) }
            rounder := mul(rounder, 5)
            // result = (price + rounder) / factor
            resultBtcPrice := div(add(price, rounder), factor)
        }
    }

    /**
     * @notice Finds the closest prediction to the result price for the given round.
     * @dev Iterates all bettors and all bet prices for the round, finds the prediction with the minimal absolute difference to the result.
     *      If multiple predictions have the same difference, the smallest predicted price is chosen.
     * @param _roundId The round ID.
     * @param _resultPrice The actual result price.
     */
    function _findClosestPrediction(uint256 _roundId, uint256 _resultPrice) internal {
        uint256 closestDiff = type(uint256).max;
        uint256 closestPredictedPrice = 0;

        address[] memory bettors = roundBettors[_roundId];
        uint256[] memory priceList = roundbetValueList[_roundId];
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            for (uint256 j = 0; j < priceList.length; j++) {
                uint256 betPrice = priceList[j];
                // Check if this bettor has placed any bet on this price
                if (userBetCounts[_roundId][bettor][betPrice] > 0) {
                    uint256 diff = betPrice > _resultPrice ? betPrice - _resultPrice : _resultPrice - betPrice;
                    // Update if closer, or equally close but smaller price
                    if (diff < closestDiff || (diff == closestDiff && betPrice < closestPredictedPrice)) {
                        closestDiff = diff;
                        closestPredictedPrice = betPrice;
                    }
                }
            }
        }
        closestPriceDiff[_roundId] = closestDiff;
        closestPrice[_roundId] = closestPredictedPrice;
    }

    /**
     * @notice Settle and distribute rewards for a round according to Pool 1 scheme.
     *         All rewards are unlocked in the Vault via unlockBet.
     *         Platform fee is recorded and can be rolled over to the next round as the base pool.
     * @param _roundId The round to settle and record rewards for.
     */
    function settleRound(uint256 _roundId) external onlyOwner nonReentrant {
        _settleRound(_roundId);
    }

    /**
     * @notice Handles platform fee unlocking for the last round if applicable.
     * @dev Unlocks the current initial pool amount to the owner and records it as total platform fees.
     * @param round The round struct to check if it's the last round.
     */
    function _handleLastRoundPlatformFee(Round memory round) internal {
        if (round.isLastRound) {
            vault.unlockBet(owner(), currentInitialPoolAmount);
            totalPlatformFees = currentInitialPoolAmount;
        }
    }

    /**
     * @notice Settles a round and distributes rewards
     * @param _roundId The ID of the round to settle
     */
    function _settleRound(uint256 _roundId) internal {
        // Cache round in memory to reduce SLOAD operations
        Round storage roundStorage = rounds[_roundId];
        Round memory round = roundStorage;
        _revertIfNotResulted(round.base);
        // If no bets, only update status and handle last round logic
        if (round.base.totalBetCounts == 0) {
            _handleLastRoundPlatformFee(round);
            roundStorage.base.status = RoundStatus.SETTLED;
            emit RoundSettled(_roundId, 0, 0);
            return;
        }

        // Cache frequently accessed storage variables
        uint256 winnerTotalCounts = round.base.winnerTotalCounts;
        uint256 pool = currentInitialPoolAmount + round.base.totalBetCounts * minBetAmount;
        uint256 resultPrice = round.base.resultBtcPrice;
        // memory type, avoid unnecessary sload
        address[] memory bettors = roundBettors[_roundId];
        uint256 bettorsLen = bettors.length;
        // Calculate reward percentages
        uint256 winnerTotalReward = (pool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        uint256 winnerRefTotalReward = (pool * WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        // Initialize accumulators
        uint256 totalWinnerRewards = 0;
        uint256 totalWinnerRefRewards = 0;
        uint256 totalBetRefRewards = 0;

        // Single-pass processing for all reward types
        unchecked {
            for (uint256 i = 0; i < bettorsLen; ++i) {
                address bettor = bettors[i];
                uint256 totalBetCount = userRoundBetCounts[_roundId][bettor];

                // Process referral bet rewards directly
                address referrer = userReferrers[bettor];
                if (referrer != address(0) && totalBetCount > 0) {
                    uint256 betAmount = totalBetCount * minBetAmount;
                    uint256 betRefReward = (betAmount * referralBetPercentage) / PERCENTAGE_DENOMINATOR;
                    // Update referrer profile
                    UserProfile storage refProfile = userProfiles[referrer];
                    refProfile.pendingRewards += betRefReward;
                    refProfile.referralBetReward += betRefReward;
                    // Unlock rewards in vault
                    vault.unlockBet(referrer, betRefReward);
                    emit RewardBooked(_roundId, referrer, betRefReward, "ReferralBet");
                    totalBetRefRewards += betRefReward;
                }

                // Process winner rewards
                uint256 winCount = userBetCounts[_roundId][bettor][resultPrice];
                if (winCount > 0) {
                    uint256 winnerReward = (winnerTotalReward * winCount) / winnerTotalCounts;

                    // Update user profile
                    UserProfile storage profile = userProfiles[bettor];
                    profile.pendingRewards += winnerReward;
                    profile.winnerReward += winnerReward;
                    profile.totalWins += winCount;

                    // Unlock rewards in vault
                    vault.unlockBet(bettor, winnerReward);
                    emit RewardBooked(_roundId, bettor, winnerReward, "Winner");
                    totalWinnerRewards += winnerReward;

                    // Process winner referral rewards
                    if (referrer != address(0)) {
                        uint256 winnerRefReward = (winnerRefTotalReward * winCount) / winnerTotalCounts;

                        // Update referrer profile
                        UserProfile storage refProfile = userProfiles[referrer];
                        refProfile.pendingRewards += winnerRefReward;
                        refProfile.winnerReferralReward += winnerRefReward;
                        // Unlock rewards in vault
                        vault.unlockBet(referrer, winnerRefReward);
                        emit RewardBooked(_roundId, referrer, winnerRefReward, "WinnerReferral");
                        totalWinnerRefRewards += winnerRefReward;
                    }
                } else if (totalBetCount > 0) {
                    // Update loss statistics for non-winners
                    userProfiles[bettor].totalLosses += totalBetCount;
                }
            }
        }

        // Calculate total distributed and platform fee
        uint256 totalDistributed = totalWinnerRewards + totalWinnerRefRewards + totalBetRefRewards;
        uint256 fee = 0;
        if (pool > totalDistributed) {
            fee = pool - totalDistributed;
            currentInitialPoolAmount = fee; // Rollover to next round
        } else {
            currentInitialPoolAmount = 0;
        }

        // Handle last round platform fee
        _handleLastRoundPlatformFee(round);
        // Update round status
        roundStorage.base.status = RoundStatus.SETTLED;
        emit RoundSettled(_roundId, pool, fee);
    }

    /**
     * @notice Replenish the pool (only callable by owner). USDT is deposited to the vault.
     * @param _amount Amount to add.
     */
    function replenishPool(uint256 _amount) external nonReentrant onlyOwner whenNotPaused {
        require(_amount > 0, "Amount must be greater than 0");
        vault.deposit(msg.sender, _amount);

        currentInitialPoolAmount += _amount;

        emit PoolReplenished(_amount, IERC20(usdtToken).balanceOf(address(vault)));
    }

    /**
     * @notice Set a round as the last round (only callable by owner).
     * @param roundId The round ID to mark as last.
     */
    function setLastRound(uint256 roundId) external onlyOwner whenNotPaused {
        rounds[roundId].isLastRound = true;
    }

    /**
     * @notice Returns the BaseRound struct for a given roundId.
     * @param roundId The round ID.
     * @return base The BaseRound struct.
     */
    function getBaseRound(uint256 roundId) external view override returns (BaseRound memory base) {
        return rounds[roundId].base;
    }

    /**
     * @notice Get all information of a specific round.
     * @param roundId The round ID.
     * @return Multiple round fields (see implementation).
     */
    function getRoundInfo(uint256 roundId)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint8, bool, bool)
    {
        return _getRoundInfo(roundId);
    }

    /**
     * @notice Get all information of the current round.
     * @return Multiple round fields (see implementation).
     */
    function getCurrentRoundInfo()
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint8, bool, bool)
    {
        return _getRoundInfo(currentRoundId);
    }

    function _getRoundInfo(uint256 roundId)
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
            bool isLastRound,
            bool isClosestMode
        )
    {
        Round memory round = rounds[roundId];
        BaseRound memory baseRound = round.base;
        return (
            baseRound.id,
            baseRound.startTime,
            baseRound.endBettingTime,
            baseRound.resultTime,
            baseRound.settleTime,
            baseRound.resultBtcPrice,
            baseRound.totalBetCounts,
            baseRound.winnerTotalCounts,
            uint8(baseRound.status),
            round.isLastRound,
            round.isClosestMode
        );
    }

    /**
     * @notice Get the current round's reward information.
     * @return roundId Current round ID.
     * @return totalPool Total pool amount (initial pool + current round bets).
     * @return winnerRewardTotal Total reward allocated for winners (if any).
     * @return winnerReferralReward Estimated reward per winning bet (if winners exist).
     * @return status Current round status.
     */
    function getCurrentRoundRewards()
        external
        view
        returns (
            uint256 roundId,
            uint256 totalPool,
            uint256 winnerRewardTotal,
            uint256 winnerReferralReward,
            uint8 status
        )
    {
        BaseRound memory baseRound = rounds[currentRoundId].base;

        // Calculate total pool (initial pool + current round bets)
        totalPool = currentInitialPoolAmount + baseRound.totalBetCounts * minBetAmount;

        // Calculate total winner reward (WINNER_PERCENTAGE% of the pool)
        winnerRewardTotal = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        // Calculate winner referral reward
        winnerReferralReward = (totalPool * WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        return (currentRoundId, totalPool, winnerRewardTotal, winnerReferralReward, uint8(baseRound.status));
    }

    /**
     * @notice Get the number of bettors for a specific price.
     * @param _roundId Round ID.
     * @param _price Predicted price.
     * @return Number of bettors.
     */
    function getPriceBettorCount(uint256 _roundId, uint256 _price) external view returns (uint256) {
        address[] memory bettors = roundBettors[_roundId];
        uint256 count = 0;
        for (uint256 i = 0; i < bettors.length; i++) {
            if (userBetCounts[_roundId][bettors[i]][_price] > 0) {
                count++;
            }
        }
        return count;
    }

    /**
     * @notice Chainlink Automation check function.
     * @dev Only returns true if the current round is in the correct state and the time threshold is met.
     *      This prevents unnecessary or duplicate upkeeps.
     * @return upkeepNeeded Boolean indicating if upkeep is needed.
     * @return performData Encoded data for performUpkeep.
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
     * @notice Chainlink Automation perform function.
     * @dev Ensures each operation is only executed once for a given round and state.
     *      If performUpkeep is called multiple times, subsequent calls will revert due to status checks.
     * @param performData Encoded action data.
     */
    function performUpkeep(bytes calldata performData) external override {
        _handleAutomation(performData);
    }
}
