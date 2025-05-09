// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {console} from "forge-std/console.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import "../storage/CommonStorage.sol";
import "../storage/BitcoinOddEvenBettingPoolStorage.sol";
import "../interfaces/IBitcoinOddEvenBettingPool.sol";
import {IVault} from "../interfaces/IVault.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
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
    CommonStorage,
    BitcoinOddEvenBettingPoolStorage,
    IBitcoinOddEvenBettingPool
{
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {}

    /**
     * @dev Modifier to restrict function access to admins only.
     */
    modifier onlyAdmin() {
        require(owner() == _msgSender() || admins[_msgSender()], "Caller is not admin");
        _;
    }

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
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        require(_usdtToken != address(0), "Invalid USDT token address");
        require(_vault != address(0), "Invalid vault address");
        require(_platformFeePercentage <= 1000, "Fee too high"); // Max 10%
        require(_referralPercentage <= 1000, "Referral percentage too high"); // Max 10%
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");
        require(_owner != address(0), "Invalid owner address");
        require(_platformFeePercentage + _referralPercentage <= 1000, "Total fees too high");

        usdtToken = IERC20(_usdtToken);
        oddEvenVault = IVault(_vault);
        platformFeePercentage = _platformFeePercentage;
        referralBetPercentage = _referralPercentage;
        minBetAmount = _minBetAmount;
        roundDuration = 5 minutes; // Default round duration

        // Start the first round
        _startNewRound();
    }

    /**
     * @dev Internal function to create a new betting round.
     */
    function _startNewRound() internal {
        // Only the owner or the contract itself can start a new round
        if (msg.sender != owner() && msg.sender != address(this)) {
            revert("Not authorized");
        }

        // If not the first round, ensure the previous round has ended
        if (currentRoundId > 0) {
            Round storage lastRound = rounds[currentRoundId];
            require(
                lastRound.status == RoundStatus.SETTLED || block.timestamp > lastRound.settleTime,
                "Previous round not finished"
            );
        }

        currentRoundId++;

        uint256 startTime = block.timestamp;
        uint256 lockTime = startTime + (roundDuration / 2); // First half for betting
        uint256 resultTime = startTime + roundDuration; // End of round for result
        uint256 settleTime = resultTime + 5 minutes; // 5 minutes for settlement

        Round storage round = rounds[currentRoundId];
        round.id = currentRoundId;
        round.startTime = startTime;
        round.lockTime = lockTime;
        round.resultTime = resultTime;
        round.settleTime = settleTime;
        round.status = RoundStatus.BETTING;

        emit RoundCreated(currentRoundId, startTime, lockTime, resultTime);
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
        require(round.status == RoundStatus.BETTING, "Round is not in betting state");
        require(block.timestamp < round.lockTime, "Betting period has ended");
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
        oddEvenVault.deposit(msg.sender, totalAmount);
    }

    /**
     * @notice Lock the current round, preventing further bets.
     * @dev Can be called by admin or automatically when lockTime is reached.
     */
    function lockRound() external onlyAdmin {
        Round storage round = rounds[currentRoundId];
        require(round.status == RoundStatus.BETTING, "Round is not in betting state");

        round.status = RoundStatus.LOCKED;
        round.lockTime = block.timestamp;

        emit RoundLocked(currentRoundId, block.timestamp);
    }

    /**
     * @notice Submit the result for the current round based on Bitcoin price.
     * @dev This can only be done after the round is locked.
     * @param _roundId Round ID.
     * @param _bitcoinPrice Bitcoin price at result time
     */
    function submitRoundResult(uint256 _roundId, uint256 _bitcoinPrice) external onlyAdmin {
        Round storage round = rounds[_roundId];
        require(
            round.status == RoundStatus.LOCKED
                || (round.status == RoundStatus.BETTING && block.timestamp >= round.lockTime),
            "Round not ready for result"
        );
        // If round wasn't explicitly locked but lockTime passed
        if (round.status == RoundStatus.BETTING) {
            round.status = RoundStatus.LOCKED;
            round.lockTime = block.timestamp;
            emit RoundLocked(_roundId, block.timestamp);
        }

        // Calculate digit sum from Bitcoin price
        uint256 digitSum = _calculateDigitSum(_bitcoinPrice);
        // Determine if result is odd or even
        BetType result = digitSum % 2 == 0 ? BetType.ODD : BetType.EVEN;
        round.status = RoundStatus.RESULTED;
        round.result = result;
        round.bitcoinPrice = _bitcoinPrice;
        round.digitSum = digitSum;
        round.resultTime = block.timestamp;

        // Calculate winning totals
        if (result == BetType.ODD) {
            round.winnerTotalCounts = round.oddTotalCounts;
        } else {
            round.winnerTotalCounts = round.evenTotalCounts;
        }

        emit ResultSubmitted(_roundId, result, _bitcoinPrice, digitSum);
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
     * @notice Settle the current round, distribute rewards, and create a new round.
     * @dev Rewards are credited to users' pendingRewards, not transferred directly.
     * @param _roundId The round to settle and record rewards for.
     */
    function settleRound(uint256 _roundId) external onlyAdmin {
        Round storage round = rounds[_roundId];
        require(round.status == RoundStatus.RESULTED, "Round result not submitted");
        require(block.timestamp >= round.settleTime, "Too early to settle round");

        round.status = RoundStatus.SETTLED;
        //TODO
        // round.settleTime = block.timestamp;

        // Calculate and distribute rewards
        _distributeRewards(_roundId);

        emit RoundSettled(_roundId, round.oddTotalCounts + round.evenTotalCounts, totalPlatformFees);

        if (_roundId == currentRoundId && block.timestamp >= round.settleTime) {
            _startNewRound();
        }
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

        // 1. Calculate the total winner reward using getWinnerPercentage()
        uint256 winnerReward = (totalPool * getWinnerPercentage()) / PERCENTAGE_DENOMINATOR;
        uint256 totalReferralReward = 0;
        address[] memory users = roundUsers[roundId];

        // 2. Distribute rewards to winners proportionally to their bet counts
        if (round.winnerTotalCounts > 0) {
            for (uint256 i = 0; i < users.length; i++) {
                Bet[] storage bets = userBets[roundId][users[i]];
                for (uint256 j = 0; j < bets.length; j++) {
                    if (bets[j].betValue == uint256(round.result)) {
                        // Calculate user's share of the winner reward
                        uint256 reward = (winnerReward * bets[j].betCounts) / round.winnerTotalCounts;
                        console.log(
                            "winnerTotalCounts %s User %s reward: %s", round.winnerTotalCounts, users[i], reward
                        );
                        if (reward > 0) {
                            userRewards[users[i]].pendingRewards += reward;
                            userRewards[users[i]].winnerReward += reward;
                            userStats[users[i]].totalWins += 1;

                            // unlock vault
                            oddEvenVault.unlockBet(users[i], reward);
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
                oddEvenVault.unlockBet(referrer, refReward);
            }
        }
        // 4. The remaining pool is collected as platform service fee
        uint256 platformFee = totalPool - winnerReward - totalReferralReward;
        if (platformFee > 0) {
            // unlock vault
            oddEvenVault.unlockBet(owner(), platformFee);
            totalPlatformFees += platformFee;
            console.log("totalPool %s totalPlatformFees %s", totalPool, totalPlatformFees);
        }
    }

    /**
     * @notice Claim a specific amount of pending rewards for a user.
     * @dev Users must call this to receive their winnings and referral rewards.
     * @param amount The amount of rewards to claim (cannot exceed available pending rewards).
     */
    function claimRewards(uint256 amount) external override nonReentrant whenNotPaused {
        uint256 pendingAmount = userRewards[msg.sender].pendingRewards;
        require(pendingAmount > 0, "No rewards to claim");
        require(amount > 0, "Amount must be greater than 0");
        require(amount <= pendingAmount, "Amount exceeds available rewards");

        userRewards[msg.sender].pendingRewards -= amount;
        userRewards[msg.sender].claimedRewards += amount;

        // Withdraw from oddEvenVault to user
        oddEvenVault.withdraw(address(this), msg.sender, amount);

        emit RewardClaimed(msg.sender, amount);
    }

    /**
     * @notice Allows the platform owner to claim accumulated platform fees
     * @dev Only callable by the contract owner when current round is the last round and has been settled
     * @param to Address that will receive the claimed platform fee
     */
    function claimPlatformFee(address to) external override onlyOwner nonReentrant {
        require(totalPlatformFees > 0, "No platform fee");
        // Check if the round has been settled
        Round storage currentRound = rounds[currentRoundId];
        require(currentRound.status == RoundStatus.SETTLED, "Round not settled yet");
        uint256 fee = totalPlatformFees;
        totalPlatformFees = 0;
        // Ensure the unlocked amount doesn't exceed available balance
        uint256 vaultBalance = IERC20(usdtToken).balanceOf(address(oddEvenVault));
        uint256 safeAmount = Math.min(fee, vaultBalance);
        if (safeAmount > 0) {
            oddEvenVault.unlockBet(to, safeAmount);
            oddEvenVault.withdraw(to, to, safeAmount);
            emit PlatformFeeClaimed(to, safeAmount);
        }
    }
    /**
     * @notice Deploy the oddEvenVault contract.
     * @param token_ The token address to be used by the vault.
     * @param vault_ The address of the vault contract.
     */

    function deployVault(address token_, address vault_) external onlyOwner whenNotPaused {
        oddEvenVault = IVault(vault_);
        oddEvenVault.initialize(token_, address(this));
        emit VaultCreated(token_, address(oddEvenVault));
    }

    /**
     * @notice Set minimum bet amount (only callable by owner).
     * @param _minBetAmount New minimum bet amount.
     */
    function setMinBetAmount(uint256 _minBetAmount) external onlyOwner whenNotPaused {
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");
        minBetAmount = _minBetAmount;
    }

    // ----------- View and Interface Functions -----------

    /**
     * @notice Returns all bets of a user for a given round.
     * @param roundId The round ID.
     * @param user The address of the user.
     * @return bets Array of Bet structs for the given user and round.
     */
    function getUserBets(uint256 roundId, address user) external view override returns (Bet[] memory bets) {
        return userBets[roundId][user];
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
            RoundStatus status
        )
    {
        Round storage round = rounds[currentRoundId];

        // Calculate total pool (odd + even bets)
        totalPool = round.oddTotalCounts + round.evenTotalCounts;

        // Calculate total winner reward (getWinnerPercentage()% of the pool)
        winnerRewardTotal = (totalPool * getWinnerPercentage()) / PERCENTAGE_DENOMINATOR;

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
            round.status
        );
    }

    /**
     * @notice Returns detailed information about a round.
     * @param roundId The round ID.
     * @return id The round ID.
     * @return startTime The round's start timestamp.
     * @return lockTime The timestamp when betting locks.
     * @return resultTime The timestamp when result is submitted.
     * @return settleTime The timestamp when settlement is allowed.
     * @return state The current state of the round.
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
            uint256 lockTime,
            uint256 resultTime,
            uint256 settleTime,
            RoundStatus state,
            uint256 oddTotalCounts,
            uint256 evenTotalCounts,
            uint256 result,
            uint256 bitcoinPrice,
            uint256 digitSum
        )
    {
        Round storage round = rounds[roundId];
        return (
            round.id,
            round.startTime,
            round.lockTime,
            round.resultTime,
            round.settleTime,
            round.status,
            round.oddTotalCounts,
            round.evenTotalCounts,
            uint256(round.result),
            round.bitcoinPrice,
            round.digitSum
        );
    }

    /**
     * @notice Returns summary info for the current round.
     * @return id The round ID.
     * @return startTime The round's start timestamp.
     * @return lockTime The timestamp when betting locks.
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
            uint256 lockTime,
            uint256 resultTime,
            uint8 status,
            uint256 oddTotalCounts,
            uint256 evenTotalCounts
        )
    {
        Round storage round = rounds[currentRoundId];

        return (
            round.id,
            round.startTime,
            round.lockTime,
            round.resultTime,
            uint8(round.status),
            round.oddTotalCounts,
            round.evenTotalCounts
        );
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
        UserRewards storage rewards = userRewards[user];
        return (
            rewards.pendingRewards,
            rewards.claimedRewards,
            rewards.winnerReward,
            rewards.winnerReferralReward,
            rewards.referralBetReward
        );
    }

    /**
     * @notice Returns user's statistics.
     * @param user The address of the user.
     * @return totalBetCounts The total number of bets placed by the user.
     * @return totalWins The total number of wins by the user.
     * @return totalLosses The total number of losses by the user.
     * @return totalReferrals The total number of successful referrals by the user.
     * @return totalReferralRewards The total referral rewards earned by the user.
     */
    function getUserStats(address user)
        external
        view
        override
        returns (
            uint256 totalBetCounts,
            uint256 totalWins,
            uint256 totalLosses,
            uint256 totalReferrals,
            uint256 totalReferralRewards
        )
    {
        UserStats storage stats = userStats[user];
        return
            (stats.totalBetCounts, stats.totalWins, stats.totalLosses, stats.totalReferrals, stats.totalReferralRewards);
    }

    /**
     * @notice Returns the number of unique bettors in a round.
     * @param roundId The round ID.
     * @return count Number of unique bettors in the round.
     */
    function getRoundBettorCount(uint256 roundId) external view override returns (uint256 count) {
        return roundUsers[roundId].length;
    }

    /**
     * @notice Returns the total bet amount in a round.
     * @param roundId The round ID.
     * @return totalBetCounts The total amount bet in the round.
     */
    function getRoundTotalBets(uint256 roundId) external view override returns (uint256 totalBetCounts) {
        Round storage round = rounds[roundId];
        return round.oddTotalCounts + round.evenTotalCounts;
    }

    /**
     * @notice Returns the win rate of a user (in basis points).
     * @param user The address of the user.
     * @return winRate The win rate (10000 = 100%).
     */
    function getUserWinRate(address user) external view override returns (uint256 winRate) {
        UserStats storage stats = userStats[user];
        uint256 totalGames = stats.totalWins + stats.totalLosses;
        if (totalGames == 0) {
            return 0;
        }
        return (stats.totalWins * 10000) / totalGames;
    }

    /**
     * @notice Returns the net profit and profit percentage of a user.
     * @param user The address of the user.
     * @return netProfit Net profit (winAmount - betAmount).
     * @return profitPercentage Profit rate in basis points (10000 = 100%).
     */
    function getUserProfitLoss(address user)
        external
        view
        override
        returns (int256 netProfit, int256 profitPercentage)
    {
        UserStats storage stats = userStats[user];
        netProfit = int256(stats.totalWins * minBetAmount) - int256(stats.totalBetCounts * minBetAmount);
        profitPercentage = (netProfit * 10000) / int256(stats.totalBetCounts * minBetAmount);
        return (netProfit, profitPercentage);
    }

    // ----------- Admin and Emergency Functions -----------

    /**
     * @notice Set the platform fee percentage.
     * @param _platformFeePercentage New fee percentage (basis points, 10000 = 100%).
     */
    function setPlatformFeePercentage(uint256 _platformFeePercentage) external onlyOwner {
        require(_platformFeePercentage <= 1000, "Fee too high");
        require(_platformFeePercentage + referralBetPercentage <= 1000, "Total fees too high");
        uint256 oldPercentage = platformFeePercentage;
        platformFeePercentage = _platformFeePercentage;
        emit PlatformFeePercentageUpdated(oldPercentage, _platformFeePercentage);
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
     * @notice Add a new admin address.
     * @param _admin Address to add as admin.
     */
    function addAdmin(address _admin) external onlyOwner {
        require(_admin != address(0), "Invalid admin address");
        require(!admins[_admin], "Already an admin");
        admins[_admin] = true;
        emit AdminAdded(_admin);
    }

    /**
     * @notice Remove an admin address.
     * @param _admin Address to remove from admins.
     */
    function removeAdmin(address _admin) external onlyOwner {
        require(admins[_admin], "Not an admin");
        admins[_admin] = false;
        emit AdminRemoved(_admin);
    }

    /**
     * @notice Pause the contract. Only owner can call.
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpause the contract. Only owner can call.
     */
    function unpause() external onlyOwner {
        _unpause();
    }
}
