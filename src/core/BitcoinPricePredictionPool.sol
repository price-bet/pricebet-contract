// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// import "forge-std/Test.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IVault} from "../interfaces/IVault.sol";
import {IBitcoinPricePredictionPool} from "../interfaces/IBitcoinPricePredictionPool.sol";
import {BitcoinPricePredictionPoolStorage} from "../storage/BitcoinPricePredictionPoolStorage.sol";
import {CommonStorage} from "../storage/CommonStorage.sol";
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
     * @param _minBetAmount Minimum bet amount.
     */
    function initialize(address _owner, address _vault, address _usdtToken, uint256 _minBetAmount)
        external
        initializer
    {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        require(_usdtToken != address(0), "Invalid USDT token address");
        require(_vault != address(0), "Invalid vault address");
        require(_minBetAmount > 0, "Min bet amount must be greater than 0");
        require(_owner != address(0), "Invalid owner address");

        usdtToken = IERC20(_usdtToken);
        minBetAmount = _minBetAmount;
        launchTimestamp = block.timestamp;
        maxBetsPerRound = 20;
        pricePredictionVault = IVault(_vault);

        emit PoolInitialized(launchTimestamp);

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
            totalBetCounts: 0,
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
     * @notice Batch place bets in the current round. Each bet has its betCounts and betValue.
     *         All USDT is deposited to the pricePredictionVault, not held by this contract.
     * @param _bets Array of Bet structures containing betCounts and betValue.
     * @param _referrer Referrer address (zero address if no referrer).
     */
    function placeBets(CommonStorage.Bet[] calldata _bets, address _referrer)
        external
        override
        nonReentrant
        whenNotPaused
    {
        // Get the current round
        Round storage round = rounds[currentRoundId];

        // Validate round and betting conditions
        require(block.timestamp >= round.startTime, "Betting not started");
        require(block.timestamp <= round.endBettingTime, "Betting period ended");
        require(round.status == RoundStatus.BETTING, "Round not in betting status");
        require(_bets.length > 0, "No bets");
        require(_bets.length <= maxBetsPerRound, "Exceeds max bets per tx");

        // Validate referrer (cannot be self-referral)
        if (_referrer != address(0)) {
            require(_referrer != msg.sender, "Cannot refer yourself");
        }

        // Calculate total bet counts and total amount
        uint256 totalBetCounts = 0;
        uint256 totalAmount = 0;
        for (uint256 i = 0; i < _bets.length; i++) {
            require(_bets[i].betCounts > 0, "Bet count must be greater than 0");
            totalBetCounts += _bets[i].betCounts;
        }
        // Check if total bet count exceeds max bets per transaction
        require(totalBetCounts <= maxBetsPerRound, "Total bet count exceeds max bets per tx");

        // Calculate total amount (betCounts * minBetAmount)
        totalAmount = totalBetCounts * minBetAmount;
        // Use original logic for USDT transfer and vault deposit
        IERC20(usdtToken).approve(address(pricePredictionVault), totalAmount);
        pricePredictionVault.deposit(msg.sender, totalAmount);

        // Handle referrer logic - record referrer if this is the user's first bet
        address referrer = _referrer;
        if (userReferrers[msg.sender] == address(0) && referrer != address(0)) {
            userReferrers[msg.sender] = referrer;
            userStats[referrer].totalReferrals += 1;
        } else if (userReferrers[msg.sender] != address(0)) {
            // Use the existing referrer if one is already registered
            referrer = userReferrers[msg.sender];
        }

        // Update user statistics for bets
        userStats[msg.sender].totalBetCounts += totalBetCounts;
        // Add bettor to round bettors list if not already added
        bool isBettorAdded = false;
        for (uint256 i = 0; i < roundBettors[currentRoundId].length; i++) {
            if (roundBettors[currentRoundId][i] == msg.sender) {
                isBettorAdded = true;
                break;
            }
        }
        if (!isBettorAdded) {
            roundBettors[currentRoundId].push(msg.sender);
        }
        // Create and store individual bets
        for (uint256 i = 0; i < _bets.length; i++) {
            // Add the bet to the user's bets for this round
            bets[currentRoundId][msg.sender].push(Bet({betCounts: _bets[i].betCounts, betValue: _bets[i].betValue}));
            // Map the predicted price to the user (add multiple times based on betCounts)
            for (uint256 j = 0; j < _bets[i].betCounts; j++) {
                priceToUsers[currentRoundId][_bets[i].betValue].push(msg.sender);
            }
            // Emit bet placed event
            emit BetPlaced(
                currentRoundId,
                msg.sender,
                _bets[i].betCounts * minBetAmount, // Total amount for this predicted price
                _bets[i].betValue,
                referrer
            );
        }
        // Update round statistics
        round.totalBetCounts += totalBetCounts;

        // Lock the round if betting period has ended
        if (block.timestamp > round.endBettingTime) {
            round.status = RoundStatus.LOCKED;
        }
    }

    /**
     * @notice Submit the round result (only callable by owner).
     * @param _roundId Round ID.
     * @param _resultPrice Result price (integer multiplied by 100).
     */
    function submitRoundResult(uint256 _roundId, uint256 _resultPrice) external onlyOwner whenNotPaused {
        Round storage round = rounds[_roundId];

        require(round.status == RoundStatus.BETTING || round.status == RoundStatus.LOCKED, "Invalid round status");
        require(block.timestamp >= round.resultTime, "Too early to submit result");
        require(_resultPrice > 0, "Invalid result price");

        round.resultPrice = _resultPrice;
        round.resultTime = block.timestamp;
        round.status = RoundStatus.RESULTED;

        address[] memory winners = priceToUsers[_roundId][_resultPrice];
        round.winnerCount = winners.length;
        round.hasWinner = winners.length > 0;

        if (round.isLastRound && !round.hasWinner && round.isClosestMode) {
            findClosestPrediction(_roundId, _resultPrice);
        }

        emit RoundResulted(_roundId, _resultPrice, round.hasWinner, round.winnerCount);
    }

    /**
     * @notice Find the closest prediction (for the last round).
     * @param _roundId Round ID.
     * @param _resultPrice Result price.
     */
    function findClosestPrediction(uint256 _roundId, uint256 _resultPrice) internal {
        uint256 closestDiff = type(uint256).max;
        uint256 betValue = 0;

        address[] memory bettors = roundBettors[_roundId];
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            Bet[] storage userBets = bets[_roundId][bettor];
            for (uint256 j = 0; j < userBets.length; j++) {
                uint256 userPredictedPrice = userBets[j].betValue;
                uint256 diff = userPredictedPrice > _resultPrice
                    ? userPredictedPrice - _resultPrice
                    : _resultPrice - userPredictedPrice;
                if (diff < closestDiff) {
                    closestDiff = diff;
                    betValue = userPredictedPrice;
                }
            }
        }
        closestPriceDiff[_roundId] = closestDiff;
        closestPrice[_roundId] = betValue;
    }

    /**
     * @notice Settle and distribute rewards for a round according to Pool 1 scheme.
     *         All rewards are unlocked in the Vault via unlockBet.
     *         Platform fee is recorded and can be rolled over to the next round as the base pool.
     * @param _roundId The round to settle and record rewards for.
     */
    function settleAndDistribute(uint256 _roundId) external onlyOwner nonReentrant {
        Round storage round = rounds[_roundId];

        require(round.status == RoundStatus.RESULTED, "Round not resulted");
        require(round.totalBetCounts > 0, "No bets to settle");

        uint256 pool = currentInitialPoolAmount + round.totalBetCounts * minBetAmount;

        // Get actual vault balance for verification
        // uint256 actualVaultBalance = IERC20(usdtToken).balanceOf(address(pricePredictionVault));
        // Log values for debugging
        // console.log("Round ID:", _roundId);
        // console.log("Theoretical Pool Amount:", pool);
        // console.log("Actual Vault Balance:", actualVaultBalance);

        // Get winners who predicted the exact price
        address[] memory winners = priceToUsers[_roundId][round.resultPrice];
        uint256 winnerCount = winners.length;
        require(winnerCount > 0, "No winners to distribute");

        // Ensure total distribution doesn't exceed 100%
        uint256 totalPercentage = (getWinnerPercentage() + WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
        require(totalPercentage <= 100, "Distribution percentages exceed 100%");
        // Calculate and distribute winner rewards (using getWinnerPercentage())
        uint256 winnerTotalReward = (pool * getWinnerPercentage()) / PERCENTAGE_DENOMINATOR;
        uint256 winnerRewardEach = winnerTotalReward / winnerCount;
        for (uint256 i = 0; i < winnerCount; i++) {
            userRewards[winners[i]].pendingRewards += winnerRewardEach;
            userRewards[winners[i]].winnerReward += winnerRewardEach;
            pricePredictionVault.unlockBet(winners[i], winnerRewardEach);
            // Update user statistics for wins
            userStats[winners[i]].totalWins += 1;
            emit RewardBooked(_roundId, winners[i], winnerRewardEach, "Winner");
        }

        // Process winner referrers (5% of pool)
        uint256 totalWinnerRefReward = 0;
        address[] memory winnerReferrers = new address[](winnerCount);
        // First, identify all winner referrers
        for (uint256 i = 0; i < winnerCount; i++) {
            address winner = winners[i];
            Bet[] storage userBets = bets[_roundId][winner];
            address referrer = address(0);
            // Find the referrer for the winning bet
            for (uint256 j = 0; j < userBets.length; j++) {
                if (userBets[j].betValue == round.resultPrice) {
                    referrer = userReferrers[winner];
                    break;
                }
            }
            winnerReferrers[i] = referrer;
        }
        // Then, distribute rewards to unique winner referrers
        for (uint256 i = 0; i < winnerCount; i++) {
            address referrer = winnerReferrers[i];
            if (referrer != address(0)) {
                // Check if this referrer has already been paid
                bool alreadyPaid = false;
                for (uint256 j = 0; j < i; j++) {
                    if (winnerReferrers[j] == referrer) {
                        alreadyPaid = true;
                        break;
                    }
                }
                if (!alreadyPaid) {
                    // Calculate winner referral reward (5% of pool)
                    uint256 refReward = (pool * WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;
                    userRewards[referrer].pendingRewards += refReward;
                    userRewards[referrer].winnerReferralReward += refReward;
                    pricePredictionVault.unlockBet(referrer, refReward);
                    totalWinnerRefReward += refReward;
                    emit RewardBooked(_roundId, referrer, refReward, "WinnerReferral");
                }
            }
        }

        // Process bet referral rewards (5% of each referred bet amount)
        address[] memory refAddrList = new address[](round.totalBetCounts);
        uint256[] memory refBetSum = new uint256[](round.totalBetCounts);
        uint256 uniqueRefCount = 0;
        address[] memory bettors = roundBettors[_roundId];
        // First, calculate total bet amount for each referrer
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            Bet[] storage userBets = bets[_roundId][bettor];
            for (uint256 j = 0; j < userBets.length; j++) {
                address ref = userReferrers[bettor];
                uint256 amt = userBets[j].betCounts * minBetAmount;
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

        // Then, distribute bet referral rewards (5% of referred bet amounts)
        uint256 totalReferralRewards = 0;
        for (uint256 i = 0; i < uniqueRefCount; i++) {
            uint256 refReward = (refBetSum[i] * referralBetPercentage) / PERCENTAGE_DENOMINATOR;
            if (refReward > 0) {
                userRewards[refAddrList[i]].pendingRewards += refReward;
                userRewards[refAddrList[i]].referralBetReward += refReward;
                pricePredictionVault.unlockBet(refAddrList[i], refReward);
                totalReferralRewards += refReward;
                emit RewardBooked(_roundId, refAddrList[i], refReward, "ReferralBet");
            }
        }
        // Calculate remaining amount as platform fee
        uint256 distributed = winnerTotalReward + totalWinnerRefReward + totalReferralRewards;
        if (pool > distributed) {
            uint256 fee = pool - distributed;
            // If you want to roll over the platform fee to the next round's pool,
            // assign it to your rollover variable here (e.g., currentInitialPoolAmount = fee;).
            currentInitialPoolAmount = fee;
        }
        // Update losses for non-winners
        for (uint256 i = 0; i < bettors.length; i++) {
            address bettor = bettors[i];
            bool isWinner = false;
            for (uint256 j = 0; j < winnerCount; j++) {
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
        if (round.isLastRound) {
            // Platform fee is unlocked to owner, and also recorded for accounting
            pricePredictionVault.unlockBet(owner(), currentInitialPoolAmount);
            totalPlatformFees = currentInitialPoolAmount;
        }

        // If this is the current round and the settle time has passed, start a new round
        // if (_roundId == currentRoundId && block.timestamp >= round.settleTime) {
        //     _startNewRound();
        // }
    }

    /**
     * @notice Allows users to claim a specific amount of their accumulated rewards
     * @dev This includes winner rewards, winner referral rewards, and referral bet rewards
     * @dev Function is protected against reentrancy attacks and only works when contract is not paused
     * @param amount The specific amount of rewards to claim
     */
    function claimRewards(uint256 amount) external override nonReentrant whenNotPaused {
        require(amount > 0, "Amount must be greater than 0");
        UserRewards storage rewards = userRewards[msg.sender];
        require(rewards.pendingRewards >= amount, "Insufficient pending rewards");

        rewards.pendingRewards -= amount;
        rewards.claimedRewards += amount;
        pricePredictionVault.withdraw(msg.sender, msg.sender, amount);

        emit RewardClaimed(msg.sender, amount);
    }

    /**
     * @notice Allows the platform owner to claim accumulated platform fees
     * @dev Only callable by the contract owner when current round is the last round and has been settled
     * @param to Address that will receive the claimed platform fee
     */
    function claimPlatformFee(address to) external override onlyOwner nonReentrant {
        require(totalPlatformFees > 0, "No platform fee");
        // Check if current round is the last round
        Round storage currentRound = rounds[currentRoundId];
        require(currentRound.isLastRound, "Not the final round");

        // Check if the round has been settled
        require(currentRound.status == RoundStatus.SETTLED, "Round not settled yet");
        uint256 fee = totalPlatformFees;
        totalPlatformFees = 0;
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

        currentInitialPoolAmount += _amount;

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

    function setLastRound(uint256 roundId) external onlyOwner {
        rounds[roundId].isLastRound = true;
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
     * @return totalBetCounts Number of bets in this round.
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
            uint256 totalBetCounts,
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
            round.totalBetCounts,
            uint8(round.status), // cast enum to uint8!
            round.isLastRound,
            round.isClosestMode
        );
    }

    /**
     * @notice Get comprehensive statistics for a user
     * @param user Address of the user
     * @return totalBetCounts Total number of bets placed by the user
     * @return totalWins Total number of winning bets
     * @return totalLosses Total number of losing bets
     * @return totalReferrals Total number of referrals made by the user
     * @return totalReferralRewards Total referral rewards earned by the user
     */
    function getUserStats(address user)
        external
        view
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
     * @return winnerReferralReward Estimated reward per winning bet (if winners exist)
     * @return status Current round status
     */
    function getCurrentRoundRewards()
        external
        view
        returns (
            uint256 roundId,
            uint256 totalPool,
            uint256 winnerRewardTotal,
            uint256 winnerReferralReward,
            CommonStorage.RoundStatus status
        )
    {
        Round storage round = rounds[currentRoundId];

        // Calculate total pool (initial pool + current round bets)
        totalPool = currentInitialPoolAmount + round.totalBetCounts * minBetAmount;

        // Calculate total winner reward (getWinnerPercentage()% of the pool)
        winnerRewardTotal = (totalPool * getWinnerPercentage()) / PERCENTAGE_DENOMINATOR;

        // Calculate winner referral reward
        winnerReferralReward = (totalPool * WINNER_REFERRAL_PERCENTAGE) / PERCENTAGE_DENOMINATOR;

        return (currentRoundId, totalPool, winnerRewardTotal, winnerReferralReward, round.status);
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
        totalPlatformFee = totalPlatformFees;
        runningDays = (block.timestamp - launchTimestamp) / SECONDS_PER_DAY;
        minBetAmount_ = minBetAmount;
        maxBetsPerRound_ = maxBetsPerRound;
    }
}
