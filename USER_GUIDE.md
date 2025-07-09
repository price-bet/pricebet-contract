# PriceBet User Guide | PriceBet 用户指南

## Overview | 概述

PriceBet is a decentralized Bitcoin price prediction platform with two main betting pools:
- **Price Prediction Pool**: Predict exact BTC price, closest predictions win
- **Odd/Even Pool**: Bet on whether BTC price will be odd or even

PriceBet 是一个去中心化的比特币价格预测平台，包含两个主要投注池：
- **价格预测池**：预测精确的 BTC 价格，最接近的预测获胜
- **奇偶池**：对 BTC 价格是奇数还是偶数进行投注

## Getting Started | 开始使用

### Prerequisites | 前提条件

1. **Wallet Setup | 钱包设置**
   - Install MetaMask or compatible wallet
   - Connect to BSC/Ethereum network
   - Have USDT tokens for betting

1. **钱包设置**
   - 安装 MetaMask 或兼容钱包
   - 连接到 BSC/以太坊网络
   - 准备用于投注的 USDT 代币

2. **Token Approval | 代币授权**
   - Approve USDT spending for the vault contract
   - One-time approval for maximum convenience

2. **代币授权**
   - 授权 USDT 消费给金库合约
   - 一次性授权以获得最大便利

## Pool Operations | 池操作

### Price Prediction Pool | 价格预测池

#### 1. View Current Round Information | 查看当前回合信息

**Function**: `getCurrentRoundInfo()`
**Purpose**: Get current round status and timing information

**功能**：`getCurrentRoundInfo()`
**用途**：获取当前回合状态和时间信息

**Returns | 返回值**:
```solidity
struct RoundInfo {
    uint256 id;                    // Round ID | 回合ID
    uint256 startTime;             // Round start time | 回合开始时间
    uint256 endBettingTime;        // Betting deadline | 投注截止时间
    uint256 resultTime;            // Result announcement time | 结果公布时间
    uint256 settleTime;            // Settlement time | 结算时间
    uint256 resultBtcPrice;        // Final BTC price | 最终BTC价格
    uint256 totalBetCounts;        // Total bets placed | 总投注数
    uint256 winnerTotalCounts;     // Total winning bets | 获胜投注总数
    uint8 status;                  // Round status (0-3) | 回合状态(0-3)
    bool isLastRound;              // Is final round | 是否为最后一轮
    bool isClosestMode;            // Closest mode active | 最接近模式激活
}
```

**Round Status | 回合状态**:
- `0` (BETTING): Open for bets | 开放投注
- `1` (LOCKED): Betting closed | 投注关闭
- `2` (RESULTED): Result submitted | 结果已提交
- `3` (SETTLED): Round settled | 回合已结算

#### 2. Place Bets | 下注

**Function**: `placeBets(Bet[] calldata _bets, address referrer)`
**Purpose**: Place multiple price predictions in the current round

**功能**：`placeBets(Bet[] calldata _bets, address referrer)`
**用途**：在当前回合中进行多个价格预测

**Parameters | 参数**:
```solidity
struct Bet {
    uint256 betCounts;    // Number of bets at this price | 此价格的投注数量
    uint256 betValue;     // Predicted BTC price | 预测的BTC价格
}
```

**Example | 示例**:
```javascript
// Predict BTC price will be $87,976.56 with 5 bets
// 预测BTC价格为 $87,976.56，投注5次
const bets = [{
    betCounts: 5,
    betValue: 8797656  // Price with 2 decimals: $87,976.56
}];

await contract.placeBets(bets, referrerAddress);
```

#### 3. Check User Bets | 查看用户投注

**Function**: `getUserBets(uint256 _roundId, address user)`
**Purpose**: Get all bets placed by a user in a specific round

**功能**：`getUserBets(uint256 _roundId, address user)`
**用途**：获取用户在特定回合的所有投注

#### 4. Check Rewards | 查看奖励

**Function**: `getUserRewards(address user)`
**Purpose**: Get user's reward breakdown and totals

**功能**：`getUserRewards(address user)`
**用途**：获取用户的奖励明细和总额

**Returns | 返回值**:
```solidity
struct UserRewards {
    uint256 pendingRewards;        // Claimable rewards | 可领取奖励
    uint256 claimedRewards;        // Already claimed | 已领取奖励
    uint256 winnerReward;          // Winner rewards | 获胜者奖励
    uint256 winnerReferralReward;  // Referral winner rewards | 推荐获胜者奖励
    uint256 referralBetReward;     // Referral bet rewards | 推荐投注奖励
}
```

