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
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
/**
 * @title BitcoinOddEvenBettingPool
 * @notice Implements the logic for betting on the odd/even outcome of Bitcoin price digits sum.
 *      Funds are managed via an external Vault contract.
 *      Each bet must be a multiple of the minimum bet amount, and each unit is treated as an independent bet.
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
     */
    function initialize(
        address _owner,
        address _usdtToken,
        address _vault,
        uint256 _platformFeePercentage,
        uint256 _referralPercentage,
        uint256 _minBetAmount
    ) external initializer {
        require(_owner != address(0), "Invalid owner address");

        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();
        __CommonPool_init(_usdtToken, _vault, _minBetAmount, _referralPercentage);

        require(_platformFeePercentage <= 1000, "Fee too high"); // Max 10%
        require(_platformFeePercentage + _referralPercentage <= 1000, "Total fees too high");

        platformFeePercentage = _platformFeePercentage;
        roundDuration = 30 minutes; // Default round duration
        WINNER_PERCENTAGE = 9000; // 90% of the pool for winners
        // Start the first round
        _startNewRound();
    }

    /**
     * @dev Internal function to create a new betting round.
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
        uint256 endBettingTime = startTime + 5 minutes; // First 5minite for betting
        uint256 resultTime = endBettingTime + 20 minutes; // End of round for result
        uint256 settleTime = resultTime + 10 minutes; // 5 minutes for settlement

        Round storage round = rounds[currentRoundId];
        round.base.id = currentRoundId;
        round.base.startTime = startTime;
        round.base.endBettingTime = endBettingTime;
        round.base.resultTime = resultTime;
        round.base.settleTime = settleTime;
        round.base.status = RoundStatus.BETTING;

        emit RoundCreated(currentRoundId, startTime, endBettingTime, resultTime);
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
        require(round.base.status == RoundStatus.BETTING, "Round not in BETTING status");
        require(block.timestamp >= round.base.endBettingTime, "Too early to lock");
        round.base.status = RoundStatus.LOCKED;
        emit RoundStatusUpdated(_roundId, RoundStatus.LOCKED);
    }

    /**
     * @notice Place multiple bets on the odd/even outcome of Bitcoin price digits sum.
     * @dev The referrer address is only recorded on the user's first bet if it is not the zero address.
     *      If the user does not provide a referrer (zero address), no referrer is recorded.
     *      The user cannot refer themself.
     *      All subsequent bets will always use the initially recorded referrer, regardless of the input parameter.
     *      Each bet is treated as an independent unit with the minimum bet amount.
     *      All referral statistics and rewards are based on the first referrer only (if any).
     * @param _bets Array of Bet structures containing betCounts and betValue (0=ODD, 1=EVEN).
     * @param _referrer Referrer address (zero address if no referrer)
     */
    function placeBets(Bet[] calldata _bets, address _referrer) external override nonReentrant whenNotPaused {
        // Get the current round
        Round storage round = rounds[currentRoundId];
        // Validate round and betting conditions
        require(round.base.status == RoundStatus.BETTING, "Round is not in betting state");
        require(block.timestamp < round.base.endBettingTime, "Betting period has ended");
        require(_bets.length > 0, "No bets");
        // Validate referrer (cannot be self-referral)
        require(_referrer == address(0) || _referrer != msg.sender, "Cannot refer yourself");

        // Record the referrer only at the user's first bet and only if not zero address
        if (userReferrers[msg.sender] == address(0) && _referrer != address(0)) {
            userReferrers[msg.sender] = _referrer;
            userStats[_referrer].totalReferrals += 1;
        }
        // Use the recorded referrer for all operations
        address fixedReferrer = userReferrers[msg.sender];

        // Calculate total bet counts and total amount
        uint256 totalBetCounts = 0;
        uint256 totalAmount = 0;
        uint256 oddTotalCounts = 0;
        uint256 evenTotalCounts = 0;
        for (uint256 i = 0; i < _bets.length; i++) {
            require(_bets[i].betCounts > 0, "Bet count must be greater than 0");
            require(_bets[i].betValue == 0 || _bets[i].betValue == 1, "Invalid betValue");

            totalBetCounts += _bets[i].betCounts;
            // Update odd/even totals
            if (_bets[i].betValue == 0) {
                oddTotalCounts += _bets[i].betCounts;
            } else {
                evenTotalCounts += _bets[i].betCounts;
            }
        }
        // Calculate total amount
        totalAmount = totalBetCounts * minBetAmount;

        // Check if this is the user's first bet in the current round
        bool isFirstBet = (userBets[currentRoundId][msg.sender].length == 0);

        // Store user bets
        for (uint256 i = 0; i < _bets.length; i++) {
            userBets[currentRoundId][msg.sender].push(Bet({betCounts: _bets[i].betCounts, betValue: _bets[i].betValue}));
        }

        // Update pool totals
        round.oddTotalCounts += oddTotalCounts;
        round.evenTotalCounts += evenTotalCounts;

        // Add user to roundUsers if this is their first bet in the round
        if (isFirstBet) {
            roundUsers[currentRoundId].push(msg.sender);
        }

        // Update user statistics for bets
        userStats[msg.sender].totalBetCounts += totalBetCounts;

        // Emit bet events if there were bets of each type
        if (oddTotalCounts > 0) {
            emit BetPlaced(currentRoundId, msg.sender, BetType.ODD, oddTotalCounts, fixedReferrer);
        }
        if (evenTotalCounts > 0) {
            emit BetPlaced(currentRoundId, msg.sender, BetType.EVEN, evenTotalCounts, fixedReferrer);
        }

        // Transfer total USDT from user to vault
        vault.deposit(msg.sender, totalAmount);
    }

    /**
     * @notice Lock the current round, preventing further bets.
     * @dev Can be called by admin or automatically when endBettingTime is reached.
     */
    function lockRound() external onlyOwner {
        Round storage round = rounds[currentRoundId];
        require(round.base.status == RoundStatus.BETTING, "Round is not in betting state");

        round.base.status = RoundStatus.LOCKED;
        round.base.endBettingTime = block.timestamp;

        emit RoundLocked(currentRoundId, block.timestamp);
    }

    /**
     * @notice Submit the result for the current round based on Bitcoin price.
     * @dev This can only be done after the round is locked.
     * @param _roundId Round ID.
     * @param _bitcoinPrice Bitcoin price at result time
     */
    function submitRoundResult(uint256 _roundId, uint256 _bitcoinPrice) external onlyOwner {
        Round storage round = rounds[_roundId];
        require(
            round.base.status == RoundStatus.BETTING || round.base.status == RoundStatus.LOCKED, "Invalid round status"
        );
        require(block.timestamp >= round.base.resultTime, "Too early to submit result");
        // If round wasn't explicitly locked but endBettingTime passed
        if (round.base.status == RoundStatus.BETTING) {
            round.base.status = RoundStatus.LOCKED;
            round.base.endBettingTime = block.timestamp;
            emit RoundLocked(_roundId, block.timestamp);
        }

        // Calculate digit sum from Bitcoin price
        uint256 digitSum = _calculateDigitSum(_bitcoinPrice);
        // Determine if result is odd or even
        BetType result = digitSum % 2 == 0 ? BetType.ODD : BetType.EVEN;
        round.base.status = RoundStatus.RESULTED;
        round.result = result;
        round.base.resultBtcPrice = _bitcoinPrice;
        round.base.digitSum = digitSum;
        round.base.resultTime = block.timestamp;

        // Calculate winning totals
        if (result == BetType.ODD) {
            round.base.winnerTotalCounts = round.oddTotalCounts;
        } else {
            round.base.winnerTotalCounts = round.evenTotalCounts;
        }

        emit ResultSubmitted(_roundId, result, _bitcoinPrice, digitSum);

        // auto settle after receive the price.
        _settleRound(_roundId);
    }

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
        emit RoundResulted(_roundId, formattedPrice, round.base.winnerTotalCounts);
        emit PriceUpdateTriggered(_roundId, block.timestamp);

        // Call existing settle logic
        _settleRound(_roundId);
    }

    /**
     * @dev Internal utility: calculate the sum of all digits in a number.
     * @param number The number to calculate digit sum for
     * @return sum The sum of all digits
     */
    function _calculateDigitSum(uint256 number) internal pure returns (uint256 sum) {
        sum = 0;
        while (number > 0) {
            sum += number % 10;
            number /= 10;
        }
    }

    /**
     * @notice Settle the current round, distribute rewards, external use for owner.
     * @dev Rewards are credited to users' pendingRewards, not transferred directly.
     * @param _roundId The round to settle and record rewards for.
     */
    function settleRound(uint256 _roundId) external onlyOwner {
        _settleRound(_roundId);
    }

    /**
     * @notice Settle the current round, distribute rewards, internal use.
     * @dev Rewards are credited to users' pendingRewards, not transferred directly.
     * @param _roundId The round to settle and record rewards for.
     */
    function _settleRound(uint256 _roundId) internal {
        Round storage round = rounds[_roundId];
        require(round.base.status == RoundStatus.RESULTED, "Round result not submitted");

        round.base.status = RoundStatus.SETTLED;
        round.base.settleTime = block.timestamp;

        // Calculate and distribute rewards
        _distributeRewards(_roundId);

        emit RoundSettled(_roundId, round.oddTotalCounts + round.evenTotalCounts, totalPlatformFees);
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
        uint256 totalPool = (round.oddTotalCounts + round.evenTotalCounts) * minBetAmount;
        if (totalPool == 0) return;

        // 1. Calculate the total winner reward using WINNER_PERCENTAGE
        uint256 winnerReward = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        uint256 totalReferralReward = 0;
        address[] memory users = roundUsers[roundId];

        // 2. Distribute rewards to winners proportionally to their bet counts
        if (round.base.winnerTotalCounts > 0) {
            for (uint256 i = 0; i < users.length; i++) {
                Bet[] storage bets = userBets[roundId][users[i]];
                for (uint256 j = 0; j < bets.length; j++) {
                    if (bets[j].betValue == uint256(round.result)) {
                        // Calculate user's share of the winner reward
                        uint256 reward = (winnerReward * bets[j].betCounts) / round.base.winnerTotalCounts;
                        // console.log(
                        //     "winnerTotalCounts %s User %s reward: %s", round.base.winnerTotalCounts, users[i], reward
                        // );
                        if (reward > 0) {
                            userRewards[users[i]].pendingRewards += reward;
                            userRewards[users[i]].winnerReward += reward;
                            userStats[users[i]].totalWins += 1;

                            // unlock vault
                            vault.unlockBet(users[i], reward);
                        }
                    } else {
                        userStats[users[i]].totalLosses += 1;
                    }
                }
            }
        }
        // 3. Distribute referral rewards: referralBetPercentage of each user's total bet goes to their referrer
        for (uint256 i = 0; i < users.length; i++) {
            uint256 userTotalBet = 0;
            Bet[] storage bets = userBets[roundId][users[i]];
            for (uint256 j = 0; j < bets.length; j++) {
                userTotalBet += bets[j].betCounts;
            }
            address referrer = userReferrers[users[i]];
            if (referrer != address(0) && userTotalBet > 0) {
                // Calculate referral reward for the referrer using referralBetPercentage
                uint256 refReward = (userTotalBet * minBetAmount * referralBetPercentage) / PERCENTAGE_DENOMINATOR;
                userRewards[referrer].referralBetReward += refReward;
                userRewards[referrer].pendingRewards += refReward;
                //TODO
                totalReferralReward += refReward;
                // unlock vault
                vault.unlockBet(referrer, refReward);
            }
        }
        // 4. The remaining pool is collected as platform service fee
        uint256 platformFee = totalPool - winnerReward - totalReferralReward;
        if (platformFee > 0) {
            // unlock vault
            vault.unlockBet(owner(), platformFee);
            totalPlatformFees += platformFee;

            // console.log("totalPool %s totalPlatformFees %s", totalPool, totalPlatformFees);
        }
    }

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

        // Calculate total pool (odd + even bets)
        totalPool = round.oddTotalCounts + round.evenTotalCounts;

        // Calculate total winner reward (WINNER_PERCENTAGE% of the pool)
        winnerRewardTotal = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        // Calculate total referral reward
        referralRewardTotal = (totalPool * referralBetPercentage) / PERCENTAGE_DENOMINATOR;

        // Calculate potential reward per unit bet for each outcome
        oddPotentialReward = 0;
        evenPotentialReward = 0;

        // Only calculate potential rewards if there are bets
        if (totalPool > 0) {
            // If ODD wins, calculate reward per minBetAmount
            if (round.oddTotalCounts > 0) {
                oddPotentialReward = (winnerRewardTotal * minBetAmount) / round.oddTotalCounts;
            }

            // If EVEN wins, calculate reward per minBetAmount
            if (round.evenTotalCounts > 0) {
                evenPotentialReward = (winnerRewardTotal * minBetAmount) / round.evenTotalCounts;
            }
        }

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
     * @notice Returns detailed information about a round.
     * @param roundId The round ID.
     * @return id The round ID.
     * @return startTime The round's start timestamp.
     * @return endBettingTime The timestamp when betting locks.
     * @return resultTime The timestamp when result is submitted.
     * @return settleTime The timestamp when settlement is allowed.
     * @return status The current status of the round.
     * @return oddTotalCounts Total amount bet on odd.
     * @return evenTotalCounts Total amount bet on even.
     * @return result The result of the round (0 = ODD, 1 = EVEN).
     * @return bitcoinPrice The Bitcoin price at result time.
     * @return digitSum The digit sum of the Bitcoin price.
     */
    function getRoundInfo(uint256 roundId)
        external
        view
        override
        returns (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint256 settleTime,
            uint8 status,
            uint256 oddTotalCounts,
            uint256 evenTotalCounts,
            uint256 result,
            uint256 bitcoinPrice,
            uint256 digitSum
        )
    {
        Round storage round = rounds[roundId];
        return (
            round.base.id,
            round.base.startTime,
            round.base.endBettingTime,
            round.base.resultTime,
            round.base.settleTime,
            uint8(round.base.status),
            round.oddTotalCounts,
            round.evenTotalCounts,
            uint256(round.result),
            round.base.resultBtcPrice,
            round.base.digitSum
        );
    }

    /**
     * @notice Returns summary info for the current round.
     * @return id The round ID.
     * @return startTime The round's start timestamp.
     * @return endBettingTime The timestamp when betting locks.
     * @return resultTime The timestamp when result is submitted.
     * @return status The current status of the round.
     * @return oddTotalCounts Total amount bet on odd.
     * @return evenTotalCounts Total amount bet on even.
     */
    function getCurrentRound()
        external
        view
        override
        returns (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint8 status,
            uint256 oddTotalCounts,
            uint256 evenTotalCounts
        )
    {
        Round storage round = rounds[currentRoundId];

        return (
            round.base.id,
            round.base.startTime,
            round.base.endBettingTime,
            round.base.resultTime,
            uint8(round.base.status),
            round.oddTotalCounts,
            round.evenTotalCounts
        );
    }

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
