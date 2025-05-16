// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// import {console} from "forge-std/console.sol";
import {CommonStorage} from "../storage/CommonStorage.sol";
import {BitcoinOddEvenBettingPoolStorage} from "../storage/BitcoinOddEvenBettingPoolStorage.sol";
import {IBitcoinOddEvenBettingPool} from "../interfaces/IBitcoinOddEvenBettingPool.sol";
import {IVault} from "../interfaces/IVault.sol";
import {CommonPool} from "./CommonPool.sol";
import {Errors} from "../libraries/Errors.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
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
     */
    function initialize(
        address _owner,
        address _usdtToken,
        address _vault,
        uint256 _platformFeePercentage,
        uint256 _referralPercentage,
        uint256 _minBetAmount,
        address _btcPriceFeed
    ) external initializer {
        require(_owner != address(0), "Invalid owner address");

        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();
        __CommonPool_init(_usdtToken, _vault, _minBetAmount, _referralPercentage, _btcPriceFeed);

        require(_platformFeePercentage <= 1000, "Fee too high"); // Max 10%
        require(_platformFeePercentage + _referralPercentage <= 1000, "Total fees too high");

        platformFeePercentage = _platformFeePercentage;
        roundDuration = 30 minutes; // Default round duration
        WINNER_PERCENTAGE = 9000; // 90% of the pool for winners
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

        uint256 startTime = block.timestamp;
        uint256 endBettingTime = startTime + 5 minutes;
        uint256 resultTime = endBettingTime + 20 minutes;
        uint256 settleTime = resultTime + 5 minutes;

        Round storage round = rounds[currentRoundId];
        round.base.id = currentRoundId;
        round.base.startTime = startTime;
        round.base.endBettingTime = endBettingTime;
        round.base.resultTime = resultTime;
        round.base.settleTime = settleTime;
        round.base.status = RoundStatus.BETTING;

        emit RoundCreated(currentRoundId, startTime, endBettingTime, resultTime, settleTime);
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
        Round storage round = rounds[_roundId];
        _checkRoundCanLock(round.base);
        round.base.status = RoundStatus.LOCKED;
        emit RoundStatusUpdated(_roundId, RoundStatus.LOCKED);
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

        uint256 oddTotalCounts;
        uint256 evenTotalCounts;
        uint256 totalBetCounts;
        Bet[] storage userBetList = userBets[currentRoundId][msg.sender];

        // Efficiently accumulate bet counts and store user bets
        unchecked {
            for (uint256 i = 0; i < _bets.length; ++i) {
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
        // Register user in roundBettors if first bet this round
        if (!isBettorInRound[currentRoundId][msg.sender]) {
            roundBettors[currentRoundId].push(msg.sender);
            isBettorInRound[currentRoundId][msg.sender] = true;
        }
        _updateUserStatsAndRoundBettors(currentRoundId, msg.sender, totalBetCounts);

        emit BetPlaced(currentRoundId, msg.sender, evenTotalCounts, oddTotalCounts, fixedReferrer, block.timestamp);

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
        _processRoundResult(_roundId, _bitcoinPrice, false);
    }

    /**
     * @dev Internal function to fetch price from Chainlink and settle the round.
     *      Only callable after round is locked and result time is reached.
     * @param _roundId Round ID.
     */
    function _revealAndSettle(uint256 _roundId) internal override {
        (, int256 price,, uint256 updatedAt,) = btcPriceFeed.latestRoundData();
        _checkPriceFeed(price, updatedAt);
        // NOTE: answeredInRound check is not strictly necessary for most price feeds
        // Convert price to contract format (multiplied by 100)
        uint256 formattedPrice = uint256(price) * 100;
        _processRoundResult(_roundId, formattedPrice, true);
    }

    /**
     * @notice Processes the round result and triggers settlement.
     * @dev Calculates the result based on the digit sum parity of the provided BTC price,
     *      updates round status, emits relevant events, and initiates settlement.
     * @param _roundId The unique identifier for the round.
     * @param btcPrice The Bitcoin price used for result calculation.
     * @param isChainlink Indicates if the result is sourced from Chainlink.
     */
    function _processRoundResult(uint256 _roundId, uint256 btcPrice, bool isChainlink) private {
        Round storage round = rounds[_roundId];
        _checkRoundRevealable(round.base);

        // Cache commonly used fields to reduce repeated SLOAD.
        uint256 oddTotalCounts = round.oddTotalCounts;
        uint256 totalBetCounts = round.base.totalBetCounts;
        BetType result = _getBetResultByDigitSum(btcPrice);
        uint256 winnerTotalCounts = (result == BetType.ODD) ? oddTotalCounts : (totalBetCounts - oddTotalCounts);

        // Update round data
        round.base.status = RoundStatus.RESULTED;
        round.result = result;
        round.base.resultBtcPrice = btcPrice;
        round.base.resultTime = block.timestamp;
        round.base.winnerTotalCounts = winnerTotalCounts;

        // Emit events
        if (isChainlink) {
            emit RoundResulted(_roundId, btcPrice, round.base.winnerTotalCounts);
            emit PriceUpdateTriggered(_roundId, block.timestamp);
        } else {
            emit ResultSubmitted(_roundId, result, btcPrice);
        }

        // Settle round (ensure _settleRound is safe and reentrancy-guarded if needed)
        _settleRound(_roundId);
    }

    /**
     * @notice Determines the result (EVEN or ODD) based on the digit sum of the given number.
     * @dev Calculates the sum of all digits in the input number, then returns BetType.EVEN if the sum is even, otherwise BetType.ODD.
     * @param number The number to process (e.g., BTC price).
     * @return result The BetType (EVEN or ODD) determined by the digit sum parity.
     */
    function _getBetResultByDigitSum(uint256 number) internal pure returns (BetType result) {
        uint256 sum = 0;
        while (number > 0) {
            sum += number % 10;
            number /= 10;
        }
        result = (sum % 2 == 0) ? BetType.EVEN : BetType.ODD;
    }

    /**
     * @notice Settle a round and distribute rewards. Only callable by owner.
     * @param _roundId The round to settle.
     */
    function settleRound(uint256 _roundId) external onlyOwner {
        _settleRound(_roundId);
    }

    /**
     * @dev Internal function to settle a round and distribute rewards.
     * @param _roundId The round to settle.
     */
    function _settleRound(uint256 _roundId) internal {
        Round storage round = rounds[_roundId];
        _revertIfNotResulted(round.base);
        round.base.status = RoundStatus.SETTLED;
        round.base.settleTime = block.timestamp;

        // Calculate and distribute rewards
        _distributeRewards(_roundId);

        emit RoundSettled(_roundId, round.base.totalBetCounts, totalPlatformFees);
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
        Round storage round = rounds[roundId];
        // Cache commonly used values to memory to reduce storage reads
        uint256 totalBetCounts = round.base.totalBetCounts;
        uint256 minBet = minBetAmount;
        uint256 totalPool = totalBetCounts * minBet;
        if (totalPool == 0) return;

        uint256 winnerTotalCounts = round.base.winnerTotalCounts;
        uint256 winnerReward = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        uint256 totalReferralReward = 0;
        address[] memory users = roundBettors[roundId];

        uint8 resultValue = uint8(round.result);
        // 1. Distribute rewards to winners proportionally to their bet counts
        if (winnerTotalCounts > 0) {
            for (uint256 i = 0; i < users.length; ++i) {
                address user = users[i];
                uint256 userWinBetCounts = userBetCounts[roundId][user][resultValue];
                uint256 userLossBetCounts = userBetCounts[roundId][user][1 - resultValue];
                UserRewards storage reward = userRewards[user];
                UserStats storage stats = userStats[user];

                // Distribute winner reward if applicable
                if (userWinBetCounts > 0) {
                    uint256 rewardAmount = (winnerReward * userWinBetCounts) / winnerTotalCounts;
                    if (rewardAmount > 0) {
                        reward.pendingRewards += rewardAmount;
                        reward.winnerReward += rewardAmount;
                        stats.totalWins += 1;

                        vault.unlockBet(user, rewardAmount);
                    }
                }
                // Accumulate loss stats only once per user for all losing bets
                if (userLossBetCounts > 0) {
                    stats.totalLosses += userLossBetCounts;
                }
            }
        } else {
            // If there are no winners, count all bets as losses
            for (uint256 i = 0; i < users.length; ++i) {
                address user = users[i];
                uint256 totalLoss = userBetCounts[roundId][user][0] + userBetCounts[roundId][user][1];
                UserStats storage stats = userStats[user];
                if (totalLoss > 0) {
                    stats.totalLosses += totalLoss;
                }
            }
        }
        // 2. Distribute referral rewards: referralBetPercentage of each user's total bet goes to their referrer
        for (uint256 i = 0; i < users.length; ++i) {
            address user = users[i];
            uint256 userTotalBet = userBetCounts[roundId][user][0] + userBetCounts[roundId][user][1];
            address referrer = userReferrers[user];
            if (referrer != address(0) && userTotalBet > 0) {
                uint256 refReward = (userTotalBet * minBet * referralBetPercentage) / PERCENTAGE_DENOMINATOR;
                if (refReward > 0) {
                    UserRewards storage refRewardStruct = userRewards[referrer];
                    refRewardStruct.referralBetReward += refReward;
                    refRewardStruct.pendingRewards += refReward;
                    totalReferralReward += refReward;
                    vault.unlockBet(referrer, refReward);
                }
            }
        }
        // 3. The remaining pool is collected as platform service fee
        uint256 platformFee = totalPool - winnerReward - totalReferralReward;
        if (platformFee > 0) {
            vault.unlockBet(owner(), platformFee);
            totalPlatformFees += platformFee;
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
        Round storage round = rounds[currentRoundId];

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
        Round storage round = rounds[_roundId];
        BaseRound storage base = round.base;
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
     * @notice Set the referral reward percentage.
     * @param _referralPercentage New referral percentage (basis points, 10000 = 100%).
     */
    function setReferralPercentage(uint256 _referralPercentage) external onlyOwner {
        require(_referralPercentage <= 1000, "Referral percentage too high");
        require(platformFeePercentage + _referralPercentage <= 1000, "Total fees too high");
        uint256 oldPercentage = referralBetPercentage;
        referralBetPercentage = _referralPercentage;
        emit ReferralPercentageUpdated(oldPercentage, _referralPercentage);
    }

    /**
     * @notice Set the round duration.
     * @param _roundDuration New round duration in seconds.
     */
    function setRoundDuration(uint256 _roundDuration) external onlyOwner {
        require(_roundDuration >= 10 minutes, "Duration too short");
        require(_roundDuration <= 24 hours, "Duration too long");
        uint256 oldDuration = roundDuration;
        roundDuration = _roundDuration;
        emit RoundDurationUpdated(oldDuration, _roundDuration);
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
