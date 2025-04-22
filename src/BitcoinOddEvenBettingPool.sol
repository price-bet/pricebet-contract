// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title BitcoinOddEvenBettingPool.sol
 * @dev A contract for betting on odd/even outcomes with two separate pools based on bet amount (upgradeable version)
 */
contract BitcoinOddEvenBettingPool is Initializable, PausableUpgradeable, OwnableUpgradeable, ReentrancyGuardUpgradeable {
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
        BETTING,
        LOCKED,
        RESULTED,
        SETTLED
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
        uint256 lockTime; // Round lock timestamp
        uint256 resultTime; // Result announcement timestamp
        uint256 settleTime; // Settlement time
        RoundState state; // Current round state
        uint256 smallPoolOddTotal; // Total ODD bets in SMALL pool
        uint256 smallPoolEvenTotal; // Total EVEN bets in SMALL pool
        uint256 largePoolOddTotal; // Total ODD bets in LARGE pool
        uint256 largePoolEvenTotal; // Total EVEN bets in LARGE pool
        BetType result; // Actual result: ODD or EVEN
        uint256 smallPoolWinnerCount; // Number of winners in SMALL pool
        uint256 largePoolWinnerCount; // Number of winners in LARGE pool
        bool isSettled; // Whether round is settled
    }

    // USDT token contract
    IERC20 public usdtToken;

    // Pool threshold: 100 USDT (in wei, 6 decimals for USDT)
    uint256 public constant POOL_THRESHOLD = 100 * 10 ** 6;

    // Platform fee percentage (5%)
    uint256 public feePercentage;
    uint256 public constant FEE_DENOMINATOR = 10000;

    // Referral reward percentage (2%)
    uint256 public referralPercentage;

    // Current round ID
    uint256 public currentRoundId;

    // Mapping of round information
    mapping(uint256 => Round) public rounds;

    // Mapping of user bets: roundId => user => bets[]
    mapping(uint256 => mapping(address => Bet[])) public userBets;

    // Mapping of round users: roundId => users[]
    mapping(uint256 => address[]) public roundUsers;

    // Events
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
    event ResultSubmitted(uint256 indexed roundId, BetType result);
    event RoundSettled(uint256 indexed roundId);
    event RewardClaimed(uint256 indexed roundId, address indexed user, uint256 amount);
    event ReferralRewardPaid(uint256 indexed roundId, address indexed referrer, address indexed bettor, uint256 amount);
    event FeePercentageUpdated(uint256 oldPercentage, uint256 newPercentage);
    event ReferralPercentageUpdated(uint256 oldPercentage, uint256 newPercentage);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * @dev Initializer function (replaces constructor)
     * @param _owner Address that will be set as the contract owner
     * @param _usdtToken USDT token contract address
     * @param _feePercentage Platform fee percentage (based on 10000)
     * @param _referralPercentage Referral reward percentage (based on 10000)
     */
    function initialize(address _owner, address _usdtToken, uint256 _feePercentage, uint256 _referralPercentage)
        external
        initializer
    {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        require(_usdtToken != address(0), "Invalid USDT token address");
        require(_feePercentage <= 1000, "Fee too high"); // Max 10%
        require(_referralPercentage <= 500, "Referral percentage too high"); // Max 5%
        require(_owner != address(0), "Invalid owner address");

        usdtToken = IERC20(_usdtToken);
        feePercentage = _feePercentage;
        referralPercentage = _referralPercentage;

        // Start the first round
        _createNewRound();
    }

    /**
     * @dev Create a new betting round
     */
    function _createNewRound() internal {
        currentRoundId++;

        uint256 startTime = block.timestamp;
        uint256 lockTime = startTime + 1 days; // Default betting period is 1 day
        uint256 resultTime = lockTime + 1 hours; // Result time is 1 hour after betting ends
        uint256 settleTime = resultTime + 1 hours; // Settlement time is 1 hour after result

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
     * @dev Place a bet on odd or even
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

        // Transfer USDT from user to contract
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

        // Process referral reward if applicable
        if (referrer != address(0) && referralPercentage > 0) {
            uint256 referralReward = (amount * referralPercentage) / FEE_DENOMINATOR;
            if (referralReward > 0) {
                usdtToken.safeTransfer(referrer, referralReward);
                emit ReferralRewardPaid(currentRoundId, referrer, msg.sender, referralReward);
            }
        }

        emit BetPlaced(currentRoundId, msg.sender, betType, amount, poolType, referrer);
    }

    /**
     * @dev Lock the current round, preventing further bets
     */
    function lockRound() external onlyOwner {
        Round storage round = rounds[currentRoundId];
        require(round.state == RoundState.BETTING, "Round is not in betting state");

        round.state = RoundState.LOCKED;
        round.lockTime = block.timestamp;

        emit RoundLocked(currentRoundId, block.timestamp);
    }

    /**
     * @dev Submit the result for the current round
     * @param result Result: 0=ODD, 1=EVEN
     */
    function submitResult(BetType result) external onlyOwner {
        Round storage round = rounds[currentRoundId];
        require(round.state == RoundState.LOCKED, "Round is not locked");
        require(block.timestamp >= round.resultTime, "Too early to submit result");

        round.state = RoundState.RESULTED;
        round.result = result;
        round.resultTime = block.timestamp;

        // Calculate winner counts
        address[] memory users = roundUsers[currentRoundId];
        for (uint256 i = 0; i < users.length; i++) {
            Bet[] memory bets = userBets[currentRoundId][users[i]];
            for (uint256 j = 0; j < bets.length; j++) {
                if (bets[j].betType == result) {
                    if (bets[j].poolType == PoolType.SMALL) {
                        round.smallPoolWinnerCount++;
                    } else {
                        round.largePoolWinnerCount++;
                    }
                }
            }
        }

        emit ResultSubmitted(currentRoundId, result);
    }

    /**
     * @dev Settle the current round and create a new one
     */
    function settleRound() external onlyOwner {
        Round storage round = rounds[currentRoundId];
        require(round.state == RoundState.RESULTED, "Round result not submitted");
        require(!round.isSettled, "Round already settled");
        require(block.timestamp >= round.settleTime, "Too early to settle round");

        round.state = RoundState.SETTLED;
        round.isSettled = true;

        emit RoundSettled(currentRoundId);

        // Create new round
        _createNewRound();
    }

    /**
     * @dev Claim rewards for a specific round
     * @param roundId Round ID to claim rewards for
     */
    function claimReward(uint256 roundId) external nonReentrant whenNotPaused {
        Round storage round = rounds[roundId];
        require(round.state == RoundState.SETTLED, "Round not settled yet");

        Bet[] storage bets = userBets[roundId][msg.sender];
        require(bets.length > 0, "No bets found for this round");

        uint256 totalReward = 0;

        for (uint256 i = 0; i < bets.length; i++) {
            if (!bets[i].claimed && bets[i].betType == round.result) {
                bets[i].claimed = true;

                uint256 reward;
                if (bets[i].poolType == PoolType.SMALL) {
                    // Calculate reward for SMALL pool
                    if (round.smallPoolWinnerCount > 0) {
                        uint256 totalPool = round.smallPoolOddTotal + round.smallPoolEvenTotal;
                        uint256 feeAmount = (totalPool * feePercentage) / FEE_DENOMINATOR;
                        uint256 rewardPool = totalPool - feeAmount;

                        // Distribute rewards proportionally to bet amount
                        uint256 winningBets =
                            (bets[i].betType == BetType.ODD) ? round.smallPoolOddTotal : round.smallPoolEvenTotal;

                        reward = (rewardPool * bets[i].amount) / winningBets;
                    }
                } else {
                    // Calculate reward for LARGE pool
                    if (round.largePoolWinnerCount > 0) {
                        uint256 totalPool = round.largePoolOddTotal + round.largePoolEvenTotal;
                        uint256 feeAmount = (totalPool * feePercentage) / FEE_DENOMINATOR;
                        uint256 rewardPool = totalPool - feeAmount;

                        // Distribute rewards proportionally to bet amount
                        uint256 winningBets =
                            (bets[i].betType == BetType.ODD) ? round.largePoolOddTotal : round.largePoolEvenTotal;

                        reward = (rewardPool * bets[i].amount) / winningBets;
                    }
                }

                totalReward += reward;
            }
        }

        require(totalReward > 0, "No rewards to claim");
        usdtToken.safeTransfer(msg.sender, totalReward);

        emit RewardClaimed(roundId, msg.sender, totalReward);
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
     * @return Round ID
     * @return Start time of the round
     * @return Lock time when betting ends
     * @return Result time
     * @return Settlement time
     * @return Current state of the round
     * @return Total amount bet on ODD in small pool
     * @return Total amount bet on EVEN in small pool
     * @return Total amount bet on ODD in large pool
     * @return Total amount bet on EVEN in large pool
     * @return Result of the round
     * @return Number of winners in small pool
     * @return Number of winners in large pool
     * @return Whether the round is settled
     */
    function getRoundInfo(uint256 roundId)
        external
        view
        returns (
            uint256,
            uint256,
            uint256,
            uint256,
            uint256,
            RoundState,
            uint256,
            uint256,
            uint256,
            uint256,
            BetType,
            uint256,
            uint256,
            bool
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
            round.smallPoolWinnerCount,
            round.largePoolWinnerCount,
            round.isSettled
        );
    }

    /**
     * @dev Get current round information
     * @return Round ID
     * @return Round start time
     * @return Lock time
     * @return Result time
     * @return Current state
     * @return Total ODD bets in SMALL pool
     * @return Total EVEN bets in SMALL pool
     * @return Total ODD bets in LARGE pool
     * @return Total EVEN bets in LARGE pool
     */
    function getCurrentRound()
        external
        view
        returns (
            uint256,
            uint256,
            uint256,
            uint256,
            RoundState,
            uint256,
            uint256,
            uint256,
            uint256
        )
    {
        Round storage round = rounds[currentRoundId];
        return (
            round.id,
            round.startTime,
            round.lockTime,
            round.resultTime,
            round.state,
            round.smallPoolOddTotal,
            round.smallPoolEvenTotal,
            round.largePoolOddTotal,
            round.largePoolEvenTotal
        );
    }

    /**
     * @dev Set the platform fee percentage
     * @param _feePercentage New fee percentage (based on 10000)
     */
    function setFeePercentage(uint256 _feePercentage) external onlyOwner {
        require(_feePercentage <= 1000, "Fee too high"); // Max 10%
        uint256 oldPercentage = feePercentage;
        feePercentage = _feePercentage;
        emit FeePercentageUpdated(oldPercentage, _feePercentage);
    }

    /**
     * @dev Set the referral reward percentage
     * @param _referralPercentage New referral percentage (based on 10000)
     */
    function setReferralPercentage(uint256 _referralPercentage) external onlyOwner {
        require(_referralPercentage <= 500, "Referral percentage too high"); // Max 5%
        uint256 oldPercentage = referralPercentage;
        referralPercentage = _referralPercentage;
        emit ReferralPercentageUpdated(oldPercentage, _referralPercentage);
    }

    /**
     * @dev Withdraw platform fees
     * @param amount Amount to withdraw
     */
    function withdrawFees(uint256 amount) external onlyOwner {
        usdtToken.safeTransfer(owner(), amount);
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
        tokenContract.safeTransfer(owner(), balance);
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
     * @return Total bet amount
     */
    function getRoundTotalBets(uint256 roundId) external view returns (uint256) {
        Round storage round = rounds[roundId];
        return round.smallPoolOddTotal + round.smallPoolEvenTotal + round.largePoolOddTotal + round.largePoolEvenTotal;
    }
}
