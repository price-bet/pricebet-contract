# PriceBet Quick Reference | PriceBet 快速参考

## Contract Addresses | 合约地址

```javascript
// Replace with actual deployed addresses | 替换为实际部署地址
const CONTRACTS = {
    PRICE_POOL: "0x...",           // Price prediction pool | 价格预测池
    ODDEVEN_POOL: "0x...",         // Odd/Even pool | 奇偶池
    USDT_TOKEN: "0x...",           // USDT token contract | USDT代币合约
    PRICE_VAULT: "0x...",          // Price pool vault | 价格池金库
    ODDEVEN_VAULT: "0x..."         // Odd/Even pool vault | 奇偶池金库
};
```

## Essential Functions | 核心功能

### 1. Connect Wallet | 连接钱包
```javascript
const provider = new ethers.providers.Web3Provider(window.ethereum);
await provider.send("eth_requestAccounts", []);
const signer = provider.getSigner();
const userAddress = await signer.getAddress();
```

### 2. Approve USDT | 授权USDT
```javascript
const usdtContract = new ethers.Contract(USDT_ADDRESS, USDT_ABI, signer);
await usdtContract.approve(VAULT_ADDRESS, ethers.constants.MaxUint256);
```

### 3. Get Round Info | 获取回合信息
```javascript
const roundInfo = await pricePool.getCurrentRoundInfo();
// Returns: [id, startTime, endTime, resultTime, settleTime, resultPrice, totalBets, winners, status, isLast, isClosest]
```

### 4. Place Price Bet | 价格投注
```javascript
const bets = [{
    betCounts: 5,                    // Number of bets | 投注数量
    betValue: 8797656               // Price: $87,976.56 | 价格：$87,976.56
}];
await pricePool.placeBets(bets, referrerAddress);
```

### 5. Place Odd/Even Bet | 奇偶投注
```javascript
const bets = [{
    betCounts: 10,                   // Number of bets | 投注数量
    betValue: 1                     // 0=EVEN, 1=ODD | 0=偶数, 1=奇数
}];
await oddEvenPool.placeBets(bets, referrerAddress);
```

### 6. Check Rewards | 查看奖励
```javascript
const rewards = await pool.getUserRewards(userAddress);
// Returns: [pending, claimed, winner, referralWinner, referralBet]
```

### 7. Claim Rewards | 领取奖励
```javascript
const amount = ethers.utils.parseUnits("100", 6); // 100 USDT
await pool.claimRewards(amount);
```

## Round Status | 回合状态

| Status | Value | Description | 描述 |
|--------|-------|-------------|------|
| BETTING | 0 | Open for bets | 开放投注 |
| LOCKED | 1 | Betting closed | 投注关闭 |
| RESULTED | 2 | Result submitted | 结果已提交 |
| SETTLED | 3 | Round settled | 回合已结算 |

## Price Format | 价格格式

Price predictions use 2 decimal places stored as integers:
价格预测使用2位小数存储为整数：

- $87,976.56 → `8797656`
- $100,000.00 → `10000000`
- $50,123.45 → `5012345`

## Common ABIs | 常用ABI

```javascript
const POOL_ABI = [
    "function getCurrentRoundInfo() view returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint8, bool, bool)",
    "function placeBets((uint256,uint256)[] bets, address referrer)",
    "function getUserRewards(address user) view returns (uint256, uint256, uint256, uint256, uint256)",
    "function claimRewards(uint256 amount)",
    "function getUserBets(uint256 roundId, address user) view returns ((uint256,uint256)[])"
];

const USDT_ABI = [
    "function approve(address spender, uint256 amount) returns (bool)",
    "function balanceOf(address account) view returns (uint256)",
    "function allowance(address owner, address spender) view returns (uint256)"
];
```

## Error Handling | 错误处理

