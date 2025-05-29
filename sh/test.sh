#!/bin/bash
# btc_prediction_betting.sh - 一键BTC价格预测下注系统

TEST_RPC_URL=http://127.0.0.1:8545
MAX_BET_COUNT=20
ONE_USDT=1000000  # USDT 6位小数

# 用户私钥和名称
USER_KEYS=(
    "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"  # user0
    "0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d"  # user1
    "0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a"  # user2
    "0x7c852118294e51e653712a81e05800f419141751be58f605c371e15141b007a6"  # user3
    "0x47e179ec197488593b187f80a00eb0da91f1b9d0b13f8733639f19c30a34926a"  # user4
)

USER_NAMES=("user0" "user1" "user2" "user3" "user4")

# 从配置文件读取合约地址
POOL_ADDRESS=$(jq -r '.pricePrediction.pool' script/deployments/deployedContracts.json)
USDT_ADDRESS=$(jq -r '.pricePrediction.usdt' script/deployments/deployedContracts.json)

echo "🎰 BTC Price Prediction Betting System"
echo "======================================"
echo "Pool: $POOL_ADDRESS"
echo "USDT: $USDT_ADDRESS"
echo "Max bet count per transaction: $MAX_BET_COUNT (每注 1 USDT)"
echo "1 USDT = $ONE_USDT wei"
echo ""

# 函数：获取用户地址
get_user_address() {
    local user_index=$1
    cast wallet address --private-key ${USER_KEYS[$user_index]}
}

# 函数：检查和分发USDT
distribute_usdt() {
    echo "💰 Step 1: Checking and distributing USDT..."

    local distributor_key=${USER_KEYS[0]}  # user0作为分发者
    local distributor_address=$(get_user_address 0)
    local amount_per_user=$((100 * ONE_USDT))  # 每人100 USDT

    # 检查分发者余额
    local distributor_balance=$(cast call $USDT_ADDRESS "balanceOf(address)" $distributor_address --rpc-url $TEST_RPC_URL)
    local distributor_balance_dec=$(cast to-dec $distributor_balance)
    local distributor_usdt=$((distributor_balance_dec / ONE_USDT))

    echo "  Distributor ($distributor_address) balance: $distributor_usdt USDT"

    # 给用户1-4分发USDT（如果需要的话）
    for i in {1..4}; do
        local target_address=$(get_user_address $i)
        local user_name=${USER_NAMES[$i]}

        # 检查目标用户当前余额
        local current_balance=$(cast call $USDT_ADDRESS "balanceOf(address)" $target_address --rpc-url $TEST_RPC_URL)
        local current_balance_dec=$(cast to-dec $current_balance)
        local current_usdt=$((current_balance_dec / ONE_USDT))

        if [ $current_usdt -lt 50 ]; then  # 如果余额少于50 USDT就补充
            echo "  📤 Sending 100 USDT to $user_name ($target_address)..."

            local tx_hash=$(cast send $USDT_ADDRESS \
                "transfer(address,uint256)" \
                $target_address \
                $amount_per_user \
                --private-key $distributor_key \
                --rpc-url $TEST_RPC_URL 2>/dev/null)

            if echo "$tx_hash" | grep -q "transactionHash"; then
                echo "     ✅ Success"
            else
                echo "     ❌ Failed"
            fi
        else
            echo "  ✅ $user_name already has sufficient balance ($current_usdt USDT)"
        fi
    done
    echo ""
}

