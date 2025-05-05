// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IVault} from "../interfaces/IVault.sol";
import {IBitcoinPricePredictionPool} from "../interfaces/IBitcoinPricePredictionPool.sol";
import {BitcoinPricePredictionPoolStorage} from "../storage/BitcoinPricePredictionPoolStorage.sol";
/**
 * @title BitcoinPricePredictionPool
 * @notice Bitcoin price prediction pool with batch betting, reward distribution, and Vault-based asset management.
 * @dev All asset custody, deposit, unlock, and withdrawal are handled by the Vault contract.
 *      All events, enums, structs, and mappings are declared in the Storage contract.
 */

contract BitcoinPricePredictionPool is
    Initializable,
    PausableUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuardUpgradeable,
    IBitcoinPricePredictionPool,
    BitcoinPricePredictionPoolStorage // <--- Make storage visible!
{
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {}

    /**
     * @notice Initializer function (replaces constructor).
     * @param _owner The contract owner.
     * @param _vault Vault contract address for asset custody.
     * @param _usdtToken USDT token contract address.
     * @param _initialPoolAmount Initial pool amount (in USDT's smallest unit).
     * @param _minBetAmount Minimum bet amount.
     */
    function initialize(
        address _owner,
        address _vault,
        address _usdtToken,
        uint256 _initialPoolAmount,
        uint256 _minBetAmount
    ) external initializer {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        require(_usdtToken != address(0), "Invalid USDT token address");
        require(_vault != address(0), "Invalid vault address");
        require(_initialPoolAmount >= 2000 * 10 ** 6, "Initial pool must be at least 2000 USDT");
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");
        require(_owner != address(0), "Invalid owner address");

        usdtToken = IERC20(_usdtToken);
        initialPoolAmount = _initialPoolAmount;
        minBetAmount = _minBetAmount;
        launchTimestamp = block.timestamp;
        maxBetsPerRound = 20;
        pricePredictionVault = IVault(_vault);

        emit PoolInitialized(_initialPoolAmount, launchTimestamp);

        // Optionally: start the first round here, or let admin call it later
        _startNewRound();
    }

    /// @notice Deploy the Vault contract.
    function _deployVault(address underlyingToken, address vault_) internal {
        pricePredictionVault = IVault(vault_);
        pricePredictionVault.initialize(underlyingToken, address(this));
        emit VaultCreated(underlyingToken, vault_);
    }

    /// @notice Deploy the pricePredictionVault contract.
    function deployVault(address token_, address vault_) external onlyOwner whenNotPaused {
        _deployVault(token_, vault_);
    }

    /**
     * @notice Set the maximum number of bets per user per round (onlyOwner).
     * @param _maxBets New maximum bets per round.
     */
    function setMaxBetsPerRound(uint256 _maxBets) external onlyOwner {
        require(_maxBets > 0 && _maxBets <= 100, "Invalid max bets");
        maxBetsPerRound = _maxBets;
        emit MaxBetsPerRoundChanged(_maxBets);
    }

    /**
     * @notice Start a new prediction round, only owner or contract can start.
     */
    function startNewRound() external onlyOwner {
        _startNewRound();
    }

    /**
     * @notice Start a new prediction round for internal use.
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
            totalBetCount: 0,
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
     * @notice Batch place bets in the current round. Each bet is for minBetAmount, with a different predicted price.
     *         All USDT is deposited to the pricePredictionVault, not held by this contract.
     * @param _predictedPrices Array of predicted prices (length = number of bets).
     * @param _referrer Referrer address (zero address if no referrer).
     */
    function placeBets(uint256[] calldata _predictedPrices, address _referrer) external nonReentrant whenNotPaused {
        Round storage round = rounds[currentRoundId];

        require(block.timestamp >= round.startTime, "Betting not started");
        require(block.timestamp <= round.endBettingTime, "Betting period ended");
        require(round.status == RoundStatus.BETTING, "Round not in betting status");
        require(_predictedPrices.length > 0, "No bets");
        require(_predictedPrices.length <= maxBetsPerRound, "Exceeds max bets per tx");

        if (_referrer != address(0)) {
            require(_referrer != msg.sender, "Cannot refer yourself");
        }

        uint256 alreadyBetCount = bets[currentRoundId][msg.sender].length;
        require(alreadyBetCount + _predictedPrices.length <= maxBetsPerRound, "Exceeds max bets per round");

        uint256 totalAmount = minBetAmount * _predictedPrices.length;
        IERC20(usdtToken).approve(address(pricePredictionVault), totalAmount);
        pricePredictionVault.deposit(msg.sender, totalAmount);

        // Record referrer if this is the user's first bet
        if (userReferrers[msg.sender] == address(0) && _referrer != address(0)) {
            userReferrers[msg.sender] = _referrer;
        }
        address fixedReferrer = userReferrers[msg.sender];
        // Update user statistics for bets
        userStats[msg.sender].totalBets += _predictedPrices.length;
        userStats[msg.sender].totalBetAmount += totalAmount;
        for (uint256 i = 0; i < _predictedPrices.length; i++) {
            bets[currentRoundId][msg.sender].push(
                Bet({amount: minBetAmount, predictedPrice: _predictedPrices[i], claimed: false, referrer: fixedReferrer})
            );
            priceToUsers[currentRoundId][_predictedPrices[i]].push(msg.sender);
            roundBettors[currentRoundId].push(msg.sender);

            emit BetPlaced(currentRoundId, msg.sender, minBetAmount, _predictedPrices[i], fixedReferrer);
        }
        round.totalBets += totalAmount;
        round.totalBetCount += _predictedPrices.length;
        // Process referral reward using the recorded referrer only (if set and not zero)
        if (fixedReferrer != address(0) && REFERRAL_PERCENTAGE > 0) {
            uint256 referralReward = (totalAmount * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
            if (referralReward > 0) {
                userRewards[fixedReferrer].referralRewards += referralReward;
                userRewards[fixedReferrer].pendingRewards += referralReward;
                userStats[fixedReferrer].totalReferrals += _predictedPrices.length;
                userStats[fixedReferrer].totalReferralRewards += referralReward;
                emit ReferralRewardPaid(fixedReferrer, msg.sender, referralReward);
            }
        }

        if (block.timestamp > round.endBettingTime) {
            round.status = RoundStatus.LOCKED;
        }
    }

    /**
     * @notice Set the round result (only callable by owner).
     * @param _roundId Round ID.
     * @param _resultPrice Result price (integer multiplied by 100).
     */
    function setRoundResult(uint256 _roundId, uint256 _resultPrice) external onlyOwner whenNotPaused {
        Round storage round = rounds[_roundId];

        require(round.status == RoundStatus.BETTING || round.status == RoundStatus.LOCKED, "Invalid round status");
        require(block.timestamp >= round.resultTime, "Too early to set result");
        require(_resultPrice > 0, "Invalid result price");

        round.resultPrice = _resultPrice;
        round.status = RoundStatus.RESULTED;

        address[] memory winners = priceToUsers[_roundId][_resultPrice];
        round.winnerCount = winners.length;
        round.hasWinner = winners.length > 0;

        if (round.isLastRound && !round.hasWinner && round.isClosestMode) {
            findClosestPrediction(_roundId, _resultPrice);
        }

        emit RoundResulted(_roundId, _resultPrice, round.hasWinner, round.winnerCount);

        if (_roundId == currentRoundId && block.timestamp >= round.settleTime) {
            _startNewRound();
        }
    }

    /**
     * @notice Find the closest prediction (for the last round).
     * @param _roundId Round ID.
     * @param _resultPrice Result price.
     */
    function findClosestPrediction(uint256 _roundId, uint256 _resultPrice) internal {
        uint256 closestDiff = type(uint256).max;
        uint256 predictedPrice = 0;

        address[] memory bettors = roundBettors[_roundId];
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            Bet[] storage userBets = bets[_roundId][bettor];
            for (uint256 j = 0; j < userBets.length; j++) {
                uint256 userPredictedPrice = userBets[j].predictedPrice;
                uint256 diff = userPredictedPrice > _resultPrice
                    ? userPredictedPrice - _resultPrice
                    : _resultPrice - userPredictedPrice;
                if (diff < closestDiff) {
                    closestDiff = diff;
                    predictedPrice = userPredictedPrice;
                }
            }
        }
        closestPriceDiff[_roundId] = closestDiff;
        closestPrice[_roundId] = predictedPrice;
    }

    /**
     * @notice Settle and distribute rewards for a round according to Pool 1 scheme.
     *         All rewards are unlocked in the Vault via unlockBet.
     * @param _roundId The round to settle and record rewards for.
     */
    function settleAndDistribute(uint256 _roundId) external onlyOwner nonReentrant {
        Round storage round = rounds[_roundId];

        require(round.status == RoundStatus.RESULTED, "Round not resulted");
        require(round.totalBets > 0, "No bets to settle");

        uint256 pool = initialPoolAmount + round.totalBets;

        // 获取实际金库余额
        uint256 actualVaultBalance = IERC20(usdtToken).balanceOf(address(pricePredictionVault));

        // 使用 Forge 的 console.log 打印两个比较的值
        console.log("Round ID:", _roundId);
        console.log("Theoretical Pool Amount:", pool);
        console.log("Actual Vault Balance:", actualVaultBalance);

        address[] memory winners = priceToUsers[_roundId][round.resultPrice];
        uint256 winnerBetCount = winners.length;
        require(winnerBetCount > 0, "No winners to distribute");

        // Ensure total distribution doesn't exceed 100%
        uint256 totalPercentage = (getWinnerPercentage() + REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        require(totalPercentage <= 100, "Distribution percentages exceed 100%");
        uint256 winnerTotalReward = (pool * getWinnerPercentage()) / PERCENTAGE_DENOMINATOR;
        uint256 winnerRewardEach = winnerTotalReward / winnerBetCount;
        for (uint256 i = 0; i < winnerBetCount; i++) {
            claimableWinnerReward[winners[i]] += winnerRewardEach;
            pricePredictionVault.unlockBet(winners[i], winnerRewardEach);
            // Update user statistics for wins
            userStats[winners[i]].totalWins += 1;
            userStats[winners[i]].totalWinAmount += winnerRewardEach;
            emit RewardBooked(_roundId, winners[i], winnerRewardEach, "Winner");
        }

        uint256 totalWinnerRefReward = 0;
        address[] memory winnerReferrers = new address[](winnerBetCount);
        for (uint256 i = 0; i < winnerBetCount; i++) {
            address winner = winners[i];
            Bet[] storage userBets = bets[_roundId][winner];
            address referrer = address(0);
            for (uint256 j = 0; j < userBets.length; j++) {
                if (userBets[j].predictedPrice == round.resultPrice) {
                    referrer = userBets[j].referrer;
                    break;
                }
            }
            winnerReferrers[i] = referrer;
        }
        for (uint256 i = 0; i < winnerBetCount; i++) {
            address referrer = winnerReferrers[i];
            if (referrer != address(0)) {
                bool alreadyPaid = false;
                for (uint256 j = 0; j < i; j++) {
                    if (winnerReferrers[j] == referrer) {
                        alreadyPaid = true;
                        break;
                    }
                }
                if (!alreadyPaid) {
                    uint256 refReward = (pool * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
                    claimableWinnerReferralReward[referrer] += refReward;
                    pricePredictionVault.unlockBet(referrer, refReward);
                    totalWinnerRefReward += refReward;
                    emit RewardBooked(_roundId, referrer, refReward, "WinnerReferral");
                }
            }
        }

        address[] memory refAddrList = new address[](round.totalBetCount);
        uint256[] memory refBetSum = new uint256[](round.totalBetCount);
        uint256 uniqueRefCount = 0;
        address[] memory bettors = roundBettors[_roundId];
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            Bet[] storage userBets = bets[_roundId][bettor];
            for (uint256 j = 0; j < userBets.length; j++) {
                address ref = userBets[j].referrer;
                uint256 amt = userBets[j].amount;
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

        uint256 totalReferralRewards = 0;
        for (uint256 i = 0; i < uniqueRefCount; i++) {
            uint256 refReward = (refBetSum[i] * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
            if (refReward > 0) {
                claimableReferralBetReward[refAddrList[i]] += refReward;
                pricePredictionVault.unlockBet(refAddrList[i], refReward);
                totalReferralRewards += refReward;
                emit RewardBooked(_roundId, refAddrList[i], refReward, "ReferralBet");
            }
        }
        uint256 distributed = winnerTotalReward + totalWinnerRefReward + totalReferralRewards;
        if (pool > distributed) {
            uint256 fee = pool - distributed;
            platformFee += fee;
        }
        // Update losses for non-winners
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            bool isWinner = false;
            for (uint256 j = 0; j < winnerBetCount; j++) {
                if (winners[j] == bettor) {
                    isWinner = true;
                    break;
                }
            }
            if (!isWinner) {
                Bet[] storage userBets = bets[_roundId][bettor];
                userStats[bettor].totalLosses += userBets.length;
            }
        }

        round.status = RoundStatus.SETTLED;
    }

    /**
     * @notice Allows users to claim a specific amount of their accumulated rewards
     * @dev This includes winner rewards, winner referral rewards, and referral bet rewards
     * @dev Function is protected against reentrancy attacks and only works when contract is not paused
     * @param amount The specific amount of rewards to claim
     */
    function claimRewards(uint256 amount) external override nonReentrant whenNotPaused {
        require(amount > 0, "Amount must be greater than 0");
        // Calculate total rewards from all sources
        uint256 total = claimableWinnerReward[msg.sender] + claimableWinnerReferralReward[msg.sender]
            + claimableReferralBetReward[msg.sender];

        // Ensure user has rewards to claim
        require(total > 0, "No rewards to claim");

        // Ensure requested amount is not greater than available rewards
        require(amount <= total, "Amount exceeds available rewards");

        // Calculate how much to deduct from each reward type
        uint256 remainingAmount = amount;

        // First deduct from winner reward
        uint256 winnerRewardDeduction = Math.min(claimableWinnerReward[msg.sender], remainingAmount);
        claimableWinnerReward[msg.sender] -= winnerRewardDeduction;
        remainingAmount -= winnerRewardDeduction;

        // Then deduct from winner referral reward if needed
        if (remainingAmount > 0) {
            uint256 winnerReferralRewardDeduction = Math.min(claimableWinnerReferralReward[msg.sender], remainingAmount);
            claimableWinnerReferralReward[msg.sender] -= winnerReferralRewardDeduction;
            remainingAmount -= winnerReferralRewardDeduction;
        }

        // Finally deduct from referral bet reward if needed
        if (remainingAmount > 0) {
            uint256 referralBetRewardDeduction = Math.min(claimableReferralBetReward[msg.sender], remainingAmount);
            claimableReferralBetReward[msg.sender] -= referralBetRewardDeduction;
        }
        // Update user rewards tracking
        userRewards[msg.sender].pendingRewards -= amount;
        userRewards[msg.sender].claimedRewards += amount;

        // Withdraw the specified amount from vault to the user
        pricePredictionVault.withdraw(msg.sender, msg.sender, amount);

        // Emit event for the claimed rewards
        emit RewardClaimed(msg.sender, amount);
    }

    /**
     * @notice Allows the platform owner to claim accumulated platform fees
     * @dev Only callable by the contract owner when current round is the last round and has been settled
     * @param to Address that will receive the claimed platform fee
     */
    function claimPlatformFee(address to) external onlyOwner nonReentrant {
        require(platformFee > 0, "No platform fee");
        // Check if current round is the last round
        Round storage currentRound = rounds[currentRoundId];
        // require(currentRound.isLastRound, "Not the final round");

        // Check if the round has been settled
        require(currentRound.status == RoundStatus.SETTLED, "Round not settled yet");
        uint256 fee = platformFee;
        platformFee = 0;
        // Ensure the unlocked amount doesn't exceed available balance
        uint256 vaultBalance = IERC20(usdtToken).balanceOf(address(pricePredictionVault));
        uint256 safeAmount = Math.min(fee, vaultBalance);
        if (safeAmount > 0) {
            pricePredictionVault.unlockBet(to, safeAmount);
            pricePredictionVault.withdraw(to, to, safeAmount);
            emit PlatformFeeClaimed(to, safeAmount);
        }
    }

    /**
     * @notice Replenish the pool (only callable by owner). USDT is deposited to the pricePredictionVault.
     * @param _amount Amount to add.
     */
    function replenishPool(uint256 _amount) external onlyOwner whenNotPaused {
        require(_amount > 0, "Amount must be greater than 0");
        IERC20(usdtToken).approve(address(pricePredictionVault), _amount);
        pricePredictionVault.deposit(msg.sender, _amount);

        if (_amount > initialPoolAmount) {
            initialPoolAmount = _amount;
        }

        emit PoolReplenished(_amount, IERC20(usdtToken).balanceOf(address(pricePredictionVault)));
    }

    /**
     * @notice Set minimum bet amount (only callable by owner).
     * @param _minBetAmount New minimum bet amount.
     */
    function setMinBetAmount(uint256 _minBetAmount) external onlyOwner whenNotPaused {
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");
        minBetAmount = _minBetAmount;
    }

    /**
     * @notice Pause the contract (only callable by owner).
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpause the contract (only callable by owner).
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    /**
     * @notice Get current round information.
     * @return id Round ID.
     * @return startTime Round start time.
     * @return endBettingTime End of betting period.
     * @return resultTime Time when result will be announced.
     * @return totalBets Total bet amount in this round.
     * @return totalBetCount Number of bets in this round.
     * @return status Current round status (as uint8, corresponds to RoundStatus enum).
     * @return isLastRound Whether this is the last round.
     * @return isClosestMode Whether closest prediction mode is active.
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
            uint256 totalBetCount,
            uint8 status,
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
            round.totalBetCount,
            uint8(round.status), // cast enum to uint8!
            round.isLastRound,
            round.isClosestMode
        );
    }

    /**
     * @notice Get comprehensive statistics for a user
     * @param user Address of the user
     * @return totalBets Total number of bets placed by the user
     * @return totalBetAmount Total amount bet by the user
     * @return totalWins Total number of winning bets
     * @return totalWinAmount Total amount won by the user
     * @return totalLosses Total number of losing bets
     * @return totalReferrals Total number of referrals made by the user
     * @return totalReferralRewards Total referral rewards earned by the user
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
     * @notice Get all bets of a user in a round.
     * @param _roundId Round ID.
     * @param _user User address.
     * @return betsArray Array of user's bets.
     */
    function getUserBets(uint256 _roundId, address _user)
        external
        view
        returns (BitcoinPricePredictionPoolStorage.Bet[] memory betsArray)
    {
        return bets[_roundId][_user];
    }

    /**
     * @notice Get the current round's reward information
     * @return roundId Current round ID
     * @return totalPool Total pool amount (initial pool + current round bets)
     * @return winnerRewardTotal Total reward allocated for winners (if any)
     * @return winnerRewardPerBet Estimated reward per winning bet (if winners exist)
     * @return referralRewardTotal Total referral rewards available
     * @return status Current round status
     */
    function getCurrentRoundRewards()
        external
        view
        override
        returns (
            uint256 roundId,
            uint256 totalPool,
            uint256 winnerRewardTotal,
            uint256 winnerRewardPerBet,
            uint256 referralRewardTotal,
            RoundStatus status
        )
    {
        Round storage round = rounds[currentRoundId];

        // Calculate total pool (initial pool + current round bets)
        totalPool = initialPoolAmount + round.totalBets;

        // Calculate total winner reward (getWinnerPercentage()% of the pool)
        winnerRewardTotal = (totalPool * getWinnerPercentage()) / PERCENTAGE_DENOMINATOR;

        // Calculate total referral reward
        referralRewardTotal = (totalPool * REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        // Calculate winner reward per bet (if winners exist)
        winnerRewardPerBet = 0; // Default to 0
        if (round.status == RoundStatus.RESULTED && round.winnerCount > 0) {
            winnerRewardPerBet = winnerRewardTotal / round.winnerCount;
        }

        return (currentRoundId, totalPool, winnerRewardTotal, winnerRewardPerBet, referralRewardTotal, round.status);
    }

    /**
     * @notice Get user's win rate (wins / total bets * 10000)
     * @param user Address of the user
     * @return winRate User's win rate, multiplied by 10000 (e.g. 5000 = 50%)
     */
    function getUserWinRate(address user) external view returns (uint256 winRate) {
        UserStats storage stats = userStats[user];
        uint256 totalGames = stats.totalWins + stats.totalLosses;
        if (totalGames == 0) {
            return 0;
        }
        return (stats.totalWins * 10000) / totalGames;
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

    /**
     * @notice Check if the contract is nearing the 200-day deadline.
     * @return Whether nearing deadline.
     */
    function isNearingDeadline() external view returns (bool) {
        return (block.timestamp - launchTimestamp > (MAX_DURATION_DAYS - 10) * SECONDS_PER_DAY);
    }

    /**
     * @notice Get the number of days the contract has been running.
     * @return Number of days.
     */
    function getContractRunDays() external view returns (uint256) {
        return (block.timestamp - launchTimestamp) / SECONDS_PER_DAY;
    }

    /**
     * @notice Get the number of bettors for a specific round.
     * @param _roundId Round ID.
     * @return Number of bettors.
     */
    function getRoundBettorCount(uint256 _roundId) external view returns (uint256) {
        return roundBettors[_roundId].length;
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
     * @notice Get overall pool statistics for frontend/statistical use.
     * @return poolTotalBalance Current pool balance in pricePredictionVault.
     * @return totalPlatformFee Total platform fee accumulated.
     * @return runningDays Number of days since contract launch.
     * @return minBetAmount_ Current minimum bet amount.
     * @return maxBetsPerRound_ Current max bets per user per round.
     */
    function getPoolStatistics()
        external
        view
        returns (
            uint256 poolTotalBalance,
            uint256 totalPlatformFee,
            uint256 runningDays,
            uint256 minBetAmount_,
            uint256 maxBetsPerRound_
        )
    {
        poolTotalBalance = IERC20(usdtToken).balanceOf(address(pricePredictionVault));
        totalPlatformFee = platformFee;
        runningDays = (block.timestamp - launchTimestamp) / SECONDS_PER_DAY;
        minBetAmount_ = minBetAmount;
        maxBetsPerRound_ = maxBetsPerRound;
    }
}
