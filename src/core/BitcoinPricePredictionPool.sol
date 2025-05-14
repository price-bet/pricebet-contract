// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {IVault} from "../interfaces/IVault.sol";
import {IBitcoinPricePredictionPool} from "../interfaces/IBitcoinPricePredictionPool.sol";
import {BitcoinPricePredictionPoolStorage} from "../storage/BitcoinPricePredictionPoolStorage.sol";
import {CommonStorage} from "../storage/CommonStorage.sol";
import {CommonPool} from "./CommonPool.sol";
import {Errors} from "../libraries/Errors.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {AutomationCompatibleInterface} from "@chainlink/contracts/src/v0.8/automation/AutomationCompatible.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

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
    /// @notice Minimum time between price updates
    uint256 public constant PRICE_UPDATE_INTERVAL = 5 minutes;
    /// @notice Last price update timestamp
    uint256 public lastPriceUpdateTime;

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {}

    /**
     * @notice Extended initializer with Chainlink integration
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
        require(_owner != address(0), "Invalid owner address");
        require(_btcPriceFeed != address(0), "Invalid price feed address");

        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();
        __CommonPool_init(_usdtToken, _vault, _minBetAmount, 500);

        btcPriceFeed = AggregatorV3Interface(_btcPriceFeed);
        WINNER_PERCENTAGE = 7000;
        emit PoolInitialized(launchTimestamp);
        _startNewRound();
    }

    /**
     * @notice Internal function to lock a round
     * @dev Can only be called ONCE per round, and only if status is BETTING and time threshold is met.
     * @param _roundId The round to lock
     */
    function _lockRound(uint256 _roundId) internal override {
        Round storage round = rounds[_roundId];
        require(round.base.status == RoundStatus.BETTING, "Round not in BETTING status");
        require(block.timestamp >= round.base.endBettingTime, "Too early to lock");
        round.base.status = RoundStatus.LOCKED;
        emit RoundStatusUpdated(_roundId, RoundStatus.LOCKED);
    }

    /**
     * @notice Internal function to submit price from Chainlink oracle and then settle
     * @dev Can only be called ONCE per round, and only if status is LOCKED and time threshold is met.
     * @param _roundId The round to submit price for
     */
    function _revealAndSettle(uint256 _roundId) internal override {
        Round storage round = rounds[_roundId];
        require(round.base.status == RoundStatus.LOCKED, "Round not in LOCKED status");
        require(block.timestamp >= round.base.resultTime, "Too early for price submission");
        // Get latest price from Chainlink
        (, int256 price,, uint256 updatedAt,) = btcPriceFeed.latestRoundData();
        // Validate price data
        require(price > 0, "Invalid price");
        require(updatedAt >= block.timestamp - 3600, "Stale price");
        // NOTE: answeredInRound check is not strictly necessary for most price feeds
        // Convert price to contract format (multiplied by 100)
        uint256 formattedPrice = uint256(price) * 100;
        // Submit the price
        round.base.resultBtcPrice = formattedPrice;
        round.base.status = RoundStatus.RESULTED;
        // Process winners
        address[] memory winners = priceToUsers[_roundId][formattedPrice];
        round.base.winnerTotalCounts = winners.length;
        // Handle closest prediction for last round if needed
        if (round.isLastRound && round.isClosestMode) {
            findClosestPrediction(_roundId, formattedPrice);
        }
        emit RoundResulted(_roundId, formattedPrice, round.base.winnerTotalCounts);
        emit PriceUpdateTriggered(_roundId, block.timestamp);

        // Call existing settle logic
        _settleRound(_roundId);
    }

    /**
     * @notice Get latest BTC price from Chainlink oracle
     * @return price Latest BTC price
     * @return timestamp Timestamp of the price
     */
    function getLatestBTCPrice() external view returns (uint256 price, uint256 timestamp) {
        (, int256 answer,, uint256 updatedAt,) = btcPriceFeed.latestRoundData();
        require(block.timestamp >= updatedAt, "oracle time in future");
        if (answer <= 0) revert Errors.InvalidPriceFeed();
        if (block.timestamp > updatedAt + 3600) {
            revert Errors.StalePrice();
        }
        return (uint256(answer), updatedAt);
    }

    /**
     * @notice Start a new prediction round, only owner or contract can start
     * @dev Only allowed if previous round is SETTLED or expired.
     */
    function startNewRound() external onlyOwner {
        _startNewRound();
    }

    /**
     * @notice Start a new prediction round for internal use
     * @dev Ensures previous round is finished (either SETTLED or expired).
     */
    function _startNewRound() internal override {
        // If not the first round, ensure the previous round has ended
        if (currentRoundId > 0) {
            Round storage lastRound = rounds[currentRoundId];
            require(
                lastRound.base.status == RoundStatus.SETTLED || block.timestamp > lastRound.base.settleTime,
                "Previous round not finished"
            );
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
                digitSum: 2,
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

        emit RoundStarted(currentRoundId, startTime, endBettingTime, resultTime);
    }

    /**
     * @notice Batch place bets in the current round. Each bet has its betCounts and betValue.
     *         All USDT is deposited to the vault, not held by this contract.
     * @param _bets Array of Bet structures containing betCounts and betValue.
     * @param _referrer Referrer address (zero address if no referrer).
     */
    function placeBets(Bet[] calldata _bets, address _referrer) external override nonReentrant whenNotPaused {
        // Get the current round
        Round storage round = rounds[currentRoundId];

        // Validate round and betting conditions
        require(block.timestamp >= round.base.startTime, "Betting not started");
        require(block.timestamp <= round.base.endBettingTime, "Betting period ended");
        require(round.base.status == RoundStatus.BETTING, "Round not in betting status");
        require(_bets.length > 0, "No bets");
        require(_bets.length <= maxBetsPerRound, "Exceeds max bets per tx");

        // Validate referrer (cannot be self-referral)
        if (_referrer != address(0)) {
            require(_referrer != msg.sender, "Cannot refer yourself");
        }

        // Calculate total bet counts and total amount
        uint256 totalBetCounts = 0;
        uint256 totalAmount = 0;
        for (uint256 i = 0; i < _bets.length; i++) {
            require(_bets[i].betCounts > 0, "Bet count must be greater than 0");
            totalBetCounts += _bets[i].betCounts;
        }
        // Check if total bet count exceeds max bets per transaction
        require(totalBetCounts <= maxBetsPerRound, "Total bet count exceeds max bets per tx");

        // Calculate total amount (betCounts * minBetAmount)
        totalAmount = totalBetCounts * minBetAmount;
        // Use original logic for USDT transfer and vault deposit
        vault.deposit(msg.sender, totalAmount);

        // Handle referrer logic - record referrer if this is the user's first bet
        address referrer = _referrer;
        if (userReferrers[msg.sender] == address(0) && referrer != address(0)) {
            userReferrers[msg.sender] = referrer;
            userStats[referrer].totalReferrals += 1;
        } else if (userReferrers[msg.sender] != address(0)) {
            // Use the existing referrer if one is already registered
            referrer = userReferrers[msg.sender];
        }

        // Update user statistics for bets
        userStats[msg.sender].totalBetCounts += totalBetCounts;
        // Add bettor to round bettors list if not already added
        bool isBettorAdded = false;
        for (uint256 i = 0; i < roundBettors[currentRoundId].length; i++) {
            if (roundBettors[currentRoundId][i] == msg.sender) {
                isBettorAdded = true;
                break;
            }
        }
        if (!isBettorAdded) {
            roundBettors[currentRoundId].push(msg.sender);
        }
        // Create and store individual bets
        for (uint256 i = 0; i < _bets.length; i++) {
            // Add the bet to the user's bets for this round
            userBets[currentRoundId][msg.sender].push(Bet({betCounts: _bets[i].betCounts, betValue: _bets[i].betValue}));
            // Map the predicted price to the user (add multiple times based on betCounts)
            for (uint256 j = 0; j < _bets[i].betCounts; j++) {
                priceToUsers[currentRoundId][_bets[i].betValue].push(msg.sender);
            }
            // Emit bet placed event
            emit BetPlaced(
                currentRoundId,
                msg.sender,
                _bets[i].betCounts * minBetAmount, // Total amount for this predicted price
                _bets[i].betValue,
                referrer
            );
        }
        // Update round statistics
        round.base.totalBetCounts += totalBetCounts;
    }

    /**
     * @notice Submit the round result (only callable by owner).
     * @dev Only allowed if round is in BETTING or LOCKED status and resultTime has passed.
     * @param _roundId Round ID.
     * @param _resultPrice Result price (integer multiplied by 100).
     */
    function submitRoundResult(uint256 _roundId, uint256 _resultPrice) external onlyOwner whenNotPaused {
        Round storage round = rounds[_roundId];

        require(
            round.base.status == RoundStatus.BETTING || round.base.status == RoundStatus.LOCKED, "Invalid round status"
        );
        require(block.timestamp >= round.base.resultTime, "Too early to submit result");
        require(_resultPrice > 0, "Invalid result price");

        round.base.resultBtcPrice = _resultPrice;
        round.base.resultTime = block.timestamp;
        round.base.status = RoundStatus.RESULTED;

        address[] memory winners = priceToUsers[_roundId][_resultPrice];
        round.base.winnerTotalCounts = winners.length;

        if (round.isLastRound && round.isClosestMode) {
            findClosestPrediction(_roundId, _resultPrice);
        }

        emit RoundResulted(_roundId, _resultPrice, round.base.winnerTotalCounts);

        // Settle the round and distribute rewards
        _settleRound(_roundId);
    }

    /**
     * @notice Find the closest prediction (for the last round).
     * @param _roundId Round ID.
     * @param _resultPrice Result price.
     */
    function findClosestPrediction(uint256 _roundId, uint256 _resultPrice) internal {
        uint256 closestDiff = type(uint256).max;
        uint256 betValue = 0;

        address[] memory bettors = roundBettors[_roundId];
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            Bet[] storage _userBets = userBets[_roundId][bettor];
            for (uint256 j = 0; j < _userBets.length; j++) {
                uint256 userPredictedPrice = _userBets[j].betValue;
                uint256 diff = userPredictedPrice > _resultPrice
                    ? userPredictedPrice - _resultPrice
                    : _resultPrice - userPredictedPrice;
                if (diff < closestDiff) {
                    closestDiff = diff;
                    betValue = userPredictedPrice;
                }
            }
        }
        closestPriceDiff[_roundId] = closestDiff;
        closestPrice[_roundId] = betValue;
    }

    /**
     * @notice Settle and distribute rewards for a round according to Pool 1 scheme.
     *         All rewards are unlocked in the Vault via unlockBet. external
     *         Platform fee is recorded and can be rolled over to the next round as the base pool.
     * @param _roundId The round to settle and record rewards for.
     */
    function settleRound(uint256 _roundId) external onlyOwner nonReentrant {
        _settleRound(_roundId);
    }

    /**
     * @notice Settle and distribute rewards for a round according to Pool 1 scheme.
     *         All rewards are unlocked in the Vault via unlockBet. internal use
     *         Platform fee is recorded and can be rolled over to the next round as the base pool.
     * @dev Can only be called ONCE per round, and only if status is RESULTED.
     * @param _roundId The round to settle and record rewards for.
     */
    function _settleRound(uint256 _roundId) internal {
        Round storage round = rounds[_roundId];

        require(round.base.status == RoundStatus.RESULTED, "Round not in RESULTED status");
        require(round.base.totalBetCounts > 0, "No bets to settle");

        uint256 pool = currentInitialPoolAmount + round.base.totalBetCounts * minBetAmount;

        // Get actual vault balance for verification
        // uint256 actualVaultBalance = IERC20(usdtToken).balanceOf(address(vault));
        // Log values for debugging
        // console.log("Round ID:", _roundId);
        // console.log("Theoretical Pool Amount:", pool);
        // console.log("Actual Vault Balance:", actualVaultBalance);

        // Get winners who predicted the exact price
        address[] memory winners = priceToUsers[_roundId][round.base.resultBtcPrice];
        uint256 winnerCount = winners.length;
        require(winnerCount > 0, "No winners to distribute");

        // Ensure total distribution doesn't exceed 100%
        uint256 totalPercentage = (WINNER_PERCENTAGE + WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        require(totalPercentage <= 100, "Distribution percentages exceed 100%");
        // Calculate and distribute winner rewards (using WINNER_PERCENTAGE)
        uint256 winnerTotalReward = (pool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        uint256 winnerRewardEach = winnerTotalReward / winnerCount;
        for (uint256 i = 0; i < winnerCount; i++) {
            userRewards[winners[i]].pendingRewards += winnerRewardEach;
            userRewards[winners[i]].winnerReward += winnerRewardEach;
            vault.unlockBet(winners[i], winnerRewardEach);
            // Update user statistics for wins
            userStats[winners[i]].totalWins += 1;
            emit RewardBooked(_roundId, winners[i], winnerRewardEach, "Winner");
        }

        // Process winner referrers (5% of pool)
        uint256 totalWinnerRefReward = 0;
        address[] memory winnerReferrers = new address[](winnerCount);
        // First, identify all winner referrers
        for (uint256 i = 0; i < winnerCount; i++) {
            address winner = winners[i];
            Bet[] storage _userBets = userBets[_roundId][winner];
            address referrer = address(0);
            // Find the referrer for the winning bet
            for (uint256 j = 0; j < _userBets.length; j++) {
                if (_userBets[j].betValue == round.base.resultBtcPrice) {
                    referrer = userReferrers[winner];
                    break;
                }
            }
            winnerReferrers[i] = referrer;
        }
        // Then, distribute rewards to unique winner referrers
        for (uint256 i = 0; i < winnerCount; i++) {
            address referrer = winnerReferrers[i];
            if (referrer != address(0)) {
                // Check if this referrer has already been paid
                bool alreadyPaid = false;
                for (uint256 j = 0; j < i; j++) {
                    if (winnerReferrers[j] == referrer) {
                        alreadyPaid = true;
                        break;
                    }
                }
                if (!alreadyPaid) {
                    // Calculate winner referral reward (5% of pool)
                    uint256 refReward = (pool * WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
                    userRewards[referrer].pendingRewards += refReward;
                    userRewards[referrer].winnerReferralReward += refReward;
                    vault.unlockBet(referrer, refReward);
                    totalWinnerRefReward += refReward;
                    emit RewardBooked(_roundId, referrer, refReward, "WinnerReferral");
                }
            }
        }

        // Process bet referral rewards (5% of each referred bet amount)
        address[] memory refAddrList = new address[](round.base.totalBetCounts);
        uint256[] memory refBetSum = new uint256[](round.base.totalBetCounts);
        uint256 uniqueRefCount = 0;
        address[] memory bettors = roundBettors[_roundId];
        // First, calculate total bet amount for each referrer
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            Bet[] storage _userBets = userBets[_roundId][bettor];
            for (uint256 j = 0; j < _userBets.length; j++) {
                address ref = userReferrers[bettor];
                uint256 amt = _userBets[j].betCounts * minBetAmount;
                if (ref != address(0)) {
                    bool found = false;
                    for (uint256 k = 0; k < uniqueRefCount; k++) {
                        if (refAddrList[k] == ref) {
                            refBetSum[k] += amt;
                            found = true;
                            break;
                        }
                    }
                    if (!found) {
                        refAddrList[uniqueRefCount] = ref;
                        refBetSum[uniqueRefCount] = amt;
                        uniqueRefCount++;
                    }
                }
            }
        }

        // Then, distribute bet referral rewards (5% of referred bet amounts)
        uint256 totalReferralRewards = 0;
        for (uint256 i = 0; i < uniqueRefCount; i++) {
            uint256 refReward = (refBetSum[i] * referralBetPercentage) / PERCENTAGE_DENOMINATOR;
            if (refReward > 0) {
                userRewards[refAddrList[i]].pendingRewards += refReward;
                userRewards[refAddrList[i]].referralBetReward += refReward;
                vault.unlockBet(refAddrList[i], refReward);
                totalReferralRewards += refReward;
                emit RewardBooked(_roundId, refAddrList[i], refReward, "ReferralBet");
            }
        }
        // Calculate remaining amount as platform fee
        uint256 distributed = winnerTotalReward + totalWinnerRefReward + totalReferralRewards;
        if (pool > distributed) {
            uint256 fee = pool - distributed;
            // If you want to roll over the platform fee to the next round's pool,
            // assign it to your rollover variable here (e.g., currentInitialPoolAmount = fee;).
            currentInitialPoolAmount = fee;
        }
        // Update losses for non-winners
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            bool isWinner = false;
            for (uint256 j = 0; j < winnerCount; j++) {
                if (winners[j] == bettor) {
                    isWinner = true;
                    break;
                }
            }
            if (!isWinner) {
                Bet[] storage _userBets = userBets[_roundId][bettor];
                userStats[bettor].totalLosses += _userBets.length;
            }
        }

        if (round.isLastRound) {
            // Platform fee is unlocked to owner, and also recorded for accounting
            vault.unlockBet(owner(), currentInitialPoolAmount);
            totalPlatformFees = currentInitialPoolAmount;
            console.log("Total %s , Cur %s ", totalPlatformFees, currentInitialPoolAmount);
        }

        round.base.status = RoundStatus.SETTLED;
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

    ///inheritdoc IBitcoinPricePredictionPool
    /// @notice Get all information of a specific round
    function getRoundInfo(uint256 roundId)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint8, bool, bool)
    {
        return _getRoundInfo(roundId);
    }

    function getCurrentRoundInfo()
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint8, bool, bool)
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
            uint256 digitSum,
            uint256 totalBetCounts,
            uint256 winnerTotalCounts,
            uint8 status,
            bool isLastRound,
            bool isClosestMode
        )
    {
        Round storage round = rounds[roundId];
        BaseRound storage base = round.base;
        return (
            base.id,
            base.startTime,
            base.endBettingTime,
            base.resultTime,
            base.settleTime,
            base.resultBtcPrice,
            base.digitSum,
            base.totalBetCounts,
            base.winnerTotalCounts,
            uint8(base.status),
            round.isLastRound,
            round.isClosestMode
        );
    }

    /**
     * @notice Get the current round's reward information
     * @return roundId Current round ID
     * @return totalPool Total pool amount (initial pool + current round bets)
     * @return winnerRewardTotal Total reward allocated for winners (if any)
     * @return winnerReferralReward Estimated reward per winning bet (if winners exist)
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
        Round storage round = rounds[currentRoundId];

        // Calculate total pool (initial pool + current round bets)
        totalPool = currentInitialPoolAmount + round.base.totalBetCounts * minBetAmount;

        // Calculate total winner reward (WINNER_PERCENTAGE% of the pool)
        winnerRewardTotal = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        // Calculate winner referral reward
        winnerReferralReward = (totalPool * WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        return (currentRoundId, totalPool, winnerRewardTotal, winnerReferralReward, uint8(round.base.status));
    }

    /**
     * @notice Get the number of bettors for a specific price.
     * @param _roundId Round ID.
     * @param _price Predicted price.
     * @return Number of bettors.
     */
    function getPriceBettorCount(uint256 _roundId, uint256 _price) external view returns (uint256) {
        return priceToUsers[_roundId][_price].length;
    }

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
        returns (bool upkeepNeeded, bytes memory performData)
    {
        Round storage round = rounds[currentRoundId];
        if (round.base.status == RoundStatus.BETTING && block.timestamp >= round.base.endBettingTime) {
            return (true, abi.encode(uint8(Action.LOCK), currentRoundId));
        }
        if (round.base.status == RoundStatus.LOCKED && block.timestamp >= round.base.resultTime) {
            return (true, abi.encode(uint8(Action.REVEAL_SETTLE), currentRoundId));
        }
        if (round.base.status == RoundStatus.SETTLED && block.timestamp >= round.base.settleTime) {
            return (true, abi.encode(uint8(Action.START_NEXT), currentRoundId));
        }
        return (false, "");
    }

    /**
     * @notice Chainlink Automation perform function
     * @dev Ensures each operation is only executed once for a given round and state.
     *      If performUpkeep is called multiple times, subsequent calls will revert due to status checks.
     * @param performData Encoded action data
     */
    function performUpkeep(bytes calldata performData) external override {
        (uint8 action, uint256 roundId) = abi.decode(performData, (uint8, uint256));
        emit AutomationCheckPerformed(roundId, block.timestamp, action);
        require(roundId == currentRoundId, "Invalid roundId");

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
}
