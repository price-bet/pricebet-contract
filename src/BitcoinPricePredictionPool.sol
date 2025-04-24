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
 *      This version uses bookkeeping for all rewards; users must claim rewards themselves.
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
    // Bookkeeping for rewards
    mapping(address => uint256) public claimableWinnerReward; // Winner's claimable reward
    mapping(address => uint256) public claimableWinnerReferralReward; // Winner's referrer reward
    mapping(address => uint256) public claimableReferralBetReward; // Referral bet reward
    uint256 public platformFee; // Accumulated platform fee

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
        bool claimed; // Whether the reward has been claimed (legacy, not used in new model)
        address referrer; // Referrer address
    }

    // Mappings for rounds and bets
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
    event RewardBooked(uint256 indexed roundId, address indexed user, uint256 amount, string rewardType);
    event RewardClaimed(address indexed user, uint256 amount);
    event PoolReplenished(uint256 amount, uint256 newBalance);
    event FinalRoundActivated(uint256 indexed roundId, uint256 activationTime);
    event PlatformFeeClaimed(address indexed to, uint256 amount);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        //TODO : uncomment when to mainnet
        //        _disableInitializers();
    }

    /**
     * @dev Initializer function (replaces constructor)
     * @param _owner Address that will be set as the contract owner
     * @param _usdtToken USDT token contract address
     * @param _initialPoolAmount Initial pool amount (in USDT's smallest unit)
     * @param _minBetAmount Minimum bet amount
     */
    function initialize(address _owner, address _usdtToken, uint256 _initialPoolAmount, uint256 _minBetAmount)
        external
        initializer
    {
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

        // Transfer initial pool from deployer to contract
        usdtToken.safeTransferFrom(msg.sender, address(this), initialPoolAmount);
        poolBalance = initialPoolAmount;

        emit PoolInitialized(initialPoolAmount, launchTimestamp);

        // Start the first round
        startNewRound();
    }

    /**
     * @dev Start a new prediction round, only owner or contract can start.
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
     * @dev Place a bet in the current round.
     * @param _predictedPrice The predicted price (multiplied by 100)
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
            uint256 diff = userPredictedPrice > _resultPrice
                ? userPredictedPrice - _resultPrice
                : _resultPrice - userPredictedPrice;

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
     * @dev Settle and distribute rewards for a round according to Pool 1 scheme.
     *      - 70% of the pool is distributed equally among all winners.
     *      - Each winner's referrer (if exists) gets 5% of the pool (unique, no double counting).
     *      - All referrers get 5% of the total bets they referred in this round.
     *      - The remaining pool balance goes to the platform (accumulated as platformFee).
     *      No tokens are transferred in this function; only bookkeeping.
     * @param _roundId The round to settle and record rewards for.
     */
    function settleAndDistribute(uint256 _roundId) external onlyOwner nonReentrant {
        Round storage round = rounds[_roundId];

        require(round.status == RoundStatus.RESULTED, "Round not resulted");
        require(round.totalBets > 0, "No bets to settle");

        uint256 pool = initialPoolAmount + round.totalBets;
        // 1. Find all winners for this round
        address[] memory winners = priceToUsers[_roundId][round.resultPrice];
        uint256 winnerCount = winners.length;
        require(winnerCount > 0, "No winners to distribute");

        // 2. Calculate winner reward: 70% of pool, split equally
        uint256 winnerTotalReward = (pool * WINNER_PERCENTAGE) / 100;
        uint256 winnerRewardEach = winnerTotalReward / winnerCount;
        // 3. Record rewards for winners
        for (uint256 i = 0; i < winnerCount; i++) {
            claimableWinnerReward[winners[i]] += winnerRewardEach;
            emit RewardBooked(_roundId, winners[i], winnerRewardEach, "Winner");
        }

        // 4. Each winner's referrer (if unique) gets 5% of pool
        uint256 totalWinnerRefReward = 0;
        address[] memory winnerReferrers = new address[](winnerCount);
        for (uint256 i = 0; i < winnerCount; i++) {
            winnerReferrers[i] = bets[_roundId][winners[i]].referrer;
        }
        for (uint256 i = 0; i < winnerCount; i++) {
            address referrer = winnerReferrers[i];
            if (referrer != address(0)) {
                // Check if already paid
                bool alreadyPaid = false;
                for (uint256 j = 0; j < i; j++) {
                    if (winnerReferrers[j] == referrer) {
                        alreadyPaid = true;
                        break;
                    }
                }
                if (!alreadyPaid) {
                    uint256 refReward = (pool * REFERRAL_PERCENTAGE) / 100;
                    claimableWinnerReferralReward[referrer] += refReward;
                    totalWinnerRefReward += refReward;
                    emit RewardBooked(_roundId, referrer, refReward, "WinnerReferral");
                }
            }
        }
        // 5. All unique referrers and their total referred bets
        address[] memory refAddrList = new address[](round.totalBettors);
        uint256[] memory refBetSum = new uint256[](round.totalBettors);
        uint256 uniqueRefCount = 0;
        address[] memory bettors = roundBettors[_roundId];
        for (uint256 i = 0; i < bettors.length; i++) {
            address ref = bets[_roundId][bettors[i]].referrer;
            uint256 amt = bets[_roundId][bettors[i]].amount;
            if (ref != address(0)) {
                bool found = false;
                for (uint256 j = 0; j < uniqueRefCount; j++) {
                    if (refAddrList[j] == ref) {
                        refBetSum[j] += amt;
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

        uint256 totalReferralRewards = 0;
        for (uint256 i = 0; i < uniqueRefCount; i++) {
            uint256 refReward = (refBetSum[i] * REFERRAL_PERCENTAGE) / 100;
            if (refReward > 0) {
                claimableReferralBetReward[refAddrList[i]] += refReward;
                totalReferralRewards += refReward;
                emit RewardBooked(_roundId, refAddrList[i], refReward, "ReferralBet");
            }
        }
        // 6. Platform fee: remaining balance goes to platformFee
        uint256 distributed = winnerTotalReward + totalWinnerRefReward + totalReferralRewards;
        if (pool > distributed) {
            uint256 fee = pool - distributed;
            platformFee += fee;
        }
    }

    /**
     * @dev Users can claim all accumulated rewards (winner, winner referral, referral bet).
     *      This function transfers the total available rewards to the user and resets their bookkeeping balances.
     */
    function claimAllRewards() external nonReentrant {
        uint256 total = claimableWinnerReward[msg.sender] + claimableWinnerReferralReward[msg.sender]
            + claimableReferralBetReward[msg.sender];
        require(total > 0, "No rewards to claim");
        claimableWinnerReward[msg.sender] = 0;
        claimableWinnerReferralReward[msg.sender] = 0;
        claimableReferralBetReward[msg.sender] = 0;
        usdtToken.safeTransfer(msg.sender, total);
        emit RewardClaimed(msg.sender, total);
    }
    /**
     * @dev Platform owner claims accumulated platform fee.
     * @param to Address to receive the platform fee.
     */

    function claimPlatformFee(address to) external onlyOwner nonReentrant {
        require(platformFee > 0, "No platform fee");
        uint256 fee = platformFee;
        platformFee = 0;
        usdtToken.safeTransfer(to, fee);
        emit PlatformFeeClaimed(to, fee);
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