```javascript
try {
    await contract.someFunction();
} catch (error) {
    if (error.code === 'INSUFFICIENT_FUNDS') {
        console.log('Insufficient balance');
    } else if (error.message.includes('Round not in betting phase')) {
        console.log('Betting is closed for this round');
    } else {
        console.error('Transaction failed:', error);
    }
}
```

## Gas Optimization | Gas优化

```javascript
// Estimate gas before transaction | 交易前估算gas
const gasEstimate = await contract.estimateGas.placeBets(bets, referrer);
const gasPrice = await provider.getGasPrice();

// Add 20% buffer | 增加20%缓冲
const gasLimit = gasEstimate.mul(120).div(100);

// Send with custom gas | 使用自定义gas发送
await contract.placeBets(bets, referrer, { gasLimit, gasPrice });
```

## Network Configuration | 网络配置

```javascript
// BSC Mainnet
const BSC_MAINNET = {
    chainId: '0x38',
    chainName: 'BSC Mainnet',
    rpcUrls: ['https://bsc-dataseed.binance.org/'],
    nativeCurrency: { symbol: 'BNB', decimals: 18 },
    blockExplorerUrls: ['https://bscscan.com/']
};

// BSC Testnet
const BSC_TESTNET = {
    chainId: '0x61',
    chainName: 'BSC Testnet',
    rpcUrls: ['https://data-seed-prebsc-1-s1.binance.org:8545/'],
    nativeCurrency: { symbol: 'BNB', decimals: 18 },
    blockExplorerUrls: ['https://testnet.bscscan.com/']
};
```

## Event Listeners | 事件监听

```javascript
// Listen for round events | 监听回合事件
pricePool.on('RoundStarted', (roundId, startTime) => {
    console.log(`Round ${roundId} started at ${new Date(startTime * 1000)}`);
});

pricePool.on('BetPlaced', (user, roundId, betCounts, betValue) => {
    console.log(`User ${user} placed ${betCounts} bets on ${betValue}`);
});

pricePool.on('RewardsClaimed', (user, amount) => {
    console.log(`User ${user} claimed ${ethers.utils.formatUnits(amount, 6)} USDT`);
});
```

## Utility Functions | 实用函数

```javascript
// Format price for display | 格式化价格显示
function formatPrice(priceInt) {
    return (priceInt / 100).toLocaleString('en-US', {
        style: 'currency',
        currency: 'USD'
    });
}

// Format USDT amount | 格式化USDT数量
function formatUSDT(amount) {
    return ethers.utils.formatUnits(amount, 6);
}

// Convert price to contract format | 将价格转换为合约格式
function toContractPrice(priceString) {
    return Math.floor(parseFloat(priceString) * 100);
}

// Check if round is bettable | 检查回合是否可投注
function canBet(roundInfo) {
    return roundInfo.status === 0 && Date.now() < roundInfo.endBettingTime * 1000;
}
```

## Testing Checklist | 测试清单

- [ ] Wallet connection works | 钱包连接正常
- [ ] USDT approval successful | USDT授权成功
- [ ] Round information loads | 回合信息加载
- [ ] Bets can be placed | 可以下注
- [ ] Rewards display correctly | 奖励显示正确
- [ ] Claims work properly | 领取功能正常
- [ ] Error handling works | 错误处理正常
- [ ] Gas estimation accurate | Gas估算准确

## Common Issues | 常见问题

1. **Transaction Reverted | 交易回滚**
   - Check round status | 检查回合状态
   - Verify USDT approval | 验证USDT授权
   - Ensure sufficient balance | 确保余额充足

2. **High Gas Fees | 高Gas费用**
   - Use gas estimation | 使用Gas估算
   - Check network congestion | 检查网络拥堵
   - Consider transaction timing | 考虑交易时机

3. **Connection Issues | 连接问题**
   - Verify network settings | 验证网络设置
   - Check RPC endpoints | 检查RPC端点
   - Refresh wallet connection | 刷新钱包连接