#### 5. Claim Rewards | 领取奖励

**Function**: `claimRewards(uint256 amount)`
**Purpose**: Claim accumulated rewards

**功能**：`claimRewards(uint256 amount)`
**用途**：领取累积的奖励

### Odd/Even Pool | 奇偶池

#### 1. View Current Round Information | 查看当前回合信息

**Function**: `getCurrentRoundInfo()`
**Purpose**: Get current odd/even round status

**功能**：`getCurrentRoundInfo()`
**用途**：获取当前奇偶回合状态

**Returns | 返回值**:
```solidity
struct OddEvenRoundInfo {
    uint256 id;                    // Round ID | 回合ID
    uint256 startTime;             // Round start time | 回合开始时间
    uint256 endBettingTime;        // Betting deadline | 投注截止时间
    uint256 resultTime;            // Result announcement time | 结果公布时间
    uint256 settleTime;            // Settlement time | 结算时间
    uint256 resultBtcPrice;        // Final BTC price | 最终BTC价格
    uint256 totalBetCounts;        // Total bets placed | 总投注数
    uint256 winnerTotalCounts;     // Total winning bets | 获胜投注总数
    uint8 status;                  // Round status (0-3) | 回合状态(0-3)
    uint256 oddTotalCounts;        // Total odd bets | 奇数投注总数
    uint8 result;                  // Result (0=EVEN, 1=ODD) | 结果(0=偶数, 1=奇数)
}
```

#### 2. Place Bets | 下注

**Function**: `placeBets(Bet[] calldata _bets, address referrer)`
**Purpose**: Bet on odd or even BTC price

**功能**：`placeBets(Bet[] calldata _bets, address referrer)`
**用途**：对BTC价格的奇偶进行投注

**Bet Values | 投注值**:
- `0`: EVEN (偶数)
- `1`: ODD (奇数)

**Example | 示例**:
```javascript
// Bet 10 times on ODD
// 对奇数投注10次
const bets = [{
    betCounts: 10,
    betValue: 1  // 1 = ODD
}];

await contract.placeBets(bets, referrerAddress);
```

## Wallet Integration Examples | 钱包集成示例

### MetaMask Integration | MetaMask 集成

#### Setup Contract Connection | 设置合约连接

```javascript
// Contract addresses (replace with actual deployed addresses)
// 合约地址（替换为实际部署的地址）
const PRICE_POOL_ADDRESS = "0x...";
const ODDEVEN_POOL_ADDRESS = "0x...";
const USDT_ADDRESS = "0x...";
const VAULT_ADDRESS = "0x...";

// Contract ABIs (simplified)
// 合约ABI（简化版）
const PRICE_POOL_ABI = [
    "function getCurrentRoundInfo() view returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint8, bool, bool)",
    "function placeBets((uint256,uint256)[] bets, address referrer)",
    "function getUserBets(uint256 roundId, address user) view returns ((uint256,uint256)[])",
    "function getUserRewards(address user) view returns (uint256, uint256, uint256, uint256, uint256)",
    "function claimRewards(uint256 amount)"
];

const USDT_ABI = [
    "function approve(address spender, uint256 amount) returns (bool)",
    "function allowance(address owner, address spender) view returns (uint256)",
    "function balanceOf(address account) view returns (uint256)"
];

// Initialize contracts
// 初始化合约
const provider = new ethers.providers.Web3Provider(window.ethereum);
const signer = provider.getSigner();
const pricePool = new ethers.Contract(PRICE_POOL_ADDRESS, PRICE_POOL_ABI, signer);
const usdtToken = new ethers.Contract(USDT_ADDRESS, USDT_ABI, signer);
```

#### Connect Wallet | 连接钱包

```javascript
async function connectWallet() {
    try {
        // Request account access
        // 请求账户访问
        await window.ethereum.request({ method: 'eth_requestAccounts' });
        
        // Get connected account
        // 获取连接的账户
        const accounts = await provider.listAccounts();
        const userAddress = accounts[0];
        
        console.log('Connected:', userAddress);
        return userAddress;
    } catch (error) {
        console.error('Failed to connect wallet:', error);
        throw error;
    }
}
```

