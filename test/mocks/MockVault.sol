// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract MockVault is Ownable {
    IERC20 public underlyingToken;
    address public pool;
    
    mapping(address => uint256) public withdrawableBetBalances;
    mapping(address => uint256) public totalDepositedBetAmount;
    mapping(address => uint256) public totalUnlockedBetAmount;
    uint256 public consumedTvl;

    constructor() Ownable(msg.sender) {}

    function initialize(address _underlyingToken, address _pool) external {
        require(underlyingToken == IERC20(address(0)), "Already initialized");
        underlyingToken = IERC20(_underlyingToken);
        pool = _pool;
    }

    function deposit(address from, uint256 amount) external {
        require(msg.sender == pool, "Only pool can deposit");
        require(underlyingToken.transferFrom(from, address(this), amount), "Transfer failed");
        totalDepositedBetAmount[from] += amount;
        consumedTvl += amount;
    }

    function withdraw(address from, address to, uint256 amount) external {
        require(msg.sender == pool, "Only pool can withdraw");
        require(amount <= withdrawableBetBalances[from], "Insufficient balance");
        require(underlyingToken.transfer(to, amount), "Transfer failed");
        withdrawableBetBalances[from] -= amount;
        consumedTvl -= amount;
    }

    function unlockBet(address bettor, uint256 amount) external {
        require(msg.sender == pool, "Only pool can unlock");
        totalUnlockedBetAmount[bettor] += amount;
        withdrawableBetBalances[bettor] += amount;
    }

    function consumeBet(address user, uint256 amount) external {
        require(msg.sender == pool, "Only pool can consume");
        require(amount <= totalDepositedBetAmount[user], "Insufficient balance");
        totalDepositedBetAmount[user] -= amount;
        consumedTvl -= amount;
    }

    function getUnderlyingToken() external view returns (address) {
        return address(underlyingToken);
    }

    function getConsumedTvl() external view returns (uint256) {
        return consumedTvl;
    }

    function getBalance(address token) external view returns (uint256) {
        return IERC20(token).balanceOf(address(this));
    }

    function getWithdrawableBalance(address user) external view returns (uint256) {
        return withdrawableBetBalances[user];
    }
} 