// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title BitcoinOddEvenBettingPool
 * @dev A contract for betting on the odd/even outcome of Bitcoin price digits sum.
 *      All bets are pooled in the contract (collective pool), and users must claim their rewards themselves.
 *      The contract supports referral rewards and platform fees, both deducted at settlement and accumulated in the contract.
 */
contract BitcoinOddEvenBettingPool is
    Initializable,
    PausableUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable
{
    using SafeERC20 for IERC20;

    // Bet type: ODD or EVEN
    enum BetType {
        ODD,
        EVEN
    }

    // Pool type: SMALL (<100U) or LARGE (>=100U)
    enum PoolType {
        SMALL,
        LARGE
    }

    // Round state
    enum RoundState {
        BETTING, // Users can place bets
        LOCKED, // Bets are locked, waiting for result
        RESULTED, // Result submitted, waiting for settlement
        SETTLED // Round settled, users can claim rewards

    }

    // Bet information structure
    struct Bet {
        address user; // User address
        BetType betType; // ODD or EVEN
        uint256 amount; // Bet amount
        PoolType poolType; // SMALL or LARGE pool
        bool claimed; // Whether reward has been claimed
        address referrer; // Referrer address (optional)
    }

    // Round information structure
    struct Round {
        uint256 id; // Round ID
        uint256 startTime; // Round start timestamp
        uint256 lockTime; // Betting lock timestamp
        uint256 resultTime; // Result announcement timestamp
        uint256 settleTime; // Settlement time
        RoundState state; // Current round state
        uint256 smallPoolOddTotal; // Total ODD bets in SMALL pool
        uint256 smallPoolEvenTotal; // Total EVEN bets in SMALL pool
        uint256 largePoolOddTotal; // Total ODD bets in LARGE pool
        uint256 largePoolEvenTotal; // Total EVEN bets in LARGE pool
        BetType result; // Actual result: ODD or EVEN
        uint256 bitcoinPrice; // Bitcoin price at result time
        uint256 digitSum; // Sum of all digits in the Bitcoin price
        uint256 smallPoolWinnerTotal; // Total winning bet amount in SMALL pool
        uint256 largePoolWinnerTotal; // Total winning bet amount in LARGE pool
        bool isSettled; // Whether round is settled
    }

    // User rewards information
    struct UserRewards {
        uint256 pendingRewards; // Pending rewards to be claimed by user
        uint256 claimedRewards; // Total rewards claimed by user
        uint256 referralRewards; // Total referral rewards earned
    }
    // User statistics structure

    struct UserStats {
        uint256 totalBets; // Total number of bets placed by user
        uint256 totalBetAmount; // Total amount bet by user
        uint256 totalWins; // Total number of wins by user
        uint256 totalWinAmount; // Total amount won by user
        uint256 totalLosses; // Total number of losses by user
        uint256 totalReferrals; // Total number of referrals by user
        uint256 totalReferralRewards; // Total referral rewards earned by user
    }
    // USDT token contract

    IERC20 public usdtToken;

    // Pool threshold: 100 USDT (in wei, 6 decimals for USDT)
    uint256 public constant POOL_THRESHOLD = 100 * 10 ** 6;

    // Platform fee percentage (e.g. 5% = 500)
    uint256 public platformFeePercentage;

    // Referral reward percentage (e.g. 5% = 500)
    uint256 public referralPercentage;
    // Percentage denominator (10000 = 100%)
    uint256 public constant PERCENTAGE_DENOMINATOR = 10000;

    // Winner reward percentage (90% = 9000)
    uint256 public constant WINNER_PERCENTAGE = 9000;
    // Current round ID
    uint256 public currentRoundId;

    // Round duration (default 30 minutes)
    uint256 public roundDuration;
    // Mapping of round information
    mapping(uint256 => Round) public rounds;

    // Mapping of user bets: roundId => user => bets[]
    mapping(uint256 => mapping(address => Bet[])) public userBets;

    // Mapping of round users: roundId => users[]
    mapping(uint256 => address[]) public roundUsers;

    // Mapping of user rewards (including pending and referral rewards)
    mapping(address => UserRewards) public userRewards;
    // Mapping of admin addresses
    mapping(address => bool) public admins;
    // Total platform fees collected (can be withdrawn by owner)
    uint256 public totalPlatformFees;
    // Mapping of user statistics
    mapping(address => UserStats) private userStats;

    // -------- EVENTS --------
    event RoundCreated(uint256 indexed roundId, uint256 startTime, uint256 lockTime, uint256 resultTime);
    event BetPlaced(
        uint256 indexed roundId,
        address indexed user,
        BetType betType,
        uint256 amount,
        PoolType poolType,
        address referrer
    );
    event RoundLocked(uint256 indexed roundId, uint256 lockTime);
    event ResultSubmitted(uint256 indexed roundId, BetType result, uint256 bitcoinPrice, uint256 digitSum);
    event RoundSettled(uint256 indexed roundId, uint256 smallPoolTotal, uint256 largePoolTotal, uint256 platformFees);
    event RewardClaimed(uint256 indexed roundId, address indexed user, uint256 amount);
    event ReferralRewardPaid(address indexed referrer, address indexed bettor, uint256 amount);
    event PlatformFeePercentageUpdated(uint256 oldPercentage, uint256 newPercentage);
    event ReferralPercentageUpdated(uint256 oldPercentage, uint256 newPercentage);
    event RoundDurationUpdated(uint256 oldDuration, uint256 newDuration);
    event AdminAdded(address indexed admin);
    event AdminRemoved(address indexed admin);
    event PlatformFeesWithdrawn(address indexed to, uint256 amount);
    event EmergencyWithdrawal(address indexed token, address indexed to, uint256 amount);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        //TODO : uncomment when to mainnet
        //        _disableInitializers();
    }

    /**
     * @dev Modifier to restrict function access to admins only
     */
    modifier onlyAdmin() {
        require(owner() == _msgSender() || admins[_msgSender()], "Caller is not admin");
        _;
    }
    /**
     * @dev Initializer function (replaces constructor in upgradeable contracts)
     * @param _owner Address that will be set as the contract owner
     * @param _usdtToken USDT token contract address
     * @param _platformFeePercentage Platform fee percentage (based on 10000)
     * @param _referralPercentage Referral reward percentage (based on 10000)
     */

    function initialize(address _owner, address _usdtToken, uint256 _platformFeePercentage, uint256 _referralPercentage)
        external
        initializer
    {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        require(_usdtToken != address(0), "Invalid USDT token address");
        require(_platformFeePercentage <= 1000, "Fee too high"); // Max 10%
        require(_referralPercentage <= 1000, "Referral percentage too high"); // Max 10%
        require(_owner != address(0), "Invalid owner address");
        // Ensure total percentages don't exceed 100%
        require(_platformFeePercentage + _referralPercentage <= 1000, "Total fees too high");

        usdtToken = IERC20(_usdtToken);
        platformFeePercentage = _platformFeePercentage;
        referralPercentage = _referralPercentage;
        roundDuration = 30 minutes; // Default round duration

        // Start the first round
        _createNewRound();
    }

    /**
     * @dev Internal function to create a new betting round.
     *      Each round has a betting period, followed by result and settlement.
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
     * @dev Place a bet on odd or even outcome of Bitcoin price digits sum.
     *      Funds are transferred to the contract pool; users must claim rewards later if they win.
     * @param betType Bet type: 0=ODD, 1=EVEN
     * @param amount Bet amount in USDT
     * @param referrer Referrer address (zero address if no referrer)
     */
    function placeBet(BetType betType, uint256 amount, address referrer) external nonReentrant whenNotPaused {
        require(amount > 0, "Bet amount must be greater than 0");

        Round storage round = rounds[currentRoundId];
        require(round.state == RoundState.BETTING, "Round is not in betting state");
        require(block.timestamp < round.lockTime, "Betting period has ended");

        // Validate referrer
        if (referrer != address(0)) {
            require(referrer != msg.sender, "Cannot refer yourself");
        }

        // Determine pool type based on bet amount
        PoolType poolType = amount < POOL_THRESHOLD ? PoolType.SMALL : PoolType.LARGE;

        // Transfer USDT from user to contract (collective pool)
        usdtToken.safeTransferFrom(msg.sender, address(this), amount);

        // Record the bet
        if (userBets[currentRoundId][msg.sender].length == 0) {
            roundUsers[currentRoundId].push(msg.sender);
        }

        userBets[currentRoundId][msg.sender].push(
            Bet({
                user: msg.sender,
                betType: betType,
                amount: amount,
                poolType: poolType,
                claimed: false,
                referrer: referrer
            })
        );

        // Update pool totals
        if (poolType == PoolType.SMALL) {
            if (betType == BetType.ODD) {
                round.smallPoolOddTotal += amount;
            } else {
                round.smallPoolEvenTotal += amount;
            }
        } else {
            if (betType == BetType.ODD) {
                round.largePoolOddTotal += amount;
            } else {
                round.largePoolEvenTotal += amount;
            }
        }

        // Update user statistics for bets
        userStats[msg.sender].totalBets += 1;
        userStats[msg.sender].totalBetAmount += amount;
        // Process referral reward immediately if applicable
        if (referrer != address(0) && referralPercentage > 0) {
            uint256 referralReward = (amount * referralPercentage) / PERCENTAGE_DENOMINATOR;
            if (referralReward > 0) {
                userRewards[referrer].referralRewards += referralReward;
                userRewards[referrer].pendingRewards += referralReward;
                // Update referrer statistics
                userStats[referrer].totalReferrals += 1;
                userStats[referrer].totalReferralRewards += referralReward;
                emit ReferralRewardPaid(referrer, msg.sender, referralReward);
            }
        }

        emit BetPlaced(currentRoundId, msg.sender, betType, amount, poolType, referrer);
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
            round.smallPoolWinnerTotal = round.smallPoolOddTotal;
            round.largePoolWinnerTotal = round.largePoolOddTotal;
        } else {
            round.smallPoolWinnerTotal = round.smallPoolEvenTotal;
            round.largePoolWinnerTotal = round.largePoolEvenTotal;
        }

        emit ResultSubmitted(currentRoundId, result, bitcoinPrice, digitSum);
    }
    /**
     * @dev Calculate the sum of all digits in a number.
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

        emit RoundSettled(
            currentRoundId,
            round.smallPoolOddTotal + round.smallPoolEvenTotal,
            round.largePoolOddTotal + round.largePoolEvenTotal,
            totalPlatformFees
        );
        // Create new round
        _createNewRound();
    }

    /**
     * @dev Distribute rewards for a specific round.
     *      Only credits pendingRewards, users must claim manually.
     * @param roundId Round ID to distribute rewards for
     */
    function _distributeRewards(uint256 roundId) internal {
        Round storage round = rounds[roundId];
        // Process small pool
        uint256 smallPoolTotal = round.smallPoolOddTotal + round.smallPoolEvenTotal;
        if (smallPoolTotal > 0) {
            uint256 platformFee = (smallPoolTotal * platformFeePercentage) / PERCENTAGE_DENOMINATOR;
            totalPlatformFees += platformFee;

            uint256 winnerReward = (smallPoolTotal * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
            if (round.smallPoolWinnerTotal > 0) {
                // Distribute to winners in small pool
                address[] memory users = roundUsers[roundId];
                for (uint256 i = 0; i < users.length; i++) {
                    Bet[] storage bets = userBets[roundId][users[i]];
                    for (uint256 j = 0; j < bets.length; j++) {
                        if (bets[j].poolType == PoolType.SMALL && bets[j].betType == round.result) {
                            uint256 reward = (winnerReward * bets[j].amount) / round.smallPoolWinnerTotal;
                            if (reward > 0) {
                                bets[j].claimed = true; // Mark as claimed in batch process
                                userRewards[users[i]].pendingRewards += reward;
                                // Update user win statistics
                                userStats[users[i]].totalWins += 1;
                                userStats[users[i]].totalWinAmount += reward;
                            }
                        } else if (bets[j].poolType == PoolType.SMALL && bets[j].betType != round.result) {
                            // Update user loss statistics
                            userStats[users[i]].totalLosses += 1;
                        }
                    }
                }
            }
        }
        // Process large pool
        uint256 largePoolTotal = round.largePoolOddTotal + round.largePoolEvenTotal;
        if (largePoolTotal > 0) {
            uint256 platformFee = (largePoolTotal * platformFeePercentage) / PERCENTAGE_DENOMINATOR;
            totalPlatformFees += platformFee;

            uint256 winnerReward = (largePoolTotal * WINNER_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
            if (round.largePoolWinnerTotal > 0) {
                address[] memory users = roundUsers[roundId];
                for (uint256 i = 0; i < users.length; i++) {
                    Bet[] storage bets = userBets[roundId][users[i]];
                    for (uint256 j = 0; j < bets.length; j++) {
                        if (bets[j].poolType == PoolType.LARGE && bets[j].betType == round.result) {
                            uint256 reward = (winnerReward * bets[j].amount) / round.largePoolWinnerTotal;
                            if (reward > 0) {
                                bets[j].claimed = true; // Mark as claimed in batch process
                                userRewards[users[i]].pendingRewards += reward;
                                userStats[users[i]].totalWins += 1;
                                userStats[users[i]].totalWinAmount += reward;
                            }
                        } else if (bets[j].poolType == PoolType.LARGE && bets[j].betType != round.result) {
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
        usdtToken.safeTransfer(msg.sender, pendingAmount);

        emit RewardClaimed(currentRoundId, msg.sender, pendingAmount);
    }

    /**
     * @dev Get all bets placed by a user in a specific round
     * @param roundId Round ID
     * @param user User address
     * @return Array of user bets
     */
    function getUserBets(uint256 roundId, address user) external view returns (Bet[] memory) {
        return userBets[roundId][user];
    }

    /**
     * @dev Get detailed information about a specific round
     * @param roundId Round ID to query
     * @return id Round ID
     * @return startTime Start time of the round
     * @return lockTime Lock time when betting ends
     * @return resultTime Result time
     * @return settleTime Settlement time
     * @return state Current state of the round
     * @return smallPoolOddTotal Total amount bet on ODD in small pool
     * @return smallPoolEvenTotal Total amount bet on EVEN in small pool
     * @return largePoolOddTotal Total amount bet on ODD in large pool
     * @return largePoolEvenTotal Total amount bet on EVEN in large pool
     * @return result Result of the round
     * @return bitcoinPrice Bitcoin price at result time
     * @return digitSum Sum of all digits in the Bitcoin price
     * @return isSettled Whether the round is settled
     */
    function getRoundInfo(uint256 roundId)
        external
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 lockTime,
            uint256 resultTime,
            uint256 settleTime,
            RoundState state,
            uint256 smallPoolOddTotal,
            uint256 smallPoolEvenTotal,
            uint256 largePoolOddTotal,
            uint256 largePoolEvenTotal,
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
            round.smallPoolOddTotal,
            round.smallPoolEvenTotal,
            round.largePoolOddTotal,
            round.largePoolEvenTotal,
            round.result,
            round.bitcoinPrice,
            round.digitSum,
            round.isSettled
        );
    }

    /**
     * @dev Get current round information
     * @return id Round ID
     * @return startTime Round start time
     * @return lockTime Lock time
     * @return resultTime Result time
     * @return state Current state
     * @return smallPoolOddTotal Total ODD bets in SMALL pool
     * @return smallPoolEvenTotal Total EVEN bets in SMALL pool
     * @return largePoolOddTotal Total ODD bets in LARGE pool
     * @return largePoolEvenTotal Total EVEN bets in LARGE pool
     * @return timeRemaining Time remaining until next phase (in seconds)
     */
    function getCurrentRound()
        external
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 lockTime,
            uint256 resultTime,
            RoundState state,
            uint256 smallPoolOddTotal,
            uint256 smallPoolEvenTotal,
            uint256 largePoolOddTotal,
            uint256 largePoolEvenTotal,
            uint256 timeRemaining
        )
    {
        Round storage round = rounds[currentRoundId];
        // Calculate time remaining based on current state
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
            round.smallPoolOddTotal,
            round.smallPoolEvenTotal,
            round.largePoolOddTotal,
            round.largePoolEvenTotal,
            remaining
        );
    }

    /**
     * @dev Set the platform fee percentage
     * @param _platformFeePercentage New fee percentage (based on 10000)
     */
    function setPlatformFeePercentage(uint256 _platformFeePercentage) external onlyOwner {
        require(_platformFeePercentage <= 1000, "Fee too high"); // Max 10%
        require(_platformFeePercentage + referralPercentage <= 1000, "Total fees too high");
        uint256 oldPercentage = platformFeePercentage;
        platformFeePercentage = _platformFeePercentage;
        emit PlatformFeePercentageUpdated(oldPercentage, _platformFeePercentage);
    }

    /**
     * @dev Set the referral reward percentage
     * @param _referralPercentage New referral percentage (based on 10000)
     */
    function setReferralPercentage(uint256 _referralPercentage) external onlyOwner {
        require(_referralPercentage <= 1000, "Referral percentage too high"); // Max 10%
        require(platformFeePercentage + _referralPercentage <= 1000, "Total fees too high");
        uint256 oldPercentage = referralPercentage;
        referralPercentage = _referralPercentage;
        emit ReferralPercentageUpdated(oldPercentage, _referralPercentage);
    }

    /**
     * @dev Set the round duration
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
     * @dev Add a new admin
     * @param _admin Address to add as admin
     */

    function addAdmin(address _admin) external onlyOwner {
        require(_admin != address(0), "Invalid admin address");
        require(!admins[_admin], "Already an admin");
        admins[_admin] = true;
        emit AdminAdded(_admin);
    }
    /**
     * @dev Remove an admin
     * @param _admin Address to remove from admins
     */

    function removeAdmin(address _admin) external onlyOwner {
        require(admins[_admin], "Not an admin");
        admins[_admin] = false;
        emit AdminRemoved(_admin);
    }
    /**
     * @dev Withdraw platform fees
     * @param amount Amount to withdraw (0 for all)
     */

    function withdrawPlatformFees(uint256 amount) external onlyOwner {
        uint256 withdrawAmount = amount == 0 ? totalPlatformFees : amount;
        require(withdrawAmount <= totalPlatformFees, "Insufficient platform fees");
        totalPlatformFees -= withdrawAmount;
        usdtToken.safeTransfer(owner(), withdrawAmount);
        emit PlatformFeesWithdrawn(owner(), withdrawAmount);
    }
    /**
     * @dev Get user reward information
     * @param user User address
     * @return pendingRewards Pending rewards to be claimed
     * @return claimedRewards Total rewards claimed
     * @return referralRewards Total referral rewards
     */

    function getUserRewards(address user)
        external
        view
        returns (uint256 pendingRewards, uint256 claimedRewards, uint256 referralRewards)
    {
        UserRewards storage rewards = userRewards[user];
        return (rewards.pendingRewards, rewards.claimedRewards, rewards.referralRewards);
    }
    /**
     * @dev Get user statistics
     * @param user User address
     * @return totalBets Total number of bets placed by user
     * @return totalBetAmount Total amount bet by user
     * @return totalWins Total number of wins by user
     * @return totalWinAmount Total amount won by user
     * @return totalLosses Total number of losses by user
     * @return totalReferrals Total number of referrals by user
     * @return totalReferralRewards Total referral rewards earned by user
     */

    function getUserStats(address user)
        external
        view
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
     * @dev Get top bettors by total bet volume
     * @param count Number of top bettors to return
     * @return topBettors Array of top bettor addresses
     * @return volumes Array of corresponding bet volumes
     */

    function getTopBettorsByVolume(uint256 count)
        external
        returns (address[] memory topBettors, uint256[] memory volumes)
    {
        // Create a temporary array to store all bettors
        address[] memory allBettors = new address[](roundUsers[currentRoundId].length);
        uint256 bettorCount = 0;
        // Collect all bettors
        for (uint256 i = 0; i < roundUsers[currentRoundId].length; i++) {
            address user = roundUsers[currentRoundId][i];
            if (userStats[user].totalBetAmount > 0) {
                allBettors[bettorCount] = user;
                bettorCount++;
            }
        }
        // Determine actual count to return
        uint256 resultCount = bettorCount < count ? bettorCount : count;
        topBettors = new address[](resultCount);
        volumes = new uint256[](resultCount);
        // Initialize result arrays
        for (uint256 i = 0; i < resultCount; i++) {
            topBettors[i] = allBettors[i];
            volumes[i] = userStats[allBettors[i]].totalBetAmount;
        }
        // Simple selection sort
        for (uint256 i = 0; i < resultCount; i++) {
            for (uint256 j = i + 1; j < bettorCount; j++) {
                if (userStats[allBettors[j]].totalBetAmount > volumes[i]) {
                    // Swap
                    address tempAddr = topBettors[i];
                    uint256 tempVolume = volumes[i];
                    topBettors[i] = allBettors[j];
                    volumes[i] = userStats[allBettors[j]].totalBetAmount;
                    allBettors[j] = tempAddr;
                    userStats[allBettors[j]].totalBetAmount = tempVolume;
                }
            }
        }
        return (topBettors, volumes);
    }
    /**
     * @dev Get top winners by total win amount
     * @param count Number of top winners to return
     * @return topWinners Array of top winner addresses
     * @return winAmounts Array of corresponding win amounts
     */

    function getTopWinners(uint256 count) external returns (address[] memory topWinners, uint256[] memory winAmounts) {
        // Create a temporary array to store all winners
        address[] memory allWinners = new address[](roundUsers[currentRoundId].length);
        uint256 winnerCount = 0;
        // Collect all winners
        for (uint256 i = 0; i < roundUsers[currentRoundId].length; i++) {
            address user = roundUsers[currentRoundId][i];
            if (userStats[user].totalWinAmount > 0) {
                allWinners[winnerCount] = user;
                winnerCount++;
            }
        }
        // Determine actual count to return
        uint256 resultCount = winnerCount < count ? winnerCount : count;
        topWinners = new address[](resultCount);
        winAmounts = new uint256[](resultCount);
        // Initialize result arrays
        for (uint256 i = 0; i < resultCount; i++) {
            topWinners[i] = allWinners[i];
            winAmounts[i] = userStats[allWinners[i]].totalWinAmount;
        }
        // Simple selection sort
        for (uint256 i = 0; i < resultCount; i++) {
            for (uint256 j = i + 1; j < winnerCount; j++) {
                if (userStats[allWinners[j]].totalWinAmount > winAmounts[i]) {
                    // Swap
                    address tempAddr = topWinners[i];
                    uint256 tempAmount = winAmounts[i];
                    topWinners[i] = allWinners[j];
                    winAmounts[i] = userStats[allWinners[j]].totalWinAmount;
                    allWinners[j] = tempAddr;
                    userStats[allWinners[j]].totalWinAmount = tempAmount;
                }
            }
        }
        return (topWinners, winAmounts);
    }
    /**
     * @dev Get top referrers by total referral rewards
     * @param count Number of top referrers to return
     * @return topReferrers Array of top referrer addresses
     * @return referralRewards Array of corresponding referral rewards
     */

    function getTopReferrers(uint256 count)
        external
        returns (address[] memory topReferrers, uint256[] memory referralRewards)
    {
        // Create a temporary array to store all referrers
        address[] memory allReferrers = new address[](roundUsers[currentRoundId].length);
        uint256 referrerCount = 0;
        // Collect all referrers
        for (uint256 i = 0; i < roundUsers[currentRoundId].length; i++) {
            address user = roundUsers[currentRoundId][i];
            if (userStats[user].totalReferralRewards > 0) {
                allReferrers[referrerCount] = user;
                referrerCount++;
            }
        }
        // Determine actual count to return
        uint256 resultCount = referrerCount < count ? referrerCount : count;
        topReferrers = new address[](resultCount);
        referralRewards = new uint256[](resultCount);
        // Initialize result arrays
        for (uint256 i = 0; i < resultCount; i++) {
            topReferrers[i] = allReferrers[i];
            referralRewards[i] = userStats[allReferrers[i]].totalReferralRewards;
        }
        // Simple selection sort
        for (uint256 i = 0; i < resultCount; i++) {
            for (uint256 j = i + 1; j < referrerCount; j++) {
                if (userStats[allReferrers[j]].totalReferralRewards > referralRewards[i]) {
                    // Swap
                    address tempAddr = topReferrers[i];
                    uint256 tempReward = referralRewards[i];
                    topReferrers[i] = allReferrers[j];
                    referralRewards[i] = userStats[allReferrers[j]].totalReferralRewards;
                    allReferrers[j] = tempAddr;
                    userStats[allReferrers[j]].totalReferralRewards = tempReward;
                }
            }
        }
        return (topReferrers, referralRewards);
    }

    /**
     * @dev Pause the contract
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @dev Unpause the contract
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    /**
     * @dev Emergency withdrawal function (only for emergency use)
     * @param token Token address to withdraw
     */
    function emergencyWithdraw(address token) external onlyOwner {
        IERC20 tokenContract = IERC20(token);
        uint256 balance = tokenContract.balanceOf(address(this));
        require(balance > 0, "No balance to withdraw");
        tokenContract.safeTransfer(owner(), balance);
        emit EmergencyWithdrawal(token, owner(), balance);
    }

    /**
     * @dev Get the number of bettors for a specific round
     * @param roundId Round ID
     * @return Number of unique bettors
     */
    function getRoundBettorCount(uint256 roundId) external view returns (uint256) {
        return roundUsers[roundId].length;
    }

    /**
     * @dev Get the total bet amount for a specific round
     * @param roundId Round ID
     * @return Total bet amount across all pools
     */
    function getRoundTotalBets(uint256 roundId) external view returns (uint256) {
        Round storage round = rounds[roundId];
        return round.smallPoolOddTotal + round.smallPoolEvenTotal + round.largePoolOddTotal + round.largePoolEvenTotal;
    }
    /**
     * @dev Calculate the win rate for a specific user
     * @param user User address
     * @return winRate Win rate as a percentage (multiplied by 100)
     */

    function getUserWinRate(address user) external view returns (uint256 winRate) {
        UserStats storage stats = userStats[user];
        uint256 totalGames = stats.totalWins + stats.totalLosses;
        if (totalGames == 0) {
            return 0;
        }
        // Return win rate as a percentage (multiplied by 100)
        return (stats.totalWins * 10000) / totalGames;
    }
    /**
     * @dev Calculate the profit/loss for a specific user
     * @param user User address
     * @return netProfit Net profit (positive) or loss (negative)
     * @return profitPercentage Profit/loss as a percentage of total bet amount (multiplied by 100)
     */

    function getUserProfitLoss(address user) external view returns (int256 netProfit, int256 profitPercentage) {
        UserStats storage stats = userStats[user];
        if (stats.totalBetAmount == 0) {
            return (0, 0);
        }
        // Calculate net profit (winnings - bets)
        netProfit = int256(stats.totalWinAmount) - int256(stats.totalBetAmount);
        // Calculate profit percentage
        profitPercentage = (netProfit * 10000) / int256(stats.totalBetAmount);
        return (netProfit, profitPercentage);
    }
}
