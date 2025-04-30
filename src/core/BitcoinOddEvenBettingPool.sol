// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../storage/BitcoinOddEvenBettingPoolStorage.sol";
import "../interfaces/IBitcoinOddEvenBettingPool.sol";
import {IVault} from "../interfaces/IVault.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";

/**
 * @title BitcoinOddEvenBettingPool
 * @dev Implements the logic for betting on the odd/even outcome of Bitcoin price digits sum.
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
     * @dev Initializer function (replaces constructor in upgradeable contracts).
     * @param _owner Address that will be set as the contract owner.
     * @param _usdtToken USDT token contract address.
     * @param _vault Vault contract address.
     * @param _platformFeePercentage Platform fee percentage (based on 10000).
     * @param _referralPercentage Referral reward percentage (based on 10000).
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
        round.state = RoundState.BETTING;

        emit RoundCreated(currentRoundId, startTime, lockTime, resultTime);
    }

    /**
     * @notice Place multiple bets on the odd/even outcome of Bitcoin price digits sum.
     * @dev
     * - The referrer address is only recorded on the user's first bet if it is not the zero address.
     * - If the user does not provide a referrer (zero address), no referrer is recorded.
     * - The user cannot refer themself (unless referrer is zero address).
     * - All subsequent bets will always use the initially recorded referrer, regardless of the input parameter.
     * - Each bet is treated as an independent unit with the minimum bet amount.
     * - All referral statistics and rewards are based on the first referrer only (if any).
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
        // Only check for self-referral if referrer is not zero address
        require(referrer == address(0) || referrer != msg.sender, "Cannot refer yourself");

        // Record the referrer only at the user's first bet and only if not zero address
        if (userReferrers[msg.sender] == address(0) && referrer != address(0)) {
            userReferrers[msg.sender] = referrer;
        }
        address fixedReferrer = userReferrers[msg.sender];
        Round storage round = rounds[currentRoundId];
        require(round.state == RoundState.BETTING, "Round is not in betting state");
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
        IERC20(usdtToken).approve(address(oddEvenVault), totalAmount);
        oddEvenVault.deposit(msg.sender, totalAmount);
    }

    /**
     * @dev Lock the current round, preventing further bets.
     *      Can be called by admin or automatically when lockTime is reached.
     */
    function lockRound() external onlyAdmin {
        Round storage round = rounds[currentRoundId];
        require(round.state == RoundState.BETTING, "Round is not in betting state");

        round.state = RoundState.LOCKED;
        round.lockTime = block.timestamp;

        emit RoundLocked(currentRoundId, block.timestamp);
    }

    /**
     * @dev Submit the result for the current round based on Bitcoin price.
     *      This can only be done after the round is locked.
     * @param bitcoinPrice Bitcoin price at result time
     */
    function submitResult(uint256 bitcoinPrice) external onlyAdmin {
        Round storage round = rounds[currentRoundId];
        require(
            round.state == RoundState.LOCKED || (round.state == RoundState.BETTING && block.timestamp >= round.lockTime),
            "Round not ready for result"
        );
        // If round wasn't explicitly locked but lockTime passed
        if (round.state == RoundState.BETTING) {
            round.state = RoundState.LOCKED;
            round.lockTime = block.timestamp;
            emit RoundLocked(currentRoundId, block.timestamp);
        }

        // Calculate digit sum from Bitcoin price
        uint256 digitSum = _calculateDigitSum(bitcoinPrice);
        // Determine if result is odd or even
        BetType result = digitSum % 2 == 0 ? BetType.EVEN : BetType.ODD;
        round.state = RoundState.RESULTED;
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
     * @return The sum of all digits
     */
    function _calculateDigitSum(uint256 number) internal pure returns (uint256) {
        uint256 sum = 0;
        while (number > 0) {
            sum += number % 10;
            number /= 10;
        }
        return sum;
    }

    /**
     * @dev Settle the current round, distribute rewards, and create a new round.
     *      Rewards are credited to users' pendingRewards, not transferred directly.
     */
    function settleRound() external onlyAdmin {
        Round storage round = rounds[currentRoundId];
        require(round.state == RoundState.RESULTED, "Round result not submitted");
        require(!round.isSettled, "Round already settled");
        require(block.timestamp >= round.settleTime, "Too early to settle round");

        round.state = RoundState.SETTLED;
        round.isSettled = true;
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

            uint256 winnerReward = (totalPool * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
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
     * @dev Claim all pending rewards for a user.
     *      Users must call this to receive their winnings and referral rewards.
     */
    function claimRewards() external nonReentrant whenNotPaused {
        uint256 pendingAmount = userRewards[msg.sender].pendingRewards;
        require(pendingAmount > 0, "No rewards to claim");
        userRewards[msg.sender].pendingRewards = 0;
        userRewards[msg.sender].claimedRewards += pendingAmount;
        // Withdraw from oddEvenVault to user
        oddEvenVault.withdraw(address(usdtToken), msg.sender, pendingAmount);

        emit RewardClaimed(currentRoundId, msg.sender, pendingAmount);
    }

    // ----------- View and Interface Functions -----------

    function getUserBets(uint256 roundId, address user) external view override returns (Bet[] memory) {
        return userBets[roundId][user];
    }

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
            RoundState state,
            uint256 oddTotal,
            uint256 evenTotal,
            BetType result,
            uint256 bitcoinPrice,
            uint256 digitSum,
            bool isSettled
        )
    {
        Round storage round = rounds[roundId];
        return (
            round.id,
            round.startTime,
            round.lockTime,
            round.resultTime,
            round.settleTime,
            round.state,
            round.oddTotal,
            round.evenTotal,
            round.result,
            round.bitcoinPrice,
            round.digitSum,
            round.isSettled
        );
    }

    function getCurrentRound()
        external
        view
        override
        returns (
            uint256 id,
            uint256 startTime,
            uint256 lockTime,
            uint256 resultTime,
            RoundState state,
            uint256 oddTotal,
            uint256 evenTotal,
            uint256 timeRemaining
        )
    {
        Round storage round = rounds[currentRoundId];
        uint256 remaining;
        if (round.state == RoundState.BETTING && block.timestamp < round.lockTime) {
            remaining = round.lockTime - block.timestamp;
        } else if (
            (round.state == RoundState.BETTING || round.state == RoundState.LOCKED)
                && block.timestamp < round.resultTime
        ) {
            remaining = round.resultTime - block.timestamp;
        } else if (round.state == RoundState.RESULTED && block.timestamp < round.settleTime) {
            remaining = round.settleTime - block.timestamp;
        } else {
            remaining = 0;
        }
        return (
            round.id,
            round.startTime,
            round.lockTime,
            round.resultTime,
            round.state,
            round.oddTotal,
            round.evenTotal,
            remaining
        );
    }

    function getUserRewards(address user)
        external
        view
        override
        returns (uint256 pendingRewards, uint256 claimedRewards, uint256 referralRewards)
    {
        UserRewards storage rewards = userRewards[user];
        return (rewards.pendingRewards, rewards.claimedRewards, rewards.referralRewards);
    }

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

    function getRoundBettorCount(uint256 roundId) external view override returns (uint256) {
        return roundUsers[roundId].length;
    }

    function getRoundTotalBets(uint256 roundId) external view override returns (uint256) {
        Round storage round = rounds[roundId];
        return round.oddTotal + round.evenTotal;
    }

    function getUserWinRate(address user) external view override returns (uint256 winRate) {
        UserStats storage stats = userStats[user];
        uint256 totalGames = stats.totalWins + stats.totalLosses;
        if (totalGames == 0) {
            return 0;
        }
        return (stats.totalWins * 10000) / totalGames;
    }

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
     * @dev Set the platform fee percentage.
     * @param _platformFeePercentage New fee percentage (based on 10000)
     */
    function setPlatformFeePercentage(uint256 _platformFeePercentage) external onlyOwner {
        require(_platformFeePercentage <= 1000, "Fee too high");
        require(_platformFeePercentage + referralPercentage <= 1000, "Total fees too high");
        uint256 oldPercentage = platformFeePercentage;
        platformFeePercentage = _platformFeePercentage;
        emit PlatformFeePercentageUpdated(oldPercentage, _platformFeePercentage);
    }

    /**
     * @dev Set the referral reward percentage.
     * @param _referralPercentage New referral percentage (based on 10000)
     */
    function setReferralPercentage(uint256 _referralPercentage) external onlyOwner {
        require(_referralPercentage <= 1000, "Referral percentage too high");
        require(platformFeePercentage + _referralPercentage <= 1000, "Total fees too high");
        uint256 oldPercentage = referralPercentage;
        referralPercentage = _referralPercentage;
        emit ReferralPercentageUpdated(oldPercentage, _referralPercentage);
    }

    /**
     * @dev Set the round duration.
     * @param _roundDuration New round duration in seconds
     */
    function setRoundDuration(uint256 _roundDuration) external onlyOwner {
        require(_roundDuration >= 10 minutes, "Duration too short");
        require(_roundDuration <= 24 hours, "Duration too long");
        uint256 oldDuration = roundDuration;
        roundDuration = _roundDuration;
        emit RoundDurationUpdated(oldDuration, _roundDuration);
    }

    /**
     * @dev Add a new admin address.
     * @param _admin Address to add as admin
     */
    function addAdmin(address _admin) external onlyOwner {
        require(_admin != address(0), "Invalid admin address");
        require(!admins[_admin], "Already an admin");
        admins[_admin] = true;
        emit AdminAdded(_admin);
    }

    /**
     * @dev Remove an admin address.
     * @param _admin Address to remove from admins
     */
    function removeAdmin(address _admin) external onlyOwner {
        require(admins[_admin], "Not an admin");
        admins[_admin] = false;
        emit AdminRemoved(_admin);
    }

    /**
     * @dev Withdraw platform fees to the owner via the oddEvenVault.
     * @param amount Amount to withdraw (0 for all)
     */
    function withdrawPlatformFees(uint256 amount) external onlyOwner {
        uint256 withdrawAmount = amount == 0 ? totalPlatformFees : amount;
        require(withdrawAmount <= totalPlatformFees, "Insufficient platform fees");
        totalPlatformFees -= withdrawAmount;
        oddEvenVault.withdraw(address(usdtToken), owner(), withdrawAmount);
        emit PlatformFeesWithdrawn(owner(), withdrawAmount);
    }

    /**
     * @dev Pause the contract.
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @dev Unpause the contract.
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    /**
     * @dev Emergency withdrawal function is not implemented for oddEvenVault-based custody.
     *      Use withdrawPlatformFees for platform fees withdrawal.
     */
    function emergencyWithdraw(address token) external onlyOwner {
        revert("Not implemented: use withdrawPlatformFees or oddEvenVault admin.");
    }
}
