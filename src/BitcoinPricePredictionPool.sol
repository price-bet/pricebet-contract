// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
/**
 * @title BitcoinPricePredictionPool
 * @dev A contract for predicting Bitcoin price with a reward pool (upgradeable version)
 */
contract BitcoinPricePredictionPool is
    Initializable,
    PausableUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable
{
    using SafeERC20 for IERC20;

    // USDT token contract
    IERC20 public usdtToken;

    // State variables
    uint256 public minBetAmount; // Minimum bet amount (1 USDT, with corresponding decimals)
    uint256 public poolBalance; // Total pool balance
    uint256 public initialPoolAmount; // Initial pool amount
    uint256 public currentRoundId; // Current round ID
    uint256 public launchTimestamp; // Contract launch timestamp
    uint256 public constant MAX_DURATION_DAYS = 200; // Maximum running days
    uint256 public constant SECONDS_PER_DAY = 86400; // Seconds per day

    // Reward distribution percentages
    uint256 public constant WINNER_PERCENTAGE = 70; // Winners get 70% of the pool
    uint256 public constant REFERRAL_PERCENTAGE = 5; // Referral reward is 5%

    // Round status enum
    enum RoundStatus {
        BETTING,
        WAITING,
        RESULTED,
        CANCELLED
    }

    // Round information structure
    struct Round {
        uint256 id; // Round ID
        uint256 startTime; // Start time
        uint256 endBettingTime; // End of betting time
        uint256 resultTime; // Result announcement time
        uint256 settleTime; // Settlement time
        uint256 totalBets; // Total bet amount
        uint256 totalBettors; // Total number of bettors
        uint256 resultPrice; // Result price (integer multiplied by 100, e.g., 8797656 means 87976.56)
        bool hasWinner; // Whether there is a winner
        uint256 winnerCount; // Number of winners
        RoundStatus status; // Round status
        bool isLastRound; // Whether it's the last round (approaching 200 days)
        bool isClosestMode; // Whether it's in closest match mode
    }

    // User bet information structure
    struct Bet {
        uint256 amount; // Bet amount
        uint256 predictedPrice; // Predicted price
        bool claimed; // Whether the reward has been claimed
        address referrer; // Referrer address
    }

    // Mappings
    mapping(uint256 => Round) public rounds; // Round ID => Round info
    mapping(uint256 => mapping(address => Bet)) public bets; // Round ID => User address => Bet info
    mapping(uint256 => mapping(uint256 => address[])) public priceToUsers; // Round ID => Predicted price => User addresses
    mapping(uint256 => address[]) public roundBettors; // Round ID => Bettor addresses
    mapping(uint256 => uint256) public closestPriceDiff; // Round ID => Closest price difference
    mapping(uint256 => uint256) public closestPrice; // Round ID => Closest predicted price

    // Events
    event PoolInitialized(uint256 amount, uint256 timestamp);
    event RoundStarted(uint256 indexed roundId, uint256 startTime, uint256 endBettingTime, uint256 resultTime);
    event BetPlaced(
        uint256 indexed roundId, address indexed user, uint256 amount, uint256 predictedPrice, address referrer
    );
    event RoundResulted(uint256 indexed roundId, uint256 resultPrice, bool hasWinner, uint256 winnerCount);
    event RewardClaimed(uint256 indexed roundId, address indexed user, uint256 amount, bool isWinner);
    event ReferralRewardPaid(uint256 indexed roundId, address indexed referrer, address indexed bettor, uint256 amount);
    event PoolReplenished(uint256 amount, uint256 newBalance);
    event FinalRoundActivated(uint256 indexed roundId, uint256 activationTime);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * @dev Initializer function (replaces constructor)
     * @param _owner Address that will be set as the contract owner
     * @param _usdtToken USDT token contract address
     * @param _initialPoolAmount Initial pool amount (in USDT's smallest unit)
     * @param _minBetAmount Minimum bet amount
     */
    function initialize(
        address _owner,
        address _usdtToken,
        uint256 _initialPoolAmount,
        uint256 _minBetAmount
    ) external initializer {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        require(_usdtToken != address(0), "Invalid USDT token address");
        require(_initialPoolAmount >= 2000 * 10 ** 6, "Initial pool must be at least 2000 USDT");
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");
        require(_owner != address(0), "Invalid owner address");

        usdtToken = IERC20(_usdtToken);
        initialPoolAmount = _initialPoolAmount;
        minBetAmount = _minBetAmount;
        launchTimestamp = block.timestamp;

        // Ensure the contract has enough USDT allowance
        usdtToken.safeTransferFrom(msg.sender, address(this), initialPoolAmount);
        poolBalance = initialPoolAmount;

        emit PoolInitialized(initialPoolAmount, launchTimestamp);

        // Start the first round
        startNewRound();
    }

    /**
     * @dev Start a new prediction round
     */
    function startNewRound() public {
        // Only the owner or the contract itself can start a new round
        if (msg.sender != owner() && msg.sender != address(this)) {
            revert("Not authorized");
        }

        // If not the first round, ensure the previous round has ended
        if (currentRoundId > 0) {
            Round storage lastRound = rounds[currentRoundId];
            require(
                lastRound.status == RoundStatus.RESULTED || lastRound.status == RoundStatus.CANCELLED
                    || block.timestamp > lastRound.settleTime,
                "Previous round not finished"
            );
        }

        currentRoundId++;

        uint256 startTime = block.timestamp;
        uint256 endBettingTime = startTime + 15 minutes; // 15 minutes for betting
        uint256 resultTime = endBettingTime + 2 hours; // Result time is 2 hours after betting ends
        uint256 settleTime = resultTime + 15 minutes; // Settlement time is 15 minutes after result

        // Check if approaching 200-day limit
        bool isLastRound = false;
        if (block.timestamp - launchTimestamp > (MAX_DURATION_DAYS - 10) * SECONDS_PER_DAY) {
            isLastRound = true;
        }

        // Create new round
        rounds[currentRoundId] = Round({
            id: currentRoundId,
            startTime: startTime,
            endBettingTime: endBettingTime,
            resultTime: resultTime,
            settleTime: settleTime,
            totalBets: 0,
            totalBettors: 0,
            resultPrice: 0,
            hasWinner: false,
            winnerCount: 0,
            status: RoundStatus.BETTING,
            isLastRound: isLastRound,
            isClosestMode: isLastRound && currentRoundId > 1 && !rounds[currentRoundId - 1].hasWinner
        });

        if (isLastRound) {
            emit FinalRoundActivated(currentRoundId, block.timestamp);
        }

        emit RoundStarted(currentRoundId, startTime, endBettingTime, resultTime);
    }

    /**
     * @dev Place a bet
     * @param _predictedPrice Predicted price (integer multiplied by 100)
     * @param _referrer Referrer address (zero address if no referrer)
     */
    function placeBet(uint256 _predictedPrice, address _referrer) external nonReentrant whenNotPaused {
        Round storage round = rounds[currentRoundId];

        // Check betting conditions
        require(block.timestamp >= round.startTime, "Betting not started");
        require(block.timestamp <= round.endBettingTime, "Betting period ended");
        require(round.status == RoundStatus.BETTING, "Round not in betting status");

        // Validate referrer address
        if (_referrer != address(0)) {
            require(_referrer != msg.sender, "Cannot refer yourself");
        }

        // Check if user has already placed a bet
        require(bets[currentRoundId][msg.sender].amount == 0, "Already placed bet for this round");

        // Transfer USDT to the contract
        usdtToken.safeTransferFrom(msg.sender, address(this), minBetAmount);

        // Record bet information
        bets[currentRoundId][msg.sender] =
            Bet({amount: minBetAmount, predictedPrice: _predictedPrice, claimed: false, referrer: _referrer});

        // Update price to users mapping
        priceToUsers[currentRoundId][_predictedPrice].push(msg.sender);

        // Add user to round bettors list
        roundBettors[currentRoundId].push(msg.sender);

        // Update round information
        round.totalBets += minBetAmount;
        round.totalBettors++;
        poolBalance += minBetAmount;

        // If there's a referrer, handle the referral reward
        if (_referrer != address(0)) {
            uint256 referralReward = (minBetAmount * REFERRAL_PERCENTAGE) / 100;
            if (referralReward > 0) {
                usdtToken.safeTransfer(_referrer, referralReward);
                emit ReferralRewardPaid(currentRoundId, _referrer, msg.sender, referralReward);
            }
        }

        emit BetPlaced(currentRoundId, msg.sender, minBetAmount, _predictedPrice, _referrer);

        // If betting time has ended, update round status
        if (block.timestamp > round.endBettingTime) {
            round.status = RoundStatus.WAITING;
        }
    }

    /**
     * @dev Set the round result (only callable by owner)
     * @param _roundId Round ID
     * @param _resultPrice Result price (integer multiplied by 100)
     */
    function setRoundResult(uint256 _roundId, uint256 _resultPrice) external onlyOwner whenNotPaused {
        Round storage round = rounds[_roundId];

        require(round.status == RoundStatus.BETTING || round.status == RoundStatus.WAITING, "Invalid round status");
        require(block.timestamp >= round.resultTime, "Too early to set result");
        require(_resultPrice > 0, "Invalid result price");

        round.resultPrice = _resultPrice;
        round.status = RoundStatus.RESULTED;

        // Check if anyone guessed correctly
        address[] memory winners = priceToUsers[_roundId][_resultPrice];
        round.winnerCount = winners.length;
        round.hasWinner = winners.length > 0;

        // If it's the last round and no one guessed correctly, use closest mode
        if (round.isLastRound && !round.hasWinner && round.isClosestMode) {
            findClosestPrediction(_roundId, _resultPrice);
        }

        emit RoundResulted(_roundId, _resultPrice, round.hasWinner, round.winnerCount);

        // If the current round has ended, start a new round
        if (_roundId == currentRoundId && block.timestamp >= round.settleTime) {
            startNewRound();
        }
    }

    /**
     * @dev Find the closest prediction (for the last round)
     * @param _roundId Round ID
     * @param _resultPrice Result price
     */
    function findClosestPrediction(uint256 _roundId, uint256 _resultPrice) internal {
        uint256 closestDiff = type(uint256).max;
        uint256 predictedPrice = 0;

        // Iterate through all bettors
        address[] memory bettors = roundBettors[_roundId];
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            uint256 userPredictedPrice = bets[_roundId][bettor].predictedPrice;

            // Calculate difference
            uint256 diff;
            if (userPredictedPrice > _resultPrice) {
                diff = userPredictedPrice - _resultPrice;
            } else {
                diff = _resultPrice - userPredictedPrice;
            }

            // Update closest value
            if (diff < closestDiff) {
                closestDiff = diff;
                predictedPrice = userPredictedPrice;
            }
        }

        closestPriceDiff[_roundId] = closestDiff;
        closestPrice[_roundId] = predictedPrice;
    }

    /**
     * @dev Claim reward
     * @param _roundId Round ID
     */
    function claimReward(uint256 _roundId) external nonReentrant whenNotPaused {
        Round storage round = rounds[_roundId];
        Bet storage userBet = bets[_roundId][msg.sender];

        require(round.status == RoundStatus.RESULTED, "Round not resulted yet");
        require(userBet.amount > 0, "No bet placed");
        require(!userBet.claimed, "Already claimed");

        uint256 rewardAmount = 0;
        bool isWinner = false;

        // Calculate reward
        if (round.hasWinner) {
            // Regular mode: exact match
            if (userBet.predictedPrice == round.resultPrice) {
                isWinner = true;
                uint256 totalWinnerPool = (poolBalance * WINNER_PERCENTAGE) / 100;
                rewardAmount = totalWinnerPool / round.winnerCount;
            }
        } else if (round.isLastRound && round.isClosestMode) {
            // Last round closest mode
            if (userBet.predictedPrice == closestPrice[_roundId]) {
                isWinner = true;
                uint256 totalWinnerPool = (poolBalance * WINNER_PERCENTAGE) / 100;
                // Calculate how many people guessed the closest price
                uint256 closestWinnerCount = 0;
                address[] memory bettors = roundBettors[_roundId];
                for (uint256 i = 0; i < bettors.length; i++) {
                    if (bets[_roundId][bettors[i]].predictedPrice == closestPrice[_roundId]) {
                        closestWinnerCount++;
                    }
                }
                rewardAmount = totalWinnerPool / closestWinnerCount;
            }
        }

        // Mark as claimed
        userBet.claimed = true;

        // If winner, pay the reward
        if (isWinner && rewardAmount > 0) {
            // Update pool balance
            poolBalance -= rewardAmount;

            // Transfer to user
            usdtToken.safeTransfer(msg.sender, rewardAmount);

            // If there's a referrer, pay referral reward
            if (userBet.referrer != address(0)) {
                uint256 referralReward = (rewardAmount * REFERRAL_PERCENTAGE) / 100;
                if (referralReward > 0 && poolBalance >= referralReward) {
                    poolBalance -= referralReward;
                    usdtToken.safeTransfer(userBet.referrer, referralReward);
                    emit ReferralRewardPaid(_roundId, userBet.referrer, msg.sender, referralReward);
                }
            }
        }

        emit RewardClaimed(_roundId, msg.sender, rewardAmount, isWinner);
    }

    /**
     * @dev Replenish the pool (only callable by owner)
     * @param _amount Amount to add
     */
    function replenishPool(uint256 _amount) external onlyOwner whenNotPaused {
        require(_amount > 0, "Amount must be greater than 0");
        usdtToken.safeTransferFrom(msg.sender, address(this), _amount);

        poolBalance += _amount;
        if (_amount > initialPoolAmount) {
            initialPoolAmount = _amount;
        }

        emit PoolReplenished(_amount, poolBalance);
    }

    /**
     * @dev Set minimum bet amount (only callable by owner)
     * @param _minBetAmount New minimum bet amount
     */
    function setMinBetAmount(uint256 _minBetAmount) external onlyOwner whenNotPaused {
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");
        minBetAmount = _minBetAmount;
    }

    /**
     * @dev Cancel the current round (for emergency use, only callable by owner)
     */
    function cancelCurrentRound() external onlyOwner {
        Round storage round = rounds[currentRoundId];
        require(round.status == RoundStatus.BETTING || round.status == RoundStatus.WAITING, "Cannot cancel this round");

        round.status = RoundStatus.CANCELLED;

        // Refund all bets
        address[] memory bettors = roundBettors[currentRoundId];
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            uint256 betAmount = bets[currentRoundId][bettor].amount;
            if (betAmount > 0) {
                poolBalance -= betAmount;
                usdtToken.safeTransfer(bettor, betAmount);
            }
        }

        // Start a new round
        startNewRound();
    }

    /**
     * @dev Pause the contract (only callable by owner)
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @dev Unpause the contract (only callable by owner)
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    /**
     * @dev Get current round information
     * @return id Round ID
     * @return startTime Round start time
     * @return endBettingTime End of betting period
     * @return resultTime Time when result will be announced
     * @return totalBets Total bet amount in this round
     * @return totalBettors Number of bettors in this round
     * @return status Current round status
     * @return isLastRound Whether this is the last round
     * @return isClosestMode Whether closest prediction mode is active
     */
    function getCurrentRound()
        external
        view
        returns (
            uint256 id,
            uint256 startTime,
            uint256 endBettingTime,
            uint256 resultTime,
            uint256 totalBets,
            uint256 totalBettors,
            RoundStatus status,
            bool isLastRound,
            bool isClosestMode
        )
    {
        Round storage round = rounds[currentRoundId];
        return (
            round.id,
            round.startTime,
            round.endBettingTime,
            round.resultTime,
            round.totalBets,
            round.totalBettors,
            round.status,
            round.isLastRound,
            round.isClosestMode
        );
    }

    /**
     * @dev Get user's bet information for a specific round
     * @param _roundId Round ID
     * @param _user User address
     * @return amount Bet amount
     * @return predictedPrice Predicted price
     * @return claimed Whether reward has been claimed
     * @return referrer Referrer address
     */
    function getUserBet(uint256 _roundId, address _user)
        external
        view
        returns (uint256 amount, uint256 predictedPrice, bool claimed, address referrer)
    {
        Bet storage userBet = bets[_roundId][_user];
        return (userBet.amount, userBet.predictedPrice, userBet.claimed, userBet.referrer);
    }

    /**
     * @dev Check if the contract is nearing the 200-day deadline
     * @return Whether nearing deadline
     */
    function isNearingDeadline() external view returns (bool) {
        return (block.timestamp - launchTimestamp > (MAX_DURATION_DAYS - 10) * SECONDS_PER_DAY);
    }

    /**
     * @dev Get the number of days the contract has been running
     * @return Number of days
     */
    function getContractRunDays() external view returns (uint256) {
        return (block.timestamp - launchTimestamp) / SECONDS_PER_DAY;
    }

    /**
     * @dev Get the number of bettors for a specific round
     * @param _roundId Round ID
     * @return Number of bettors
     */
    function getRoundBettorCount(uint256 _roundId) external view returns (uint256) {
        return roundBettors[_roundId].length;
    }

    /**
     * @dev Get the number of bettors for a specific price
     * @param _roundId Round ID
     * @param _price Predicted price
     * @return Number of bettors
     */
    function getPriceBettorCount(uint256 _roundId, uint256 _price) external view returns (uint256) {
        return priceToUsers[_roundId][_price].length;
    }
}