#### Approve USDT Spending | 授权USDT消费

```javascript
async function approveUSDT(amount) {
    try {
        // Check current allowance
        // 检查当前授权额度
        const userAddress = await signer.getAddress();
        const currentAllowance = await usdtToken.allowance(userAddress, VAULT_ADDRESS);
        
        if (currentAllowance.lt(amount)) {
            // Approve maximum amount for convenience
            // 为方便起见，授权最大额度
            const maxAmount = ethers.constants.MaxUint256;
            const tx = await usdtToken.approve(VAULT_ADDRESS, maxAmount);
            await tx.wait();
            console.log('USDT approved successfully');
        }
    } catch (error) {
        console.error('Failed to approve USDT:', error);
        throw error;
    }
}
```

#### Get Round Information | 获取回合信息

```javascript
async function getCurrentRoundInfo() {
    try {
        const roundInfo = await pricePool.getCurrentRoundInfo();
        
        return {
            id: roundInfo[0].toString(),
            startTime: new Date(roundInfo[1].toNumber() * 1000),
            endBettingTime: new Date(roundInfo[2].toNumber() * 1000),
            resultTime: new Date(roundInfo[3].toNumber() * 1000),
            settleTime: new Date(roundInfo[4].toNumber() * 1000),
            resultBtcPrice: roundInfo[5].toString(),
            totalBetCounts: roundInfo[6].toString(),
            winnerTotalCounts: roundInfo[7].toString(),
            status: roundInfo[8],
            isLastRound: roundInfo[9],
            isClosestMode: roundInfo[10]
        };
    } catch (error) {
        console.error('Failed to get round info:', error);
        throw error;
    }
}
```

#### Place Price Prediction Bet | 进行价格预测投注

```javascript
async function placePriceBet(predictedPrice, betCount, referrer = ethers.constants.AddressZero) {
    try {
        // Ensure USDT is approved
        // 确保USDT已授权
        await approveUSDT(ethers.utils.parseUnits("1000", 6)); // 1000 USDT
        
        // Prepare bet data
        // 准备投注数据
        const bets = [{
            betCounts: betCount,
            betValue: predictedPrice // Price with 2 decimals (e.g., 8797656 = $87,976.56)
        }];
        
        // Place bet
        // 下注
        const tx = await pricePool.placeBets(bets, referrer);
        const receipt = await tx.wait();
        
        console.log('Bet placed successfully:', receipt.transactionHash);
        return receipt;
    } catch (error) {
        console.error('Failed to place bet:', error);
        throw error;
    }
}
```

#### Place Odd/Even Bet | 进行奇偶投注

```javascript
async function placeOddEvenBet(choice, betCount, referrer = ethers.constants.AddressZero) {
    try {
        // choice: 0 = EVEN, 1 = ODD
        // choice: 0 = 偶数, 1 = 奇数
        
        // Initialize odd/even pool contract
        // 初始化奇偶池合约
        const oddEvenPool = new ethers.Contract(ODDEVEN_POOL_ADDRESS, PRICE_POOL_ABI, signer);
        
        // Ensure USDT is approved
        // 确保USDT已授权
        await approveUSDT(ethers.utils.parseUnits("1000", 6));
        
        // Prepare bet data
        // 准备投注数据
        const bets = [{
            betCounts: betCount,
            betValue: choice  // 0 = EVEN, 1 = ODD
        }];
        
        // Place bet
        // 下注
        const tx = await oddEvenPool.placeBets(bets, referrer);
        const receipt = await tx.wait();
        
        console.log('Odd/Even bet placed successfully:', receipt.transactionHash);
        return receipt;
    } catch (error) {
        console.error('Failed to place odd/even bet:', error);
        throw error;
    }
}
```

#### Check User Rewards | 查看用户奖励

```javascript
async function getUserRewards(userAddress) {
    try {
        const rewards = await pricePool.getUserRewards(userAddress);
        
        return {
            pendingRewards: ethers.utils.formatUnits(rewards[0], 6), // USDT has 6 decimals
            claimedRewards: ethers.utils.formatUnits(rewards[1], 6),
            winnerReward: ethers.utils.formatUnits(rewards[2], 6),
            winnerReferralReward: ethers.utils.formatUnits(rewards[3], 6),
            referralBetReward: ethers.utils.formatUnits(rewards[4], 6)
        };
    } catch (error) {
        console.error('Failed to get user rewards:', error);
        throw error;
    }
}
```