# 函数：下注
place_bet() {
    local user_index=$1
    local bet_count=$2
    local btc_price=$3
    local referrer=${4:-0x0000000000000000000000000000000000000000}

    if [ $user_index -ge ${#USER_KEYS[@]} ]; then
        echo "❌ Invalid user index: $user_index"
        return 1
    fi

    local private_key=${USER_KEYS[$user_index]}
    local user_name=${USER_NAMES[$user_index]}
    local user_address=$(get_user_address $user_index)

    echo "🔹 User: $user_name ($user_address)"
    echo "   Bet $bet_count: $bet_count 注 @ \$${btc_price} BTC (需要 $bet_count USDT)"

    # 验证下注数量
    if [ $bet_count -gt $MAX_BET_COUNT ] || [ $bet_count -lt 1 ]; then
        echo "   ❌ Invalid bet count: $bet_count (must be 1-$MAX_BET_COUNT)"
        return 1
    fi

    # 计算需要的USDT
    local total_usdt_needed=$((bet_count * ONE_USDT))
    echo "   Total USDT Needed: $bet_count USDT ($total_usdt_needed wei)"

    # 检查余额
    local balance=$(cast call $USDT_ADDRESS "balanceOf(address)" $user_address --rpc-url $TEST_RPC_URL)
    local balance_decimal=$(cast to-dec $balance)
    local balance_usdt=$((balance_decimal / ONE_USDT))

    echo "   USDT Balance: $balance_usdt USDT ($balance_decimal wei)"

    if [ $balance_decimal -lt $total_usdt_needed ]; then
        echo "   ❌ Insufficient balance"
        return 1
    fi

    # 检查和设置授权（使用合理的授权金额避免整数溢出）
    local allowance=$(cast call $USDT_ADDRESS "allowance(address,address)" $user_address $POOL_ADDRESS --rpc-url $TEST_RPC_URL)
    local allowance_decimal=$(cast to-dec $allowance)

    if [ $allowance_decimal -lt $total_usdt_needed ]; then
        echo "   📝 Approving USDT..."
        local approve_amount=$((total_usdt_needed * 10))  # 10倍余量，避免重复授权

        local approve_tx=$(cast send $USDT_ADDRESS \
            "approve(address,uint256)" \
            $POOL_ADDRESS \
            $approve_amount \
            --private-key $private_key \
            --rpc-url $TEST_RPC_URL 2>/dev/null)

        if echo "$approve_tx" | grep -q "transactionHash"; then
            echo "   ✅ Approval successful"
        else
            echo "   ❌ Approval failed"
            return 1
        fi
    else
        echo "   ✅ Already approved"
    fi

    # 下注
    echo "   🎯 Placing bets: [($bet_count,$btc_price)]"
    local tx_hash=$(cast send $POOL_ADDRESS \
        "placeBets((uint256,uint256)[],address)" \
        "[($bet_count,$btc_price)]" \
        $referrer \
        --private-key $private_key \
        --rpc-url $TEST_RPC_URL \
        --gas-limit 500000 2>/dev/null)

    # 检查交易结果
    if echo "$tx_hash" | grep -q "transactionHash"; then
        local tx_id=$(echo "$tx_hash" | grep "transactionHash" | awk '{print $2}')
        echo "   ✅ Success! TX: $tx_id"
    else
        echo "   ❌ Failed: $tx_hash"

        # 尝试模拟调用获取错误信息
        echo "   🔍 Debugging..."
        cast call $POOL_ADDRESS \
            "placeBets((uint256,uint256)[],address)" \
            "[($bet_count,$btc_price)]" \
            $referrer \
            --from $user_address \
            --rpc-url $TEST_RPC_URL 2>&1 | head -3
    fi
    echo ""
}

# 函数：显示最终状态
show_final_status() {
    echo "📊 Final Status Summary:"
    echo "========================"

    for i in {0..4}; do
        local user_address=$(get_user_address $i)
        local user_name=${USER_NAMES[$i]}

        # 获取USDT余额
        local balance=$(cast call $USDT_ADDRESS "balanceOf(address)" $user_address --rpc-url $TEST_RPC_URL)
        local balance_dec=$(cast to-dec $balance)
        local balance_usdt=$((balance_dec / ONE_USDT))

        echo "$user_name ($user_address): $balance_usdt USDT remaining"
    done

    echo ""
    echo "🎯 Bet Summary:"
    echo "user0: 5注 @ \$105,000 (看涨)"
    echo "user1: 10注 @ \$108,000 (强烈看涨)"
    echo "user2: 15注 @ \$95,000 (看跌)"
    echo "user3: 20注 @ \$120,000 (极度看涨)"
    echo "user4: 8注 @ \$100,000 (保守预测)"
}

# 主程序开始
echo "🚀 Starting BTC price prediction betting..."
echo ""

# Step 1: 分发USDT
distribute_usdt

# Step 2: 执行下注
echo "📊 Step 2: Placing BTC price prediction bets..."

# user0: 5注看涨至 $105,000
place_bet 0 5 105000

# user1: 10注强烈看涨至 $108,000
place_bet 1 10 108000

# user2: 15注看跌至 $95,000
place_bet 2 15 95000

# user3: 20注极度看涨至 $120,000
place_bet 3 20 120000

# user4: 8注保守预测 $100,000
place_bet 4 8 100000

echo "🎉 All BTC price prediction bets completed!"
echo ""

# Step 3: 显示最终状态
show_final_status

echo ""
echo "✨ Betting system execution completed successfully!"
echo "Check the blockchain explorer for detailed transaction information."
