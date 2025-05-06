// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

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
    BitcoinOddEvenBettingPoolStorage,
    IBitcoinOddEvenBettingPool
{
    /// @dev Minimum bet amount per unit (e.g., 5 USDT)
    uint256 public constant MIN_BET_AMOUNT = 5 * 1e6; // 5 USDT with 6 decimals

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
        uint256 _referralPercentage
    ) external initializer {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        require(_usdtToken != address(0), "Invalid USDT token address");
        require(_vault != address(0), "Invalid vault address");
        require(_platformFeePercentage <= 1000, "Fee too high"); // Max 10%
        require(_referralPercentage <= 1000, "Referral percentage too high"); // Max 10%
        require(_owner != address(0), "Invalid owner address");
        require(_platformFeePercentage + _referralPercentage <= 1000, "Total fees too high");

        usdtToken = IERC20(_usdtToken);
        oddEvenVault = IVault(_vault);
        platformFeePercentage = _platformFeePercentage;
        referralPercentage = _referralPercentage;
        roundDuration = 30 minutes; // Default round duration

        // Start the first round
        _createNewRound();
    }

    /**
     * @dev Internal function to create a new betting round.
     */
    function _createNewRound() internal {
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
     *      The user cannot refer themself (unless referrer is zero address).
     *      All subsequent bets will always use the initially recorded referrer, regardless of the input parameter.
     *      Each bet is treated as an independent unit with the minimum bet amount.
     *      All referral statistics and rewards are based on the first referrer only (if any).
     * @param betTypes  Array of bet types: 0=ODD, 1=EVEN. Length must equal amount.
     * @param amount    Number of bets (must match betTypes.length and > 0)
     * @param referrer Referrer address (zero address if no referrer)
     */
    function placeBets(BetType[] calldata betTypes, uint256 amount, address referrer)
        external
        nonReentrant
        whenNotPaused
    {
        require(amount > 0, "Amount must be positive");
        require(betTypes.length == amount, "betTypes length must match amount");
        require(referrer == address(0) || referrer != msg.sender, "Cannot refer yourself");

        // Record the referrer only at the user's first bet and only if not zero address
        if (userReferrers[msg.sender] == address(0) && referrer != address(0)) {
            userReferrers[msg.sender] = referrer;
        }
        address fixedReferrer = userReferrers[msg.sender];
        Round storage round = rounds[currentRoundId];
        require(round.status == RoundStatus.BETTING, "Round is not in betting state");
        require(block.timestamp < round.lockTime, "Betting period has ended");

        uint256 totalAmount = amount * MIN_BET_AMOUNT;

        // Check if this is the user's first bet in the current round
        bool isFirstBet = (userBets[currentRoundId][msg.sender].length == 0);

        uint256 oddTotal = 0;
        uint256 evenTotal = 0;

        // Record each unit bet as an independent Bet struct
        for (uint256 i = 0; i < amount; i++) {
            BetType betType = betTypes[i];
            require(uint8(betType) <= 1, "Invalid bet type"); // 0=ODD, 1=EVEN

            userBets[currentRoundId][msg.sender].push(
                Bet({
                    user: msg.sender,
                    betType: betType,
                    amount: MIN_BET_AMOUNT,
                    claimed: false,
                    referrer: fixedReferrer // Always use the recorded referrer (could be zero address)
                })
            );

            if (betType == BetType.ODD) {
                oddTotal += MIN_BET_AMOUNT;
            } else {
                evenTotal += MIN_BET_AMOUNT;
            }
        }

        // Update pool totals
        round.oddTotal += oddTotal;
        round.evenTotal += evenTotal;

        // Add user to roundUsers if this is their first bet in the round
        if (isFirstBet) {
            roundUsers[currentRoundId].push(msg.sender);
        }

        // Update user statistics for bets
        userStats[msg.sender].totalBets += amount;
        userStats[msg.sender].totalBetAmount += totalAmount;
        // Process referral reward using the recorded referrer only (if set and not zero)
        if (fixedReferrer != address(0) && referralPercentage > 0) {
            uint256 referralReward = (totalAmount * referralPercentage) / PERCENTAGE_DENOMINATOR;
            if (referralReward > 0) {
                userRewards[fixedReferrer].referralRewards += referralReward;
                userRewards[fixedReferrer].pendingRewards += referralReward;
                userStats[fixedReferrer].totalReferrals += amount;
                userStats[fixedReferrer].totalReferralRewards += referralReward;
                emit ReferralRewardPaid(fixedReferrer, msg.sender, referralReward);
            }
        }
        emit BetPlaced(currentRoundId, msg.sender, BetType.ODD, oddTotal, fixedReferrer);
        emit BetPlaced(currentRoundId, msg.sender, BetType.EVEN, evenTotal, fixedReferrer);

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
     * @param bitcoinPrice Bitcoin price at result time
     */
    function submitResult(uint256 bitcoinPrice) external onlyAdmin {
        Round storage round = rounds[currentRoundId];
        require(
            round.status == RoundStatus.LOCKED
                || (round.status == RoundStatus.BETTING && block.timestamp >= round.lockTime),
            "Round not ready for result"
        );
        // If round wasn't explicitly locked but lockTime passed
        if (round.status == RoundStatus.BETTING) {
            round.status = RoundStatus.LOCKED;
            round.lockTime = block.timestamp;
            emit RoundLocked(currentRoundId, block.timestamp);
        }

        // Calculate digit sum from Bitcoin price
        uint256 digitSum = _calculateDigitSum(bitcoinPrice);
        // Determine if result is odd or even
        BetType result = digitSum % 2 == 0 ? BetType.EVEN : BetType.ODD;
        round.status = RoundStatus.RESULTED;
        round.result = result;
        round.bitcoinPrice = bitcoinPrice;
        round.digitSum = digitSum;
        round.resultTime = block.timestamp;

        // Calculate winning totals
        if (result == BetType.ODD) {
            round.winnerTotal = round.oddTotal;
        } else {
            round.winnerTotal = round.evenTotal;
        }

        emit ResultSubmitted(currentRoundId, result, bitcoinPrice, digitSum);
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
     */
    function settleRound() external onlyAdmin {
        Round storage round = rounds[currentRoundId];
        require(round.status == RoundStatus.RESULTED, "Round result not submitted");
        require(block.timestamp >= round.settleTime, "Too early to settle round");

        round.status = RoundStatus.SETTLED;
        round.settleTime = block.timestamp;

        // Calculate and distribute rewards
        _distributeRewards(currentRoundId);

        emit RoundSettled(currentRoundId, round.oddTotal + round.evenTotal, totalPlatformFees);
        // Create new round
        _createNewRound();
    }

    /**
     * @dev Internal function: distribute rewards for a specific round.
     *      Only credits pendingRewards; users must claim manually.
     * @param roundId Round ID to distribute rewards for
     */
    function _distributeRewards(uint256 roundId) internal {
        Round storage round = rounds[roundId];
        uint256 totalPool = round.oddTotal + round.evenTotal;
        if (totalPool > 0) {
            uint256 platformFee = (totalPool * platformFeePercentage) / PERCENTAGE_DENOMINATOR;
            totalPlatformFees += platformFee;

            uint256 winnerReward = (totalPool * getWinnerPercentage()) / PERCENTAGE_DENOMINATOR;
            if (round.winnerTotal > 0) {
                address[] memory users = roundUsers[roundId];
                for (uint256 i = 0; i < users.length; i++) {
                    Bet[] storage bets = userBets[roundId][users[i]];
                    for (uint256 j = 0; j < bets.length; j++) {
                        if (bets[j].betType == round.result) {
                            uint256 reward = (winnerReward * bets[j].amount) / round.winnerTotal;
                            if (reward > 0) {
                                bets[j].claimed = true;
                                userRewards[users[i]].pendingRewards += reward;
                                userStats[users[i]].totalWins += 1;
                                userStats[users[i]].totalWinAmount += reward;
                            }
                        } else {
                            userStats[users[i]].totalLosses += 1;
                        }
                    }
                }
            }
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
        oddEvenVault.withdraw(address(usdtToken), msg.sender, amount);

        emit RewardClaimed(msg.sender, amount);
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
     * @return oddPotentialReward Potential reward if ODD wins (per MIN_BET_AMOUNT)
     * @return evenPotentialReward Potential reward if EVEN wins (per MIN_BET_AMOUNT)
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
        totalPool = round.oddTotal + round.evenTotal;

        // Calculate total winner reward (getWinnerPercentage()% of the pool)
        winnerRewardTotal = (totalPool * getWinnerPercentage()) / PERCENTAGE_DENOMINATOR;

        // Calculate total referral reward
        referralRewardTotal = (totalPool * referralPercentage) / PERCENTAGE_DENOMINATOR;

        // Calculate potential reward per unit bet for each outcome
        oddPotentialReward = 0;
        evenPotentialReward = 0;

        // Only calculate potential rewards if there are bets
        if (totalPool > 0) {
            // If ODD wins, calculate reward per MIN_BET_AMOUNT
            if (round.oddTotal > 0) {
                oddPotentialReward = (winnerRewardTotal * MIN_BET_AMOUNT) / round.oddTotal;
            }

            // If EVEN wins, calculate reward per MIN_BET_AMOUNT
            if (round.evenTotal > 0) {
                evenPotentialReward = (winnerRewardTotal * MIN_BET_AMOUNT) / round.evenTotal;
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
     * @return oddTotal Total amount bet on odd.
     * @return evenTotal Total amount bet on even.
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
            uint256 oddTotal,
            uint256 evenTotal,
            BetType result,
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
            round.oddTotal,
            round.evenTotal,
            round.result,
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
     * @return state The current state of the round.
     * @return oddTotal Total amount bet on odd.
     * @return evenTotal Total amount bet on even.
     * @return timeRemaining Time remaining for the current phase (seconds).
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
            RoundStatus state,
            uint256 oddTotal,
            uint256 evenTotal,
            uint256 timeRemaining
        )
    {
        Round storage round = rounds[currentRoundId];
        uint256 remaining;
        if (round.status == RoundStatus.BETTING && block.timestamp < round.lockTime) {
            remaining = round.lockTime - block.timestamp;
        } else if (
            (round.status == RoundStatus.BETTING || round.status == RoundStatus.LOCKED)
                && block.timestamp < round.resultTime
        ) {
            remaining = round.resultTime - block.timestamp;
        } else if (round.status == RoundStatus.RESULTED && block.timestamp < round.settleTime) {
            remaining = round.settleTime - block.timestamp;
        } else {
            remaining = 0;
        }

        return (
            round.id,
            round.startTime,
            round.lockTime,
            round.resultTime,
            round.status,
            round.oddTotal,
            round.evenTotal,
            remaining
        );
    }

    /**
     * @notice Returns user's reward info.
     * @param user The address of the user.
     * @return pendingRewards The amount of rewards pending for the user.
     * @return claimedRewards The amount of rewards already claimed by the user.
     * @return referralRewards The amount of referral rewards earned by the user.
     */
    function getUserRewards(address user)
        external
        view
        override
        returns (uint256 pendingRewards, uint256 claimedRewards, uint256 referralRewards)
    {
        UserRewards storage rewards = userRewards[user];
        return (rewards.pendingRewards, rewards.claimedRewards, rewards.referralRewards);
    }

    /**
     * @notice Returns user's statistics.
     * @param user The address of the user.
     * @return totalBets The total number of bets placed by the user.
     * @return totalBetAmount The total amount of bets placed by the user.
     * @return totalWins The total number of wins by the user.
     * @return totalWinAmount The total amount won by the user.
     * @return totalLosses The total number of losses by the user.
     * @return totalReferrals The total number of successful referrals by the user.
     * @return totalReferralRewards The total referral rewards earned by the user.
     */
    function getUserStats(address user)
        external
        view
        override
        returns (
            uint256 totalBets,
            uint256 totalBetAmount,
            uint256 totalWins,
            uint256 totalWinAmount,
            uint256 totalLosses,
            uint256 totalReferrals,
            uint256 totalReferralRewards
        )
    {
        UserStats storage stats = userStats[user];
        return (
            stats.totalBets,
            stats.totalBetAmount,
            stats.totalWins,
            stats.totalWinAmount,
            stats.totalLosses,
            stats.totalReferrals,
            stats.totalReferralRewards
        );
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
     * @return totalBets The total amount bet in the round.
     */
    function getRoundTotalBets(uint256 roundId) external view override returns (uint256 totalBets) {
        Round storage round = rounds[roundId];
        return round.oddTotal + round.evenTotal;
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
        if (stats.totalBetAmount == 0) {
            return (0, 0);
        }
        netProfit = int256(stats.totalWinAmount) - int256(stats.totalBetAmount);
        profitPercentage = (netProfit * 10000) / int256(stats.totalBetAmount);
        return (netProfit, profitPercentage);
    }

    // ----------- Admin and Emergency Functions -----------

    /**
     * @notice Set the platform fee percentage.
     * @param _platformFeePercentage New fee percentage (basis points, 10000 = 100%).
     */
    function setPlatformFeePercentage(uint256 _platformFeePercentage) external onlyOwner {
        require(_platformFeePercentage <= 1000, "Fee too high");
        require(_platformFeePercentage + referralPercentage <= 1000, "Total fees too high");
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
        uint256 oldPercentage = referralPercentage;
        referralPercentage = _referralPercentage;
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
     * @notice Withdraw platform fees to the owner via the oddEvenVault.
     * @param amount Amount to withdraw (0 for all).
     */
    function withdrawPlatformFees(uint256 amount) external onlyOwner {
        uint256 withdrawAmount = amount == 0 ? totalPlatformFees : amount;
        require(withdrawAmount <= totalPlatformFees, "Insufficient platform fees");
        totalPlatformFees -= withdrawAmount;
        oddEvenVault.withdraw(address(usdtToken), owner(), withdrawAmount);
        emit PlatformFeesWithdrawn(owner(), withdrawAmount);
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