#### Claim Rewards | 领取奖励

```javascript
async function claimRewards(amount) {
    try {
        // Convert amount to contract units (6 decimals for USDT)
        // 将金额转换为合约单位（USDT为6位小数）
        const amountInUnits = ethers.utils.parseUnits(amount.toString(), 6);
        
        // Claim rewards
        // 领取奖励
        const tx = await pricePool.claimRewards(amountInUnits);
        const receipt = await tx.wait();
        
        console.log('Rewards claimed successfully:', receipt.transactionHash);
        return receipt;
    } catch (error) {
        console.error('Failed to claim rewards:', error);
        throw error;
    }
}
```

### Complete Example: React Component | 完整示例：React 组件

```jsx
import React, { useState, useEffect } from 'react';
import { ethers } from 'ethers';

const PriceBetInterface = () => {
    const [connected, setConnected] = useState(false);
    const [userAddress, setUserAddress] = useState('');
    const [roundInfo, setRoundInfo] = useState(null);
    const [userRewards, setUserRewards] = useState(null);
    const [predictedPrice, setPredictedPrice] = useState('');
    const [betCount, setBetCount] = useState(1);

    // Initialize contracts
    // 初始化合约
    const initializeContracts = async () => {
        if (window.ethereum) {
            const provider = new ethers.providers.Web3Provider(window.ethereum);
            const signer = provider.getSigner();
            // ... contract initialization code from above
        }
    };

    // Connect wallet
    // 连接钱包
    const handleConnect = async () => {
        try {
            const address = await connectWallet();
            setUserAddress(address);
            setConnected(true);
        } catch (error) {
            alert('Failed to connect wallet');
        }
    };

    // Load round info
    // 加载回合信息
    const loadRoundInfo = async () => {
        try {
            const info = await getCurrentRoundInfo();
            setRoundInfo(info);
        } catch (error) {
            console.error('Failed to load round info:', error);
        }
    };

    // Load user rewards
    // 加载用户奖励
    const loadUserRewards = async () => {
        if (userAddress) {
            try {
                const rewards = await getUserRewards(userAddress);
                setUserRewards(rewards);
            } catch (error) {
                console.error('Failed to load user rewards:', error);
            }
        }
    };

    // Place bet
    // 下注
    const handlePlaceBet = async () => {
        try {
            // Convert price to contract format (remove decimal point)
            // 将价格转换为合约格式（去除小数点）
            const priceInUnits = Math.floor(parseFloat(predictedPrice) * 100);
            
            await placePriceBet(priceInUnits, betCount);
            alert('Bet placed successfully!');
            
            // Refresh data
            // 刷新数据
            loadRoundInfo();
            loadUserRewards();
        } catch (error) {
            alert('Failed to place bet');
        }
    };

    // Claim rewards
    // 领取奖励
    const handleClaimRewards = async () => {
        if (userRewards && parseFloat(userRewards.pendingRewards) > 0) {
            try {
                await claimRewards(userRewards.pendingRewards);
                alert('Rewards claimed successfully!');
                loadUserRewards();
            } catch (error) {
                alert('Failed to claim rewards');
            }
        }
    };

    useEffect(() => {
        initializeContracts();
        if (connected) {
            loadRoundInfo();
            loadUserRewards();
        }
    }, [connected]);

    return (
        <div className="pricebet-interface">
            <h1>PriceBet - Bitcoin Price Prediction</h1>
            
            {!connected ? (
                <button onClick={handleConnect}>Connect Wallet | 连接钱包</button>
            ) : (
                <div>
                    <p>Connected: {userAddress}</p>
                    
                    {/* Round Information | 回合信息 */}
                    {roundInfo && (
                        <div className="round-info">
                            <h3>Current Round | 当前回合</h3>
                            <p>Round ID: {roundInfo.id}</p>
                            <p>Status: {['BETTING', 'LOCKED', 'RESULTED', 'SETTLED'][roundInfo.status]}</p>
                            <p>Betting Ends: {roundInfo.endBettingTime.toLocaleString()}</p>
                            <p>Total Bets: {roundInfo.totalBetCounts}</p>
                        </div>
                    )}
                    
                    {/* Betting Interface | 投注界面 */}
                    {roundInfo && roundInfo.status === 0 && (
                        <div className="betting-interface">
                            <h3>Place Your Bet | 进行投注</h3>
                            <div>
                                <label>Predicted Price (USD) | 预测价格 (美元):</label>
                                <input
                                    type="number"
                                    value={predictedPrice}
                                    onChange={(e) => setPredictedPrice(e.target.value)}
                                    placeholder="87976.56"
                                    step="0.01"
                                />
                            </div>
                            <div>
                                <label>Bet Count | 投注数量:</label>
                                <input
                                    type="number"
                                    value={betCount}
                                    onChange={(e) => setBetCount(parseInt(e.target.value))}
                                    min="1"
                                />
                            </div>
                            <button onClick={handlePlaceBet}>Place Bet | 下注</button>
                        </div>
                    )}
                    
                    {/* Rewards Section | 奖励部分 */}
                    {userRewards && (
                        <div className="rewards-section">
                            <h3>Your Rewards | 您的奖励</h3>
                            <p>Pending: {userRewards.pendingRewards} USDT</p>
                            <p>Claimed: {userRewards.claimedRewards} USDT</p>
                            <p>Winner Rewards: {userRewards.winnerReward} USDT</p>
                            <p>Referral Rewards: {userRewards.referralBetReward} USDT</p>
                            
                            {parseFloat(userRewards.pendingRewards) > 0 && (
                                <button onClick={handleClaimRewards}>
                                    Claim Rewards | 领取奖励
                                </button>
                            )}
                        </div>
                    )}
                </div>
            )}
        </div>
    );
};

export default PriceBetInterface;
```

