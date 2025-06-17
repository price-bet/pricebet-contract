// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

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
    /// @notice Default winner percentage (70% of pool goes to winners)
    uint256 private constant DEFAULT_WINNER_PERCENTAGE = 7000;
    /// @notice Betting phase duration (15 minutes)
    uint256 private constant BETTING_PHASE_DURATION = 15 minutes;

    /// @notice Waiting phase duration (2 hours)
    uint256 private constant WAITING_PHASE_DURATION = 2 hours;

    /// @notice Settlement phase duration (15 minutes)
    uint256 private constant SETTLEMENT_PHASE_DURATION = 15 minutes;

    /// @notice Struct to hold reward calculation parameters to reduce stack depth
    struct RewardParams {
        uint256 roundId;
        uint256 resultPrice;
        uint256 winnerTotalReward;
        uint256 winnerRefTotalReward;
        uint256 winnerTotalCounts;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor

    constructor() {}

    /**
     * @notice Contract initializer with Chainlink integration
     * @param _owner Contract owner address
     * @param _vault Vault contract address
     * @param _usdtToken USDT token contract address
     * @param _minBetAmount Minimum bet amount
     * @param _btcPriceFeed Chainlink BTC/USD price feed address
     */
    function initialize(
        address _owner,
        address _vault,
        address _usdtToken,
        uint256 _minBetAmount,
        address _btcPriceFeed
    ) external initializer {
        __CommonPool_init(_usdtToken, _vault, _minBetAmount, 500, _btcPriceFeed);
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        WINNER_PERCENTAGE = DEFAULT_WINNER_PERCENTAGE;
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
     * @notice Start a new prediction round, only owner can start
     * @dev Only allowed if previous round is SETTLED or expired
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
            Round memory currentRound = rounds[currentRoundId];
            _checkLastRoundSettled(currentRound.base);
            if (currentRound.isLastRound) {
                return;
            }
        }

        currentRoundId++;
        // Check if approaching 200-day limit
        bool isLastRound = false;
        if (block.timestamp - launchTimestamp > (MAX_DURATION_DAYS - 10) * SECONDS_PER_DAY) {
            isLastRound = true;
            emit FinalRoundActivated(currentRoundId, block.timestamp);
        }

        // Initialize new round
        Round storage round = rounds[currentRoundId];
        RoundTimestamps memory timestamps = _calculateRoundTimestamps();
        _initializeBaseRound(round.base, timestamps);
        round.isLastRound = isLastRound;
        round.isClosestMode = isLastRound;

        emit RoundCreated(
            currentRoundId,
            timestamps.startTime,
            timestamps.endBettingTime,
            timestamps.resultTime,
            timestamps.settleTime
        );
    }

    /**
     * @notice Allows a user to place multiple bets in the current betting round
     * @dev Validates each bet, handles referral logic, updates statistics, and emits events
     * @param _bets An array of Bet structs containing betCounts and betValue
     * @param _referrer The address of the referrer (cannot be the sender)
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

        // Handle referrer logic and process bets
        address fixedReferrer = _getAndBindReferrer(msg.sender, _referrer);
        uint256 totalBetCounts = _processBetsInternal(_bets, fixedReferrer);

        // Update round and user statistics
        baseRound.totalBetCounts += totalBetCounts;
        _updateUserProfilesAndRoundBettors(currentRoundId, msg.sender, totalBetCounts);

        // Handle vault deposit
        uint256 totalAmount = totalBetCounts * minBetAmount;
        vault.deposit(msg.sender, totalAmount);
    }

    /**
     * @notice Internal function to process bets and reduce stack depth
     * @param _bets Array of bets to process
     * @param _fixedReferrer The fixed referrer address for events
     * @return totalBetCounts Total number of bets placed
     */
    function _processBetsInternal(Bet[] calldata _bets, address _fixedReferrer)
        private
        returns (uint256 totalBetCounts)
    {
        // Get storage references once to save gas
        mapping(uint256 => uint256) storage userBetCountsMap = userBetCounts[currentRoundId][msg.sender];
        mapping(uint256 => bool) storage betValueInRound = isBetValueInRound[currentRoundId];
        Bet[] storage userBetList = userBets[currentRoundId][msg.sender];
        uint256[] storage roundBetValueArr = roundbetValueList[currentRoundId];

        // Process each bet
        unchecked {
            for (uint256 i = 0; i < _bets.length; ++i) {
                // Extract bet data to avoid repeated array access
                Bet calldata currentBet = _bets[i];
                uint256 betValue = currentBet.betValue;
                uint256 betCounts = currentBet.betCounts;

                // Update user bet counts
                userBetCountsMap[betValue] += betCounts;

                // Store bet in user's bet list
                userBetList.push(Bet({betCounts: betCounts, betValue: betValue}));

                // Track unique bet values for the round
                if (!betValueInRound[betValue]) {
                    betValueInRound[betValue] = true;
                    roundBetValueArr.push(betValue);
                }

                totalBetCounts += betCounts;
                emit BetPlaced(currentRoundId, msg.sender, betCounts, betValue, _fixedReferrer);
            }
        }

        return totalBetCounts;
    }

    /**
     * @notice Internal function to process round result
     * @dev Calculates total winning bets, handles closest prediction, emits events
     * @param _roundId The round ID
     * @param _originBtcPrice The result price with original decimals
     */
    function _processRoundResult(uint256 _roundId, uint256 _originBtcPrice) internal {
        _validRoundId(_roundId);
        Round storage round = rounds[_roundId];
        _checkRoundRevealable(round.base);

        uint256 _resultBtcPrice = getResultBtcPrice(_originBtcPrice);

        // Calculate winner total counts
        uint256 winnerTotalCounts = _calculateWinnerTotalCounts(_roundId, _resultBtcPrice);

        // Update round data
        round.base.winnerTotalCounts = winnerTotalCounts;
        round.base.resultBtcPrice = _resultBtcPrice;
        round.base.resultTime = block.timestamp;
        round.base.status = RoundStatus.RESULTED;

        // Handle closest prediction for last round
        if (round.isLastRound && round.isClosestMode) {
            _findClosestPrediction(_roundId, _resultBtcPrice);
        }

        emit RoundResulted(_roundId, _originBtcPrice, _resultBtcPrice, winnerTotalCounts);
    }

    /**
     * @notice Calculate total winning bet counts for a round
     * @param _roundId The round ID
     * @param _resultBtcPrice The result price
     * @return winnerTotalCounts Total winning bet counts
     */
    function _calculateWinnerTotalCounts(uint256 _roundId, uint256 _resultBtcPrice)
        private
        view
        returns (uint256 winnerTotalCounts)
    {
        address[] memory bettors = roundBettors[_roundId];
        unchecked {
            for (uint256 i = 0; i < bettors.length; ++i) {
                winnerTotalCounts += userBetCounts[_roundId][bettors[i]][_resultBtcPrice];
            }
        }

        return winnerTotalCounts;
    }

    /**
     * @notice Submit the result of a round (only callable by owner)
     * @param _roundId The ID of the round to submit the result for
     * @param _originBtcPrice The origin price (integer, with original decimals)
     */
    function submitRoundResult(uint256 _roundId, uint256 _originBtcPrice) external onlyOwner whenNotPaused {
        _processRoundResult(_roundId, _originBtcPrice);
        _settleRound(_roundId);
    }

    /**
     * @notice Internal function to submit price from Chainlink oracle and then settle
     * @param _roundId The round to submit price for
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
     * @notice Converts price to result format with 2 decimal places
     * @dev Shifts the price right by (decimals - 2) digits and rounds based on the next digit
     * @param price The original price with btcPriceFeed.decimals() precision
     * @return resultBtcPrice The price rounded to 2 decimals (as integer)
     */
    function getResultBtcPrice(uint256 price) public view returns (uint256 resultBtcPrice) {
        uint8 decimals = btcPriceFeed.decimals();
        require(decimals >= 3 && decimals <= 18, "Unsupported decimals");

        assembly {
            // Calculate factor = 10 ** (decimals - 2)
            let shift := sub(decimals, 2)
            let factor := 1
            for { let i := 0 } lt(i, shift) { i := add(i, 1) } { factor := mul(factor, 10) }

            // Calculate rounder = 10 ** (decimals - 3) * 5
            let roundShift := sub(decimals, 3)
            let rounder := 1
            for { let i := 0 } lt(i, roundShift) { i := add(i, 1) } { rounder := mul(rounder, 10) }
            rounder := mul(rounder, 5)

            // Calculate result = (price + rounder) / factor
            resultBtcPrice := div(add(price, rounder), factor)
        }
    }

    /**
     * @notice Finds the closest prediction to the result price for the given round
     * @param _roundId The round ID
     * @param _resultPrice The actual result price
     */
    function _findClosestPrediction(uint256 _roundId, uint256 _resultPrice) internal {
        uint256 closestDiff = type(uint256).max;
        uint256 closestPredictedPrice = 0;

        uint256[] memory priceList = roundbetValueList[_roundId];
        // Single pass through unique prices only
        for (uint256 i = 0; i < priceList.length; i++) {
            uint256 betPrice = priceList[i];
            uint256 diff = betPrice > _resultPrice ? betPrice - _resultPrice : _resultPrice - betPrice;

            if (diff < closestDiff || (diff == closestDiff && betPrice < closestPredictedPrice)) {
                closestDiff = diff;
                closestPredictedPrice = betPrice;
            }
        }

        closestPriceDiff[_roundId] = closestDiff;
        closestPrice[_roundId] = closestPredictedPrice;
    }

    /**
     * @notice Handles platform fee unlocking for the last round if applicable
     * @param round The round struct to check if it's the last round
     */
    function _handleLastRoundPlatformFee(Round memory round) internal {
        if (round.isLastRound) {
            vault.unlockBet(owner(), currentInitialPoolAmount);
            totalPlatformFees = currentInitialPoolAmount;
        }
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
     * @notice Settles a round and distributes rewards
     * @param _roundId The ID of the round to settle
     */
    function _settleRound(uint256 _roundId) internal {
        Round storage roundStorage = rounds[_roundId];
        Round memory round = roundStorage;
        _revertIfNotResulted(round.base);

        // Handle case with no bets
        if (round.base.totalBetCounts == 0) {
            _handleLastRoundPlatformFee(round);
            roundStorage.base.status = RoundStatus.SETTLED;
            emit RoundSettled(_roundId, currentInitialPoolAmount, 0, 0);
            return;
        }

        // Calculate pool and process rewards
        uint256 pool = currentInitialPoolAmount + round.base.totalBetCounts * minBetAmount;
        (uint256 totalDistributed, uint256 fee) = _processAllRewards(_roundId, round, pool);

        // Handle last round platform fee
        _handleLastRoundPlatformFee(round);

        // Update round status
        roundStorage.base.status = RoundStatus.SETTLED;
        emit RoundSettled(_roundId, pool, totalDistributed, fee);
    }

    /**
     * @notice Process all reward types for a round
     * @param _roundId The round ID
     * @param round The round data
     * @param pool The total pool amount
     * @return totalDistributed Total rewards distributed
     * @return fee Platform fee amount
     */
    function _processAllRewards(uint256 _roundId, Round memory round, uint256 pool)
        private
        returns (uint256 totalDistributed, uint256 fee)
    {
        // Create reward parameters struct
        RewardParams memory params = RewardParams({
            roundId: _roundId,
            resultPrice: round.base.resultBtcPrice,
            winnerTotalReward: (pool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR,
            winnerRefTotalReward: (pool * WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR,
            winnerTotalCounts: round.base.winnerTotalCounts
        });

        // Get bettors list
        address[] memory bettors = roundBettors[_roundId];

        // Initialize reward accumulators
        uint256 totalWinnerRewards = 0;
        uint256 totalWinnerRefRewards = 0;
        uint256 totalBetRefRewards = 0;

        // Process rewards for each bettor
        unchecked {
            for (uint256 i = 0; i < bettors.length; ++i) {
                address bettor = bettors[i];

                // Process bet referral rewards
                uint256 betRefReward = _processBetReferralRewards(_roundId, bettor);
                totalBetRefRewards += betRefReward;

                // Process winner rewards
                (uint256 winnerReward, uint256 winnerRefReward) = _processWinnerRewards(bettor, params);

                totalWinnerRewards += winnerReward;
                totalWinnerRefRewards += winnerRefReward;
            }
        }

        // Calculate total distributed and platform fee
        totalDistributed = totalWinnerRewards + totalWinnerRefRewards + totalBetRefRewards;

        if (pool > totalDistributed) {
            fee = pool - totalDistributed;
            currentInitialPoolAmount = fee; // Rollover to next round
        } else {
            currentInitialPoolAmount = 0;
            fee = 0;
        }

        return (totalDistributed, fee);
    }

    /**
     * @notice Process bet referral rewards for a bettor
     * @param _roundId The round ID
     * @param bettor The bettor address
     * @return betRefReward The bet referral reward amount
     */
    function _processBetReferralRewards(uint256 _roundId, address bettor) private returns (uint256 betRefReward) {
        uint256 totalBetCount = userRoundBetCounts[_roundId][bettor];
        address referrer = userReferrers[bettor];

        if (referrer != address(0) && totalBetCount > 0) {
            uint256 betAmount = totalBetCount * minBetAmount;
            betRefReward = (betAmount * referralBetPercentage) / PERCENTAGE_DENOMINATOR;

            // Update referrer profile
            UserProfile storage refProfile = userProfiles[referrer];
            refProfile.pendingRewards += betRefReward;
            refProfile.referralBetReward += betRefReward;

            // Unlock rewards in vault
            vault.unlockBet(referrer, betRefReward);
            emit RewardBooked(_roundId, referrer, betRefReward, "ReferralBet", bettor);
        }

        return betRefReward;
    }

    /**
     * @notice Process winner rewards for a bettor using struct parameters
     * @param bettor The bettor address
     * @param params The reward parameters struct
     * @return winnerReward The winner reward amount
     * @return winnerRefReward The winner referral reward amount
     */
    function _processWinnerRewards(address bettor, RewardParams memory params)
        private
        returns (uint256 winnerReward, uint256 winnerRefReward)
    {
        uint256 winCount = userBetCounts[params.roundId][bettor][params.resultPrice];

        if (winCount > 0) {
            // Calculate winner reward
            winnerReward = (params.winnerTotalReward * winCount) / params.winnerTotalCounts;

            // Update user profile
            UserProfile storage profile = userProfiles[bettor];
            profile.pendingRewards += winnerReward;
            profile.winnerReward += winnerReward;
            profile.totalWins += winCount;

            // Unlock rewards in vault
            vault.unlockBet(bettor, winnerReward);
            emit RewardBooked(params.roundId, bettor, winnerReward, "Winner", bettor);

            // Process winner referral rewards
            address referrer = userReferrers[bettor];
            if (referrer != address(0)) {
                winnerRefReward = (params.winnerRefTotalReward * winCount) / params.winnerTotalCounts;

                // Update referrer profile
                UserProfile storage refProfile = userProfiles[referrer];
                refProfile.pendingRewards += winnerRefReward;
                refProfile.winnerReferralReward += winnerRefReward;

                // Unlock rewards in vault
                vault.unlockBet(referrer, winnerRefReward);
                emit RewardBooked(params.roundId, referrer, winnerRefReward, "WinnerReferral", bettor);
            }
        } else {
            // Update loss statistics for non-winners
            uint256 totalBetCount = userRoundBetCounts[params.roundId][bettor];
            if (totalBetCount > 0) {
                userProfiles[bettor].totalLosses += totalBetCount;
            }
        }

        return (winnerReward, winnerRefReward);
    }

    /**
     * @notice Replenish the pool (only callable by owner)
     * @param _amount Amount to add
     */
    function replenishPool(uint256 _amount) external nonReentrant onlyOwner whenNotPaused {
        require(_amount > 0, "Amount must be greater than 0");
        IERC20(usdtToken).approve(address(vault), _amount);
        vault.deposit(msg.sender, _amount);
        currentInitialPoolAmount += _amount;
        emit PoolReplenished(_amount, IERC20(usdtToken).balanceOf(address(vault)));
    }

    /**
     * @notice Set a round as the last round (only callable by owner).
     * @param _roundId The round ID to mark as last.
     */
    function setLastRound(uint256 _roundId) external onlyOwner whenNotPaused {
        _validRoundId(_roundId);
        rounds[_roundId].isLastRound = true;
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
     * @notice Get all information of a specific round
     * @param roundId The round ID
     * @return Multiple round fields
     */
    function getRoundInfo(uint256 roundId)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint8, bool, bool)
    {
        return _getRoundInfo(roundId);
    }

    /**
     * @notice Get all information of the current round
     * @return Multiple round fields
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
     * @notice Get the current round's reward information
     * @return roundId Current round ID
     * @return totalPool Total pool amount
     * @return winnerRewardTotal Total reward allocated for winners
     * @return winnerReferralReward Total winner referral reward
     * @return status Current round status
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

        // Calculate total winner reward
        winnerRewardTotal = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        // Calculate winner referral reward
        winnerReferralReward = (totalPool * WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        return (currentRoundId, totalPool, winnerRewardTotal, winnerReferralReward, uint8(baseRound.status));
    }

    /**
     * @notice Get the number of bettors for a specific price
     * @param _roundId Round ID
     * @param _price Predicted price
     * @return count Number of bettors
     */
    function getPriceBettorCount(uint256 _roundId, uint256 _price) external view returns (uint256 count) {
        address[] memory bettors = roundBettors[_roundId];
        for (uint256 i = 0; i < bettors.length; i++) {
            if (userBetCounts[_roundId][bettors[i]][_price] > 0) {
                count++;
            }
        }
        return count;
    }

    /**
     * @notice Chainlink Automation check function
     * @dev Only returns true if the current round is in the correct state and time threshold is met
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
