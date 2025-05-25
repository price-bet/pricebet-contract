#!/bin/bash
# simple_place_bets.sh
# BET_COUNT=5 BET_VALUE=5000000 ./simple_single_bet.sh

TEST_RPC_URL=http://127.0.0.1:8545
TEST_PRIVATE_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 #anvil[0]
TEST_OWNER_PRIVATE_KEY=0x2a871d0798f97d79848a013d4936a73bf4cc922c825d33c1cf7073dff6d409c6

# 从配置文件读取地址
POOL_ADDRESS=$(jq -r '.pricePrediction.pool' script/deployments/deployedContracts.json)
USDT_ADDRESS=$(jq -r '.pricePrediction.usdt' script/deployments/deployedContracts.json)

# 参数 - Bet 结构体参数
BET_COUNT_1=${BET_COUNT_1:-1}        # 第一个下注的次数
BET_VALUE_1=${BET_VALUE_1:-100000000} # 第一个下注的金额 (10 USDT)

BET_COUNT_2=${BET_COUNT_2:-2}        # 第二个下注的次数
BET_VALUE_2=${BET_VALUE_2:-50000000}  # 第二个下注的金额 (5 USDT)

# 推荐人地址（可选）
REFERRER=${REFERRER:-0x0000000000000000000000000000000000000000}

echo "Pool: $POOL_ADDRESS"
echo "USDT: $USDT_ADDRESS"
echo "Bet 1: Count=$BET_COUNT_1, Value=$BET_VALUE_1"
echo "Bet 2: Count=$BET_COUNT_2, Value=$BET_VALUE_2"
echo "Referrer: $REFERRER"

# 计算总金额
TOTAL_AMOUNT=$((BET_COUNT_1 * BET_VALUE_1 + BET_COUNT_2 * BET_VALUE_2))
echo "Total Amount: $TOTAL_AMOUNT"

# 1. 授权 USDT（如果需要）
echo "Approving USDT..."
cast send $USDT_ADDRESS \
    "approve(address,uint256)" \
    $POOL_ADDRESS \
    0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff \
    --private-key $TEST_PRIVATE_KEY \
    --rpc-url $TEST_RPC_URL

# 2. 下注 - 使用 placeBets 函数
echo "Placing bets..."
cast send $POOL_ADDRESS \
    "placeBets((uint256,uint256)[],address)" \
    "[($BET_COUNT_1,$BET_VALUE_1),($BET_COUNT_2,$BET_VALUE_2)]" \
    $REFERRER \
    --private-key $TEST_PRIVATE_KEY \
    --rpc-url $TEST_RPC_URL \
    --gas-limit 5000000

echo "Done!"