## Additional Wallet Support | 其他钱包支持

### WalletConnect Integration | WalletConnect 集成

```javascript
import WalletConnectProvider from "@walletconnect/web3-provider";

const walletConnectProvider = new WalletConnectProvider({
    infuraId: "YOUR_INFURA_ID",
    rpc: {
        56: "https://bsc-dataseed.binance.org/", // BSC Mainnet
        97: "https://data-seed-prebsc-1-s1.binance.org:8545/" // BSC Testnet
    }
});

// Connect with WalletConnect
// 使用WalletConnect连接
async function connectWalletConnect() {
    try {
        await walletConnectProvider.enable();
        const provider = new ethers.providers.Web3Provider(walletConnectProvider);
        const signer = provider.getSigner();
        return signer;
    } catch (error) {
        console.error('WalletConnect connection failed:', error);
        throw error;
    }
}
```

### Trust Wallet Integration | Trust Wallet 集成

```javascript
// Trust Wallet uses the same interface as MetaMask
// Trust Wallet 使用与MetaMask相同的接口
if (window.ethereum && window.ethereum.isTrust) {
    console.log('Trust Wallet detected');
    // Use same connection method as MetaMask
    // 使用与MetaMask相同的连接方法
}
```

## Security Best Practices | 安全最佳实践

1. **Always verify contract addresses | 始终验证合约地址**
2. **Check transaction details before signing | 签名前检查交易详情**
3. **Use only trusted frontends | 仅使用可信的前端界面**
4. **Keep private keys secure | 保持私钥安全**
5. **Monitor gas prices | 监控gas价格**

## Common Issues & Solutions | 常见问题与解决方案

### Issue: Transaction Fails | 问题：交易失败

**Possible Causes | 可能原因**:
- Insufficient USDT balance | USDT余额不足
- USDT not approved | USDT未授权
- Round not in betting phase | 回合不在投注阶段
- Gas price too low | Gas价格过低

**Solutions | 解决方案**:
- Check USDT balance | 检查USDT余额
- Approve USDT spending | 授权USDT消费
- Check round status | 检查回合状态
- Increase gas price | 增加Gas价格

### Issue: Rewards Not Showing | 问题：奖励未显示

**Possible Causes | 可能原因**:
- Round not settled yet | 回合尚未结算
- Not a winning bet | 不是获胜投注
- Network connectivity issues | 网络连接问题

**Solutions | 解决方案**:
- Wait for round settlement | 等待回合结算
- Check bet details | 检查投注详情
- Refresh page/reconnect | 刷新页面/重新连接

## Support & Community | 支持与社区

For technical support and updates:
- GitHub: [Repository Link]
- Documentation: [Docs Link]
- Community: [Discord/Telegram Link]

技术支持和更新：
- GitHub: [仓库链接]
- 文档: [文档链接]
- 社区: [Discord/Telegram链接]