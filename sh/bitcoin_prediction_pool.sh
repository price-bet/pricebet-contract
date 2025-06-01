#!/bin/bash

# bitcoin_prediction_pool.sh
# Bitcoin Prediction Pool Management Script
set -e

# 项目根目录
PROJECT_ROOT=$(pwd)
DEPLOYMENT_JSON="$PROJECT_ROOT/script/deployments/deployedContracts.json"

# 默认私钥设置（仅用于测试环境，生产环境请使用环境变量）
DEFAULT_PRIVATE_KEY="0x2a871d0798f97d79848a013d4936a73bf4cc922c825d33c1cf7073dff6d409c6"
DEFAULT_USER1_PRIVATE_KEY="0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d"
DEFAULT_USER2_PRIVATE_KEY="0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a"
DEFAULT_USER3_PRIVATE_KEY="0x7c852118294e51e653712a81e05800f419141751be58f605c371e15141b007a6"
DEFAULT_REFERRER_PRIVATE_KEY="0x47e179ec197488593b187f80a00eb0da91f1b9d0b13f8733639f19c30a34926a"

USDT_DECIMALS=6
ONE_USDT=$((10**USDT_DECIMALS))
MINT_AMOUNT=$((10000 * ONE_USDT))  # 10000 USDT

# 加载环境变量
if [ -f .env ]; then
  source .env
fi

# 时间戳格式化函数
format_timestamp() {
  if [[ "$1" =~ e ]]; then
    timestamp=$(echo "$1" | awk '{printf "%.0f", $1}')
  else
    timestamp=$(echo "$1" | grep -o '^[0-9]*')
  fi
  if [ -z "$timestamp" ]; then
    echo "无效时间戳"
    return 1
  fi
  if [[ "$OSTYPE" == "darwin"* ]]; then
    date -r "$timestamp" "+%Y-%m-%d %H:%M:%S"
  else
    date -d "@$timestamp" "+%Y-%m-%d %H:%M:%S"
  fi
}

# 从JSON文件加载合约地址
load_from_json() {
  if [ -f "$DEPLOYMENT_JSON" ]; then
    echo "从JSON文件加载合约地址: $DEPLOYMENT_JSON"

    # 使用jq读取JSON文件
    if command -v jq &> /dev/null; then
      POOL_ADDRESS=$(jq -r '.pricePrediction.pool' "$DEPLOYMENT_JSON")
      PREDICTION_VAULT_ADDRESS=$(jq -r '.pricePrediction.vault' "$DEPLOYMENT_JSON")
      USDT_ADDRESS=$(jq -r '.pricePrediction.usdt' "$DEPLOYMENT_JSON")
      BTC_PRICE_FEED_ADDRESS=$(jq -r '.pricePrediction.btcPriceFeed' "$DEPLOYMENT_JSON")
      AUTOMATION_REGISTRY_ADDRESS=$(jq -r '.pricePrediction.automationRegistry' "$DEPLOYMENT_JSON")
      ODDEVEN_POOL_ADDRESS=$(jq -r '.oddEven.pool' "$DEPLOYMENT_JSON")
      ODDEVEN_VAULT_ADDRESS=$(jq -r '.oddEven.vault' "$DEPLOYMENT_JSON")

      # 检查是否成功读取
      if [ "$POOL_ADDRESS" != "null" ]; then
        echo "成功从JSON加载合约地址"
        return 0
      fi
    else
      echo "警告: 未找到jq工具，无法解析JSON文件"
    fi
  fi

  echo "未能从JSON文件加载合约地址"
  return 1
}

# 从环境变量加载合约地址
load_from_env() {
  echo "从环境变量加载合约地址"

  # 检查必要的环境变量
  if [ -z "$POOL_ADDRESS" ]; then
    echo "警告: 未设置 POOL_ADDRESS 环境变量，使用默认值"
    POOL_ADDRESS="0x5FbDB2315678afecb367f032d93F642f64180aa3"
  fi

  # 其他地址可以为空，使用默认值
  PREDICTION_VAULT_ADDRESS=${PREDICTION_VAULT_ADDRESS:-"0xe7f1725E7734CE288F8367e1Bb143E90bb3F8db7"}
  USDT_ADDRESS=${USDT_ADDRESS:-"0x9fE46736679d2D9a65F0992F2272dE9f3c7fa6e0"}
  BTC_PRICE_FEED_ADDRESS=${BTC_PRICE_FEED_ADDRESS:-"0xCf7Ed3AccA5a467e9e704C703E8D87F634fB0Fc9"}
  AUTOMATION_REGISTRY_ADDRESS=${AUTOMATION_REGISTRY_ADDRESS:-"0xDc64a140Aa3E981100a9becA4E685f962f0cF6C9"}
  ODDEVEN_POOL_ADDRESS=${ODDEVEN_POOL_ADDRESS:-"0x5FC8d32690cc91D4c39d9d3abcBD16989F875707"}
  ODDEVEN_VAULT_ADDRESS=${ODDEVEN_VAULT_ADDRESS:-"0x0165878A594ca255338adfa4d48449f69242Eb8F"}

  echo "成功从环境变量加载合约地址"
  return 0
}

# 尝试加载合约地址
load_contract_addresses() {
  # 首先尝试从JSON加载
  if ! load_from_json; then
    # 如果失败，尝试从环境变量加载
    if ! load_from_env; then
      echo "错误: 无法加载合约地址，请确保JSON文件存在或环境变量已设置"
      exit 1
    fi
  fi

  # 打印加载的地址
  echo "价格预测池地址: $POOL_ADDRESS"
  echo "预测金库地址: $PREDICTION_VAULT_ADDRESS"
  echo "USDT地址: $USDT_ADDRESS"
  echo "BTC价格预言机地址: $BTC_PRICE_FEED_ADDRESS"
  echo "自动化注册表地址: $AUTOMATION_REGISTRY_ADDRESS"
  echo "奇偶池地址: $ODDEVEN_POOL_ADDRESS"
  echo "奇偶金库地址: $ODDEVEN_VAULT_ADDRESS"
}

# 加载私钥
load_private_keys() {
  # 使用环境变量或默认值
  PRIVATE_KEY=${PRIVATE_KEY:-$DEFAULT_PRIVATE_KEY}
  USER1_PRIVATE_KEY=${USER1_PRIVATE_KEY:-$DEFAULT_USER1_PRIVATE_KEY}
  USER2_PRIVATE_KEY=${USER2_PRIVATE_KEY:-$DEFAULT_USER2_PRIVATE_KEY}
  USER3_PRIVATE_KEY=${USER3_PRIVATE_KEY:-$DEFAULT_USER3_PRIVATE_KEY}
  REFERRER_PRIVATE_KEY=${REFERRER_PRIVATE_KEY:-$DEFAULT_REFERRER_PRIVATE_KEY}

  # 检查主私钥是否设置
  if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 未设置主私钥"
    exit 1
  fi

  echo "私钥已加载"
}

# 默认值设置
RPC_URL=${RPC_URL:-"http://localhost:8545"}

# 用户地址
USER1_ADDRESS=${USER1_ADDRESS:-"0x70997970C51812dc3A010C7d01b50e0d17dc79C8"}
USER2_ADDRESS=${USER2_ADDRESS:-"0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC"}
USER3_ADDRESS=${USER3_ADDRESS:-"0x90F79bf6EB2c4f870365E785982E1f101E93b906"}
REFERRER_ADDRESS=${REFERRER_ADDRESS:-"0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65"}

# USDT相关函数
mint_usdt_to_user() {
  local USER_ADDRESS=$1
  local AMOUNT=${2:-$MINT_AMOUNT}
  echo "🪙 为用户 $USER_ADDRESS 铸造 $((AMOUNT / ONE_USDT)) USDT"
  local CURRENT_BALANCE=$(cast call $USDT_ADDRESS "balanceOf(address)" $USER_ADDRESS --rpc-url $RPC_URL)
  local CURRENT_BALANCE_DEC=$(cast to-dec $CURRENT_BALANCE 2>/dev/null || echo "0")
  local CURRENT_BALANCE_READABLE=$((CURRENT_BALANCE_DEC / ONE_USDT))
  echo "  当前余额: $CURRENT_BALANCE_READABLE USDT"
  if [ $CURRENT_BALANCE_DEC -ge $AMOUNT ]; then
    echo "  ✅ 余额充足，跳过铸造"
    return 0
  fi
  echo "  🔨 尝试铸造USDT..."
  local MINT_RESULT=$(cast send $USDT_ADDRESS \
    "mint(address,uint256)" \
    $USER_ADDRESS \
    $AMOUNT \
    --private-key $PRIVATE_KEY \
    --rpc-url $RPC_URL 2>&1)
  if echo "$MINT_RESULT" | grep -q "status.*1"; then
    echo "  ✅ 铸造成功"
    return 0
  fi
  echo "  🔄 尝试从owner转账..."
  local OWNER_ADDRESS=$(cast wallet address --private-key $PRIVATE_KEY)
  local OWNER_BALANCE=$(cast call $USDT_ADDRESS "balanceOf(address)" $OWNER_ADDRESS --rpc-url $RPC_URL)
  local OWNER_BALANCE_DEC=$(cast to-dec $OWNER_BALANCE 2>/dev/null || echo "0")
  if [ $OWNER_BALANCE_DEC -ge $AMOUNT ]; then
    local TRANSFER_RESULT=$(cast send $USDT_ADDRESS \
      "transfer(address,uint256)" \
      $USER_ADDRESS \
      $AMOUNT \
      --private-key $PRIVATE_KEY \
      --rpc-url $RPC_URL 2>&1)
    if echo "$TRANSFER_RESULT" | grep -q "status.*1"; then
      echo "  ✅ 转账成功"
      return 0
    fi
  fi
  echo "  🔄 尝试先给owner铸造..."
  local MINT_TO_OWNER=$(cast send $USDT_ADDRESS \
    "mint(uint256)" \
    $AMOUNT \
    --private-key $PRIVATE_KEY \
    --rpc-url $RPC_URL 2>&1)
  if echo "$MINT_TO_OWNER" | grep -q "status.*1"; then
    echo "  ✅ 给owner铸造成功，现在转账..."
    local TRANSFER_RESULT=$(cast send $USDT_ADDRESS \
      "transfer(address,uint256)" \
      $USER_ADDRESS \
      $AMOUNT \
      --private-key $PRIVATE_KEY \
      --rpc-url $RPC_URL 2>&1)
    if echo "$TRANSFER_RESULT" | grep -q "status.*1"; then
      echo "  ✅ 转账成功"
      return 0
    fi
  fi
  echo "  ❌ 所有铸造方法都失败了"
  return 1
}

approve_usdt_to_vault() {
  local USER_ADDRESS=$1
  local USER_PRIVATE_KEY=$2
  local VAULT_ADDRESS=$3
  local AMOUNT=${4:-$((1000000 * ONE_USDT))}  # 默认授权1百万USDT
  echo "🔐 为用户 $USER_ADDRESS 授权 $((AMOUNT / ONE_USDT)) USDT 给vault $VAULT_ADDRESS"
  local CURRENT_ALLOWANCE=$(cast call $USDT_ADDRESS "allowance(address,address)" $USER_ADDRESS $VAULT_ADDRESS --rpc-url $RPC_URL)
  local CURRENT_ALLOWANCE_DEC=$(cast to-dec $CURRENT_ALLOWANCE 2>/dev/null || echo "0")
  local CURRENT_ALLOWANCE_READABLE=$((CURRENT_ALLOWANCE_DEC / ONE_USDT))
  echo "  当前授权额度: $CURRENT_ALLOWANCE_READABLE USDT"
  if [ $CURRENT_ALLOWANCE_DEC -ge $AMOUNT ]; then
    echo "  ✅ 授权额度充足，跳过授权"
    return 0
  fi
  echo "  🔓 执行授权..."
  local APPROVE_RESULT=$(cast send $USDT_ADDRESS \
    "approve(address,uint256)" \
    $VAULT_ADDRESS \
    $AMOUNT \
    --private-key $USER_PRIVATE_KEY \
    --rpc-url $RPC_URL 2>&1)
  if echo "$APPROVE_RESULT" | grep -q "status.*1"; then
    echo "  ✅ 授权成功"
    return 0
  else
    echo "  ❌ 授权失败: $APPROVE_RESULT"
    return 1
  fi
}

prepare_user_account() {
  local USER_ADDRESS=$1
  local USER_PRIVATE_KEY=$2
  local VAULT_ADDRESS=$3
  echo "🔧 准备用户账户: $USER_ADDRESS"
  if ! mint_usdt_to_user $USER_ADDRESS $MINT_AMOUNT; then
    echo "❌ 为用户 $USER_ADDRESS 铸造USDT失败"
    return 1
  fi
  if ! approve_usdt_to_vault $USER_ADDRESS $USER_PRIVATE_KEY $VAULT_ADDRESS; then
    echo "❌ 为用户 $USER_ADDRESS 授权vault失败"
    return 1
  fi
  local FINAL_BALANCE=$(cast call $USDT_ADDRESS "balanceOf(address)" $USER_ADDRESS --rpc-url $RPC_URL)
  local FINAL_BALANCE_DEC=$(cast to-dec $FINAL_BALANCE)
  local FINAL_BALANCE_READABLE=$((FINAL_BALANCE_DEC / ONE_USDT))
  local FINAL_ALLOWANCE=$(cast call $USDT_ADDRESS "allowance(address,address)" $USER_ADDRESS $VAULT_ADDRESS --rpc-url $RPC_URL)
  local FINAL_ALLOWANCE_DEC=$(cast to-dec $FINAL_ALLOWANCE)
  local FINAL_ALLOWANCE_READABLE=$((FINAL_ALLOWANCE_DEC / ONE_USDT))
  echo "  ✅ 用户准备完成:"
  echo "     USDT余额: $FINAL_BALANCE_READABLE USDT"
  echo "     Vault授权: $FINAL_ALLOWANCE_READABLE USDT"
  return 0
}

# 获取用户私钥
get_user_private_key() {
  local USER_ADDRESS=$1
  if [ "$USER_ADDRESS" = "$USER1_ADDRESS" ]; then
    echo $USER1_PRIVATE_KEY
  elif [ "$USER_ADDRESS" = "$USER2_ADDRESS" ]; then
    echo $USER2_PRIVATE_KEY
  elif [ "$USER_ADDRESS" = "$USER3_ADDRESS" ]; then
    echo $USER3_PRIVATE_KEY
  elif [ "$USER_ADDRESS" = "$REFERRER_ADDRESS" ]; then
    echo $REFERRER_PRIVATE_KEY
  else
    echo ""
  fi
}

# 解析价格预测池用户投注数据 - 改进版本
parse_price_user_bets() {
  local RAW_DATA="$1"

  if [ -z "$RAW_DATA" ] || [ "$RAW_DATA" = "0x" ]; then
    echo "用户在当前回合没有投注"
    return
  fi

  echo "原始返回数据: $RAW_DATA"

  # 尝试使用 cast 解码结构体数组
  # CommonStorage.Bet[] 结构: [(uint256 betCounts, uint256 betValue), ...]
  local DECODED_DATA=$(cast abi-decode "getUserBets(uint256,address)((uint256,uint256)[])" "$RAW_DATA" 2>/dev/null)

  if [ $? -eq 0 ] && [ ! -z "$DECODED_DATA" ]; then
    echo "解码后数据: $DECODED_DATA"

    # 解析数组长度和元素
    # 格式通常是: [[(betCounts1,betValue1),(betCounts2,betValue2),...]]

    # 移除外层括号并分割
    local CLEAN_DATA=$(echo "$DECODED_DATA" | sed 's/^\[\[//' | sed 's/\]\]$//')

    if [ ! -z "$CLEAN_DATA" ]; then
      echo "用户投注详情:"

      # 使用正则表达式匹配每个投注记录 (betCounts,betValue)
      local BET_INDEX=1

      # 分割每个投注记录，格式: (count,value),(count,value)...
      echo "$CLEAN_DATA" | grep -oE '\([^)]+\)' | while read -r BET_PAIR; do
        # 移除括号
        BET_PAIR=$(echo "$BET_PAIR" | tr -d '()')

        # 分割 betCounts 和 betValue
        IFS=',' read -r BET_COUNTS BET_VALUE <<< "$BET_PAIR"

        echo "  投注 $BET_INDEX: 数量(betCounts)=$BET_COUNTS, 价格(betValue)=$BET_VALUE"
        BET_INDEX=$((BET_INDEX + 1))
      done
    else
      echo "用户在当前回合没有投注"
    fi
  else
    echo "解码失败，尝试手动解析..."
    manual_parse_user_bets "$RAW_DATA"
  fi
}

# 手动解析用户投注数据（备用方案）
manual_parse_user_bets() {
  local RAW_DATA="$1"

  # 移除 0x 前缀
  local HEX_DATA=${RAW_DATA#0x}

  if [ ${#HEX_DATA} -lt 64 ]; then
    echo "数据长度不足，可能没有投注"
    return
  fi

  # 前32字节是数组偏移量，跳过
  # 接下来32字节是数组长度
  local ARRAY_LENGTH_HEX=${HEX_DATA:64:64}
  local ARRAY_LENGTH=$((0x$ARRAY_LENGTH_HEX))

  echo "投注记录数量: $ARRAY_LENGTH"

  if [ "$ARRAY_LENGTH" -eq 0 ]; then
    echo "用户在当前回合没有投注"
    return
  fi

  echo "用户投注详情:"

  # 每个 Bet 结构体占用64字节 (32字节 betCounts + 32字节 betValue)
  for ((i=0; i<ARRAY_LENGTH; i++)); do
    # 计算偏移量：128字节头部 + i * 64字节每个结构体
    local OFFSET=$((128 + i * 64))

    # 提取 betCounts (前32字节)
    local BET_COUNTS_HEX=${HEX_DATA:$OFFSET:64}
    local BET_COUNTS=$((0x$BET_COUNTS_HEX))

    # 提取 betValue (后32字节)
    local BET_VALUE_OFFSET=$((OFFSET + 64))
    local BET_VALUE_HEX=${HEX_DATA:$BET_VALUE_OFFSET:64}
    local BET_VALUE=$((0x$BET_VALUE_HEX))

    echo "  投注 $((i+1)): 数量(betCounts)=$BET_COUNTS, 价格(betValue)=$BET_VALUE"
  done
}
# 解析奇偶池用户投注数据
parse_oddeven_user_bets() {
  local RAW_DATA="$1"

  if [ -z "$RAW_DATA" ] || [ "$RAW_DATA" = "0x" ]; then
    echo "用户在当前回合没有投注"
    return
  fi

  echo "原始返回数据: $RAW_DATA"
  
  # 移除 0x 前缀
  local HEX_DATA=${RAW_DATA#0x}
  
  # 检查数据长度，判断是简单结构还是复杂结构
  if [ ${#HEX_DATA} -eq 128 ]; then
    # 简单结构：(uint256 oddBets, uint256 evenBets)
    parse_simple_oddeven_bets "$RAW_DATA"
  elif [ ${#HEX_DATA} -gt 128 ]; then
    # 复杂结构：可能是 Bet[] 数组
    parse_complex_oddeven_bets "$RAW_DATA"
  else
    echo "数据长度不足，可能没有投注"
    return
  fi
}

# 解析简单的奇偶投注结构
parse_simple_oddeven_bets() {
  local RAW_DATA="$1"
  local HEX_DATA=${RAW_DATA#0x}
  
  # 前32字节是奇数投注
  local ODD_BETS_HEX=${HEX_DATA:0:64}
  local ODD_BETS=$((0x$ODD_BETS_HEX))
  
  # 后32字节是偶数投注
  local EVEN_BETS_HEX=${HEX_DATA:64:64}
  local EVEN_BETS=$((0x$EVEN_BETS_HEX))
  
  echo "用户投注详情（简单结构）:"
  echo "  奇数投注: $ODD_BETS"
  echo "  偶数投注: $EVEN_BETS"
  echo "  总投注: $((ODD_BETS + EVEN_BETS))"
  
  export PARSED_ODD_BETS="$ODD_BETS"
  export PARSED_EVEN_BETS="$EVEN_BETS"
}

# 解析复杂的奇偶投注结构（Bet数组）
parse_complex_oddeven_bets() {
  local RAW_DATA="$1"
  local HEX_DATA=${RAW_DATA#0x}
  
  echo "解析复杂投注结构..."
  
  # 第2个32字节是数组长度
  local ARRAY_LENGTH_HEX=${HEX_DATA:64:64}
  local ARRAY_LENGTH=$((0x$ARRAY_LENGTH_HEX))
  
  echo "投注数组长度: $ARRAY_LENGTH"
  
  local TOTAL_ODD_BETS=0
  local TOTAL_EVEN_BETS=0
  
  # 解析每个投注项
  for ((i=0; i<ARRAY_LENGTH; i++)); do
    local BASE_OFFSET=$((128 + i * 64))
    
    # betCounts
    local BET_COUNTS_HEX=${HEX_DATA:$BASE_OFFSET:64}
    local BET_COUNTS=$((0x$BET_COUNTS_HEX))
    
    # betValue (下一个32字节)
    local BET_VALUE_OFFSET=$((BASE_OFFSET + 64))
    local BET_VALUE_HEX=${HEX_DATA:$BET_VALUE_OFFSET:64}
    local BET_VALUE=$((0x$BET_VALUE_HEX))
    
    echo "投注项 $((i+1)): 数量=$BET_COUNTS, 选择=$BET_VALUE"
    
    if [ "$BET_VALUE" = "1" ]; then
      echo "  -> 奇数投注: $BET_COUNTS"
      TOTAL_ODD_BETS=$((TOTAL_ODD_BETS + BET_COUNTS))
    else
      echo "  -> 偶数投注: $BET_COUNTS"
      TOTAL_EVEN_BETS=$((TOTAL_EVEN_BETS + BET_COUNTS))
    fi
  done
  
  echo ""
  echo "用户投注汇总:"
  echo "  总奇数投注: $TOTAL_ODD_BETS"
  echo "  总偶数投注: $TOTAL_EVEN_BETS"
  echo "  总投注: $((TOTAL_ODD_BETS + TOTAL_EVEN_BETS))"
  
  export PARSED_ODD_BETS="$TOTAL_ODD_BETS"
  export PARSED_EVEN_BETS="$TOTAL_EVEN_BETS"
}


# 显示帮助信息
show_help() {
  echo "比特币价格预测池和奇偶池操作脚本"
  echo ""
  echo "用法: $0 [选项] [命令]"
  echo ""
  echo "价格预测池命令:"
  echo "  price run-round             执行完整价格预测回合流程"
  echo "  price start-round           开始新的价格预测回合 (仅owner)"
  echo "  price check-user <地址>     查询用户在价格池的状态"
  echo "  price place-bet <地址> <价格> <数量> [推荐人]  在价格池下注"
  echo "  price lock-round            锁定当前价格预测回合"
  echo "  price submit-result <价格>  提交价格预测回合结果"
  echo "  price claim-reward <地址>   领取价格池用户奖励"
  echo "  price check-round           查询当前价格预测回合状态"
  echo ""
  echo "奇偶池命令:"
  echo "  oddeven run-round           执行完整奇偶回合流程"
  echo "  oddeven start-round         开始新的奇偶回合 (仅owner)"
  echo "  oddeven check-user <地址>   查询用户在奇偶池的状态"
  echo "  oddeven place-bet <地址> <选择> <数量> [推荐人]  在奇偶池下注 (选择: 0=偶数, 1=奇数)"
  echo "  oddeven lock-round          锁定当前奇偶回合"
  echo "  oddeven submit-result <价格> 提交奇偶回合结果"
  echo "  oddeven claim-reward <地址> 领取奇偶池用户奖励"
  echo "  oddeven check-round         查询当前奇偶回合状态"
  echo ""
  echo "通用命令:"
  echo "  prepare-users               为所有用户准备账户（铸造USDT+授权）"
  echo "  mint-usdt <地址>            为指定用户铸造USDT"
  echo ""
  echo "选项:"
  echo "  -h, --help                  显示帮助信息"
  echo ""
  echo "配置:"
  echo "  1. JSON文件: $DEPLOYMENT_JSON"
  echo "  2. 环境变量 (.env):"
  echo "     RPC_URL                     RPC 节点 URL"
  echo "     POOL_ADDRESS                价格预测池合约地址"
  echo "     PREDICTION_VAULT_ADDRESS    预测金库地址"
  echo "     ODDEVEN_POOL_ADDRESS        奇偶池合约地址"
  echo "     ODDEVEN_VAULT_ADDRESS       奇偶金库地址"
  echo "     USDT_ADDRESS                USDT 合约地址"
  echo "     BTC_PRICE_FEED_ADDRESS      比特币价格预言机地址"
  echo "     PRIVATE_KEY                 操作者私钥"
  echo "     USER1_PRIVATE_KEY           用户1私钥"
  echo "     USER2_PRIVATE_KEY           用户2私钥"
  echo "     USER3_PRIVATE_KEY           用户3私钥"
  echo "     REFERRER_PRIVATE_KEY        推荐人私钥"
}

# 检查必要的环境变量
check_required_vars() {
  local POOL_TYPE=$1
  if [ -z "$RPC_URL" ]; then
    echo "错误: 未设置 RPC_URL"
    exit 1
  fi

  if [ "$POOL_TYPE" = "price" ]; then
    if [ -z "$POOL_ADDRESS" ]; then
      echo "错误: 未设置 POOL_ADDRESS"
      exit 1
    fi
    if [ -z "$PREDICTION_VAULT_ADDRESS" ]; then
      echo "错误: 未设置 PREDICTION_VAULT_ADDRESS"
      exit 1
    fi
  elif [ "$POOL_TYPE" = "oddeven" ]; then
    if [ -z "$ODDEVEN_POOL_ADDRESS" ]; then
      echo "错误: 未设置 ODDEVEN_POOL_ADDRESS"
      exit 1
    fi
    if [ -z "$ODDEVEN_VAULT_ADDRESS" ]; then
      echo "错误: 未设置 ODDEVEN_VAULT_ADDRESS"
      exit 1
    fi
  fi

  if [ -z "$USDT_ADDRESS" ]; then
    echo "错误: 未设置 USDT_ADDRESS"
    exit 1
  fi
}
start_new_price_round() {
  check_required_vars "price"
  if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 未设置 PRIVATE_KEY (owner私钥)"
    exit 1
  fi
  echo "===== 开始新的价格预测回合 ====="
  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  echo "当前回合ID: $CURRENT_ROUND"

  # 检查当前回合状态
  ROUND_INFO=$(cast call $POOL_ADDRESS "getRoundInfo(uint256)(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8,bool,bool)" $CURRENT_ROUND --rpc-url $RPC_URL)
  STATUS=$(echo "$ROUND_INFO" | awk 'NR==9 {printf "%.0f", $1}')

  echo "当前回合状态: $STATUS (0=BETTING, 1=LOCKED, 2=RESULTED, 3=SETTLED)"

  # 如果当前回合还未结算，询问是否继续
  if [ "$STATUS" != "3" ]; then
    echo "警告: 当前回合状态不是已结算状态"
    echo "强制开始新回合可能会影响当前回合的正常流程"
    echo "是否继续开始新回合? (y/n)"
    read CONFIRM
    if [ "$CONFIRM" != "y" ]; then
      echo "操作已取消"
      exit 0
    fi
  fi

  # 发送开始新回合交易
  echo "🚀 发送开始新回合交易..."
  TX=$(cast send --private-key $PRIVATE_KEY --rpc-url $RPC_URL $POOL_ADDRESS "startNewRound()")

  if [ $? -eq 0 ]; then
    echo "✅ 交易已发送: $TX"

    # 获取新回合信息
    sleep 2  # 等待交易确认
    NEW_ROUND=$(cast call $POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
    echo "🎉 新回合已开始，回合ID: $NEW_ROUND"

    # 显示新回合状态
    check_price_round_status
  else
    echo "❌ 交易发送失败"
    exit 1
  fi

  echo "===== 价格预测新回合开始完毕 ====="
}

# 开始新的奇偶回合
start_new_oddeven_round() {
  check_required_vars "oddeven"

  if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 未设置 PRIVATE_KEY (owner私钥)"
    exit 1
  fi

  echo "===== 开始新的奇偶回合 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $ODDEVEN_POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  echo "当前回合ID: $CURRENT_ROUND"

  # 检查当前回合状态
  ROUND_INFO=$(cast call $ODDEVEN_POOL_ADDRESS "getRoundInfo(uint256)(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8,uint256,uint8)" $CURRENT_ROUND --rpc-url $RPC_URL)
  STATUS=$(echo "$ROUND_INFO" | awk 'NR==9 {printf "%.0f", $1}')

  echo "当前回合状态: $STATUS (0=BETTING, 1=LOCKED, 2=RESULTED, 3=SETTLED)"

  # 如果当前回合还未结算，询问是否继续
  if [ "$STATUS" != "3" ]; then
    echo "警告: 当前回合状态不是已结算状态"
    echo "强制开始新回合可能会影响当前回合的正常流程"
    echo "是否继续开始新回合? (y/n)"
    read CONFIRM
    if [ "$CONFIRM" != "y" ]; then
      echo "操作已取消"
      exit 0
    fi
  fi

  # 发送开始新回合交易
  echo "🚀 发送开始新回合交易..."
  TX=$(cast send --private-key $PRIVATE_KEY --rpc-url $RPC_URL $ODDEVEN_POOL_ADDRESS "startNewRound()")

  if [ $? -eq 0 ]; then
    echo "✅ 交易已发送: $TX"

    # 获取新回合信息
    sleep 2  # 等待交易确认
    NEW_ROUND=$(cast call $ODDEVEN_POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
    echo "🎉 新回合已开始，回合ID: $NEW_ROUND"

    # 显示新回合状态
    check_oddeven_round_status
  else
    echo "❌ 交易发送失败"
    exit 1
  fi

  echo "===== 奇偶新回合开始完毕 ====="
}

# ==================== 价格预测池相关函数 ====================

# 查询当前价格预测回合状态
check_price_round_status() {
  check_required_vars "price"

  echo "===== 查询当前价格预测回合状态 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  echo "当前回合ID: $CURRENT_ROUND"

  # 获取回合状态
  ROUND_INFO=$(cast call $POOL_ADDRESS "getRoundInfo(uint256)(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8,bool,bool)" $CURRENT_ROUND --rpc-url $RPC_URL)
  START_TIME=$(echo "$ROUND_INFO" | awk 'NR==2 {printf "%.0f", $1}')
  END_BETTING_TIME=$(echo "$ROUND_INFO" | awk 'NR==3 {printf "%.0f", $1}')
  RESULT_TIME=$(echo "$ROUND_INFO" | awk 'NR==4 {printf "%.0f", $1}')
  SETTLE_TIME=$(echo "$ROUND_INFO" | awk 'NR==5 {printf "%.0f", $1}')
  RESULT_BTC_PRICE=$(echo "$ROUND_INFO" | awk 'NR==6 {printf "%.0f", $1}')
  TOTAL_BET_COUNTS=$(echo "$ROUND_INFO" | awk 'NR==7 {printf "%.0f", $1}')
  WINNER_TOTAL_COUNTS=$(echo "$ROUND_INFO" | awk 'NR==8 {printf "%.0f", $1}')
  STATUS=$(echo "$ROUND_INFO" | awk 'NR==9 {printf "%.0f", $1}')
  IS_LAST_ROUND=$(echo "$ROUND_INFO" | awk 'NR==10')
  IS_CLOSEST_MODE=$(echo "$ROUND_INFO" | awk 'NR==11')

  START_TIME_FORMATTED=$(format_timestamp "$START_TIME")
  END_BETTING_TIME_FORMATTED=$(format_timestamp "$END_BETTING_TIME")
  RESULT_TIME_FORMATTED=$(format_timestamp "$RESULT_TIME")
  SETTLE_TIME_FORMATTED=$(format_timestamp "$SETTLE_TIME")
  echo "回合开始时间: $START_TIME ($START_TIME_FORMATTED)"
  echo "投注结束时间: $END_BETTING_TIME ($END_BETTING_TIME_FORMATTED)"
  echo "结果时间: $RESULT_TIME ($RESULT_TIME_FORMATTED)"
  echo "结算时间: $SETTLE_TIME ($SETTLE_TIME_FORMATTED)"
  echo "BTC结果价格: $RESULT_BTC_PRICE"
  echo "总投注数: $TOTAL_BET_COUNTS"
  echo "获胜总数: $WINNER_TOTAL_COUNTS"
  echo "状态: $STATUS (0=BETTING, 1=LOCKED, 2=RESULTED, 3=SETTLED)"
  echo "是否最后一轮: $IS_LAST_ROUND"
  echo "是否最接近模式: $IS_CLOSEST_MODE"

  # 获取当前时间
  CURRENT_TIME=$(date +%s)
  CURRENT_TIME_FORMATTED=$(format_timestamp "$CURRENT_TIME")
  echo "当前时间: $CURRENT_TIME ($CURRENT_TIME_FORMATTED)"

  # 显示阶段信息
  if [ "$CURRENT_TIME" -lt "$END_BETTING_TIME" ]; then
    echo "当前阶段: 投注中 (距离结束还有 $((END_BETTING_TIME - CURRENT_TIME)) 秒)"
  elif [ "$CURRENT_TIME" -lt "$RESULT_TIME" ]; then
    echo "当前阶段: 已锁定 (距离结果时间还有 $((RESULT_TIME - CURRENT_TIME)) 秒)"
  elif [ "$CURRENT_TIME" -lt "$SETTLE_TIME" ]; then
    echo "当前阶段: 已出结果 (距离结算时间还有 $((SETTLE_TIME - CURRENT_TIME)) 秒)"
  else
    echo "当前阶段: 已结算"
  fi

  echo "===== 价格预测回合状态查询完毕 ====="
}

# 查询价格预测池用户状态
check_price_user_status() {
  check_required_vars "price"

  if [ -z "$1" ]; then
    echo "错误: 未提供用户地址"
    echo "用法: $0 price check-user <用户地址>"
    exit 1
  fi

  USER_ADDRESS=$1
  echo "===== 查询用户 $USER_ADDRESS 在价格预测池的状态 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  echo "当前回合ID: $CURRENT_ROUND"

  # 获取用户投注信息
  echo "正在查询用户投注信息..."
  USER_BETS_RAW=$(cast call $POOL_ADDRESS "getUserBets(uint256,address)" $CURRENT_ROUND $USER_ADDRESS --rpc-url $RPC_URL 2>/dev/null)
  if [ $? -eq 0 ]; then
    echo "查询成功，解析投注数据..."
    parse_price_user_bets "$USER_BETS_RAW"
  else
    echo "查询用户投注信息失败"
  fi

  # 获取用户奖励信息
  echo "正在查询用户奖励信息..."
  USER_REWARDS=$(cast call $POOL_ADDRESS "getUserRewards(address)(uint256,uint256,uint256,uint256,uint256)" $USER_ADDRESS --rpc-url $RPC_URL 2>/dev/null)
  if [ $? -eq 0 ] && [ ! -z "$USER_REWARDS" ]; then
  TOTAL_REWARD=$(echo "$USER_REWARDS" | awk 'NR==1 {printf "%.0f", $1}')
  BETTOR_REWARD=$(echo "$USER_REWARDS" | awk 'NR==2 {printf "%.0f", $1}')
  WINNER_REWARD=$(echo "$USER_REWARDS" | awk 'NR==3 {printf "%.0f", $1}')
  REFERRER_REWARD=$(echo "$USER_REWARDS" | awk 'NR==4 {printf "%.0f", $1}')
  REFERRER_BET_REWARD=$(echo "$USER_REWARDS" | awk 'NR==5 {printf "%.0f", $1}')

  echo "总奖励: $TOTAL_REWARD"
  echo "投注者奖励: $BETTOR_REWARD"
  echo "获胜者奖励: $WINNER_REWARD"
  echo "推荐人奖励: $REFERRER_REWARD"
  echo "推荐人投注奖励: $REFERRER_BET_REWARD"
  else
    echo "查询用户奖励信息失败"
  fi

  # 获取用户USDT余额
  if [ ! -z "$USDT_ADDRESS" ]; then
    USER_BALANCE=$(cast call $USDT_ADDRESS "balanceOf(address)(uint256)" $USER_ADDRESS --rpc-url $RPC_URL 2>/dev/null)
    if [ $? -eq 0 ] && [ ! -z "$USER_BALANCE" ]; then
    USER_BALANCE=$(echo "$USER_BALANCE" | awk '{printf "%.0f", $1}')
    USER_BALANCE_READABLE=$((USER_BALANCE / ONE_USDT))
    echo "USDT余额: $USER_BALANCE_READABLE USDT"
    fi
    USER_ALLOWANCE=$(cast call $USDT_ADDRESS "allowance(address,address)" $USER_ADDRESS $PREDICTION_VAULT_ADDRESS --rpc-url $RPC_URL 2>/dev/null)
    if [ $? -eq 0 ] && [ ! -z "$USER_ALLOWANCE" ]; then
    USER_ALLOWANCE=$(echo "$USER_ALLOWANCE" | awk '{printf "%.0f", $1}')
    USER_ALLOWANCE_READABLE=$((USER_ALLOWANCE / ONE_USDT))
    echo "预测Vault授权额度: $USER_ALLOWANCE_READABLE USDT"
    fi
  fi

  echo "===== 价格预测池用户状态查询完毕 ====="
}

# 价格预测池下注
place_price_bet() {
  check_required_vars "price"

  if [ -z "$1" ] || [ -z "$2" ] || [ -z "$3" ]; then
    echo "错误: 参数不足"
    echo "用法: $0 price place-bet <用户地址> <价格> <数量> [推荐人]"
    exit 1
  fi

  USER_ADDRESS=$1
  BET_VALUE=$2
  BET_COUNT=$3
  REFERRER=${4:-"0x0000000000000000000000000000000000000000"}

  USER_PRIVATE_KEY=$(get_user_private_key $USER_ADDRESS)
  if [ -z "$USER_PRIVATE_KEY" ]; then
    echo "错误: 未找到用户 $USER_ADDRESS 的私钥"
    exit 1
  fi

  echo "===== 用户 $USER_ADDRESS 在价格预测池下注 ====="
  echo "投注价格: $BET_VALUE"
  echo "投注数量: $BET_COUNT"
  echo "推荐人: $REFERRER"

  echo "🔧 准备用户账户..."
  if ! prepare_user_account $USER_ADDRESS $USER_PRIVATE_KEY $PREDICTION_VAULT_ADDRESS; then
    echo "❌ 准备用户账户失败"
    exit 1
  fi
  echo "🎲 执行下注..."
  # 构造投注数据
  # placeBets(Bet[],address)
  # Bet 结构: {uint256 betCounts, uint256 betValue}
  DATA=$(cast calldata "placeBets((uint256,uint256)[],address)" "[(${BET_COUNT},${BET_VALUE})]" "${REFERRER}")

  # 发送交易
  TX=$(cast send --private-key $USER_PRIVATE_KEY --rpc-url $RPC_URL $POOL_ADDRESS $DATA)

  echo "交易已发送: $TX"
  echo "===== 价格预测池下注完成 ====="
}

# 锁定价格预测回合
lock_price_round() {
  check_required_vars "price"

  if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 未设置 PRIVATE_KEY"
    exit 1
  fi

  echo "===== 锁定当前价格预测回合 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  ROUND_INFO=$(cast call $POOL_ADDRESS "getRoundInfo(uint256)(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8,bool,bool)" $CURRENT_ROUND --rpc-url $RPC_URL)
  END_BETTING_TIME=$(echo "$ROUND_INFO" | awk 'NR==3 {printf "%.0f", $1}')
  STATUS=$(echo "$ROUND_INFO" | awk 'NR==9 {printf "%.0f", $1}')

  # 检查回合状态
  if [ "$STATUS" != "0" ]; then
    echo "错误: 当前回合状态不是投注中 (状态: $STATUS)"
    exit 1
  fi

  # 检查是否已到锁定时间
  CURRENT_TIME=$(date +%s)
  if [ "$CURRENT_TIME" -lt "$END_BETTING_TIME" ]; then
    echo "警告: 当前时间 $CURRENT_TIME 还未到投注结束时间 $END_BETTING_TIME"
    echo "是否继续? (y/n)"
    read CONFIRM
    if [ "$CONFIRM" != "y" ]; then
      echo "操作已取消"
      exit 0
    fi
  fi

  # 发送锁定交易
  TX=$(cast send --private-key $PRIVATE_KEY --rpc-url $RPC_URL $POOL_ADDRESS "lockRound()")

  echo "交易已发送: $TX"
  echo "===== 价格预测回合已锁定 ====="
}

# 提交价格预测回合结果
submit_price_result() {
  check_required_vars "price"

  if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 未设置 PRIVATE_KEY"
    exit 1
  fi

  if [ -z "$1" ]; then
    echo "错误: 未提供结果价格"
    echo "用法: $0 price submit-result <价格>"
    exit 1
  fi

  RESULT_PRICE=$1
  echo "===== 提交价格预测回合结果 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  ROUND_INFO=$(cast call $POOL_ADDRESS "getRoundInfo(uint256)(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8,bool,bool)" $CURRENT_ROUND --rpc-url $RPC_URL)
  RESULT_TIME=$(echo "$ROUND_INFO" | awk 'NR==4 {printf "%.0f", $1}')
  STATUS=$(echo "$ROUND_INFO" | awk 'NR==9 {printf "%.0f", $1}')

  # 检查回合状态
  if [ "$STATUS" != "1" ]; then
    echo "错误: 当前回合状态不是已锁定 (状态: $STATUS)"
    exit 1
  fi

  # 检查是否已到结果时间
  CURRENT_TIME=$(date +%s)
  if [ "$CURRENT_TIME" -lt "$RESULT_TIME" ]; then
    echo "警告: 当前时间 $CURRENT_TIME 还未到结果时间 $RESULT_TIME"
    echo "是否继续? (y/n)"
    read CONFIRM
    if [ "$CONFIRM" != "y" ]; then
      echo "操作已取消"
      exit 0
    fi
  fi

  # 设置预言机价格（如果有预言机）
  if [ ! -z "$BTC_PRICE_FEED_ADDRESS" ]; then
    echo "设置预言机价格: ${RESULT_PRICE}000000"
    cast send --private-key $PRIVATE_KEY --rpc-url $RPC_URL $BTC_PRICE_FEED_ADDRESS "setAnswer(int256)" "${RESULT_PRICE}000000"
  fi

  # 提交结果
  TX=$(cast send --private-key $PRIVATE_KEY --rpc-url $RPC_URL $POOL_ADDRESS "submitRoundResult(uint256,uint256)" $CURRENT_ROUND $RESULT_PRICE)

  echo "交易已发送: $TX"
  echo "===== 价格预测回合结果已提交 ====="
}

# 领取价格预测池奖励
claim_price_reward() {
  check_required_vars "price"

  if [ -z "$1" ]; then
    echo "错误: 未提供用户地址"
    echo "用法: $0 price claim-reward <用户地址>"
    exit 1
  fi

  USER_ADDRESS=$1
  USER_PRIVATE_KEY=$(get_user_private_key $USER_ADDRESS)
  if [ -z "$USER_PRIVATE_KEY" ]; then
    echo "错误: 未找到用户 $USER_ADDRESS 的私钥"
    exit 1
  fi

  echo "===== 用户 $USER_ADDRESS 领取价格预测池奖励 ====="

  # 获取用户奖励信息
  USER_REWARDS=$(cast call $POOL_ADDRESS "getUserRewards(address)(uint256,uint256,uint256,uint256,uint256)" $USER_ADDRESS --rpc-url $RPC_URL)
  TOTAL_REWARD=$(echo "$USER_REWARDS" | awk 'NR==1 {printf "%.0f", $1}')

  if [ "$TOTAL_REWARD" = "0" ]; then
    echo "用户没有可领取的奖励"
    exit 0
  fi

  echo "可领取奖励: $TOTAL_REWARD"

  # 发送领取交易
  TX=$(cast send --private-key $USER_PRIVATE_KEY --rpc-url $RPC_URL $POOL_ADDRESS "claimRewards(uint256)" $TOTAL_REWARD)

  echo "交易已发送: $TX"
  echo "===== 价格预测池奖励已领取 ====="
}

# ==================== 奇偶池相关函数 ====================

# 查询当前奇偶回合状态
check_oddeven_round_status() {
  check_required_vars "oddeven"

  echo "===== 查询当前奇偶回合状态 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $ODDEVEN_POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  echo "当前回合ID: $CURRENT_ROUND"

  # 获取回合状态
  ROUND_INFO=$(cast call $ODDEVEN_POOL_ADDRESS "getRoundInfo(uint256)(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8,uint256,uint8)" $CURRENT_ROUND --rpc-url $RPC_URL)
  ID=$(echo "$ROUND_INFO" | awk 'NR==1 {printf "%.0f", $1}')
  START_TIME=$(echo "$ROUND_INFO" | awk 'NR==2 {printf "%.0f", $1}')
  END_BETTING_TIME=$(echo "$ROUND_INFO" | awk 'NR==3 {printf "%.0f", $1}')
  RESULT_TIME=$(echo "$ROUND_INFO" | awk 'NR==4 {printf "%.0f", $1}')
  SETTLE_TIME=$(echo "$ROUND_INFO" | awk 'NR==5 {printf "%.0f", $1}')
  RESULT_BTC_PRICE=$(echo "$ROUND_INFO" | awk 'NR==6 {printf "%.0f", $1}')
  TOTAL_BET_COUNTS=$(echo "$ROUND_INFO" | awk 'NR==7 {printf "%.0f", $1}')
  WINNER_TOTAL_COUNTS=$(echo "$ROUND_INFO" | awk 'NR==8 {printf "%.0f", $1}')
  STATUS=$(echo "$ROUND_INFO" | awk 'NR==9 {printf "%.0f", $1}')
  ODD_TOTAL_COUNTS=$(echo "$ROUND_INFO" | awk 'NR==10 {printf "%.0f", $1}')
  RESULT=$(echo "$ROUND_INFO" | awk 'NR==11 {printf "%.0f", $1}')

  START_TIME_FORMATTED=$(format_timestamp "$START_TIME")
  END_BETTING_TIME_FORMATTED=$(format_timestamp "$END_BETTING_TIME")
  RESULT_TIME_FORMATTED=$(format_timestamp "$RESULT_TIME")
  SETTLE_TIME_FORMATTED=$(format_timestamp "$SETTLE_TIME")
  echo "回合ID: $ID"
  echo "回合开始时间: $START_TIME ($START_TIME_FORMATTED)"
  echo "投注结束时间: $END_BETTING_TIME ($END_BETTING_TIME_FORMATTED)"
  echo "结果时间: $RESULT_TIME ($RESULT_TIME_FORMATTED)"
  echo "结算时间: $SETTLE_TIME ($SETTLE_TIME_FORMATTED)"
  echo "BTC结果价格: $RESULT_BTC_PRICE"
  echo "总投注数: $TOTAL_BET_COUNTS"
  echo "获胜总数: $WINNER_TOTAL_COUNTS"
  echo "状态: $STATUS (0=BETTING, 1=LOCKED, 2=RESULTED, 3=SETTLED)"
  echo "奇数投注总数: $ODD_TOTAL_COUNTS"
  echo "偶数投注总数: $((TOTAL_BET_COUNTS - ODD_TOTAL_COUNTS))"
  echo "结果: $RESULT (0=偶数, 1=奇数)"

  # 获取当前时间
  CURRENT_TIME=$(date +%s)
  CURRENT_TIME_FORMATTED=$(format_timestamp "$CURRENT_TIME")
  echo "当前时间: $CURRENT_TIME ($CURRENT_TIME_FORMATTED)"

  # 显示阶段信息
  if [ "$CURRENT_TIME" -lt "$END_BETTING_TIME" ]; then
    echo "当前阶段: 投注中 (距离结束还有 $((END_BETTING_TIME - CURRENT_TIME)) 秒)"
  elif [ "$CURRENT_TIME" -lt "$RESULT_TIME" ]; then
    echo "当前阶段: 已锁定 (距离结果时间还有 $((RESULT_TIME - CURRENT_TIME)) 秒)"
  elif [ "$CURRENT_TIME" -lt "$SETTLE_TIME" ]; then
    echo "当前阶段: 已出结果 (距离结算时间还有 $((SETTLE_TIME - CURRENT_TIME)) 秒)"
  else
    echo "当前阶段: 已结算"
  fi

  echo "===== 奇偶回合状态查询完毕 ====="
}

# 查询奇偶池用户状态
check_oddeven_user_status() {
  check_required_vars "oddeven"

  if [ -z "$1" ]; then
    echo "错误: 未提供用户地址"
    echo "用法: $0 oddeven check-user <用户地址>"
    exit 1
  fi

  USER_ADDRESS=$1
  echo "===== 查询用户 $USER_ADDRESS 在奇偶池的状态 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $ODDEVEN_POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  echo "当前回合ID: $CURRENT_ROUND"

  # 获取用户投注信息
  USER_BETS_RAW=$(cast call $ODDEVEN_POOL_ADDRESS "getUserBets(uint256,address)" $CURRENT_ROUND $USER_ADDRESS  --rpc-url $RPC_URL)
  if [ $? -eq 0 ]; then
    echo "查询成功，解析投注数据..."
    parse_oddeven_user_bets "$USER_BETS_RAW"
  else
    echo "查询用户投注信息失败"
  fi

  # 获取用户奖励信息
  USER_REWARDS=$(cast call $ODDEVEN_POOL_ADDRESS "getUserRewards(address)(uint256,uint256,uint256,uint256,uint256)" $USER_ADDRESS --rpc-url $RPC_URL)
  TOTAL_REWARD=$(echo "$USER_REWARDS" | awk 'NR==1 {printf "%.0f", $1}')
  BETTOR_REWARD=$(echo "$USER_REWARDS" | awk 'NR==2 {printf "%.0f", $1}')
  WINNER_REWARD=$(echo "$USER_REWARDS" | awk 'NR==3 {printf "%.0f", $1}')
  REFERRER_REWARD=$(echo "$USER_REWARDS" | awk 'NR==4 {printf "%.0f", $1}')
  REFERRER_BET_REWARD=$(echo "$USER_REWARDS" | awk 'NR==5 {printf "%.0f", $1}')

  echo "总奖励: $TOTAL_REWARD"
  echo "投注者奖励: $BETTOR_REWARD"
  echo "获胜者奖励: $WINNER_REWARD"
  echo "推荐人奖励: $REFERRER_REWARD"
  echo "推荐人投注奖励: $REFERRER_BET_REWARD"

  # 获取用户USDT余额
  if [ ! -z "$USDT_ADDRESS" ]; then
    USER_BALANCE=$(cast call $USDT_ADDRESS "balanceOf(address)(uint256)" $USER_ADDRESS --rpc-url $RPC_URL)
    USER_BALANCE=$(echo "$USER_BALANCE" | awk '{printf "%.0f", $1}')
    USER_BALANCE_READABLE=$((USER_BALANCE / ONE_USDT))
    echo "USDT余额: $USER_BALANCE_READABLE USDT"
    USER_ALLOWANCE=$(cast call $USDT_ADDRESS "allowance(address,address)" $USER_ADDRESS $ODDEVEN_VAULT_ADDRESS --rpc-url $RPC_URL)
    USER_ALLOWANCE=$(echo "$USER_ALLOWANCE" | awk '{printf "%.0f", $1}')
    USER_ALLOWANCE_READABLE=$((USER_ALLOWANCE / ONE_USDT))
    echo "奇偶Vault授权额度: $USER_ALLOWANCE_READABLE USDT"
  fi

  echo "===== 奇偶池用户状态查询完毕 ====="
}

# 奇偶池下注
place_oddeven_bet() {
  check_required_vars "oddeven"

  if [ -z "$1" ] || [ -z "$2" ] || [ -z "$3" ]; then
    echo "错误: 参数不足"
    echo "用法: $0 oddeven place-bet <用户地址> <选择> <数量> [推荐人]"
    echo "选择: 0=偶数, 1=奇数"
    exit 1
  fi

  USER_ADDRESS=$1
  BET_CHOICE=$2
  BET_AMOUNT=$3
  REFERRER=${4:-"0x0000000000000000000000000000000000000000"}

  # 验证选择
  if [ "$BET_CHOICE" != "0" ] && [ "$BET_CHOICE" != "1" ]; then
    echo "错误: 无效的选择，必须是 0(偶数) 或 1(奇数)"
    exit 1
  fi

  USER_PRIVATE_KEY=$(get_user_private_key $USER_ADDRESS)
  if [ -z "$USER_PRIVATE_KEY" ]; then
    echo "错误: 未找到用户 $USER_ADDRESS 的私钥"
    exit 1
  fi

  echo "===== 用户 $USER_ADDRESS 在奇偶池下注 ====="
  if [ "$BET_CHOICE" = "0" ]; then
    echo "投注选择: 偶数"
  else
    echo "投注选择: 奇数"
  fi
  echo "投注数量: $BET_AMOUNT"
  echo "推荐人: $REFERRER"

  echo "🔧 准备用户账户..."
  if ! prepare_user_account $USER_ADDRESS $USER_PRIVATE_KEY $ODDEVEN_VAULT_ADDRESS; then
    echo "❌ 准备用户账户失败"
    exit 1
  fi
  echo "🎲 执行下注..."

  # 构造投注数据
  # placeBets(Bet[],address)
  # Bet 结构: {uint256 betCounts, uint256 betValue}
  DATA=$(cast calldata "placeBets((uint256,uint256)[],address)" "[(${BET_AMOUNT},${BET_CHOICE})]" "${REFERRER}")


  # 发送交易
  TX=$(cast send --private-key $USER_PRIVATE_KEY --rpc-url $RPC_URL $ODDEVEN_POOL_ADDRESS $DATA)

  echo "交易已发送: $TX"
  echo "===== 奇偶池下注完成 ====="
}

# 锁定奇偶回合
lock_oddeven_round() {
  check_required_vars "oddeven"

  if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 未设置 PRIVATE_KEY"
    exit 1
  fi

  echo "===== 锁定当前奇偶回合 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $ODDEVEN_POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  ROUND_INFO=$(cast call $ODDEVEN_POOL_ADDRESS "getRoundInfo(uint256)(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8,uint256,uint8)" $CURRENT_ROUND --rpc-url $RPC_URL)
  END_BETTING_TIME=$(echo "$ROUND_INFO" | awk 'NR==3 {printf "%.0f", $1}')
  STATUS=$(echo "$ROUND_INFO" | awk 'NR==9 {printf "%.0f", $1}')

  # 检查回合状态
  if [ "$STATUS" != "0" ]; then
    echo "错误: 当前回合状态不是投注中 (状态: $STATUS)"
    exit 1
  fi

  # 检查是否已到锁定时间
  CURRENT_TIME=$(date +%s)
  if [ "$CURRENT_TIME" -lt "$END_BETTING_TIME" ]; then
    echo "警告: 当前时间 $CURRENT_TIME 还未到投注结束时间 $END_BETTING_TIME"
    echo "是否继续? (y/n)"
    read CONFIRM
    if [ "$CONFIRM" != "y" ]; then
      echo "操作已取消"
      exit 0
    fi
  fi

  # 发送锁定交易
  TX=$(cast send --private-key $PRIVATE_KEY --rpc-url $RPC_URL $ODDEVEN_POOL_ADDRESS "lockRound()")

  echo "交易已发送: $TX"
  echo "===== 奇偶回合已锁定 ====="
}

# 提交奇偶回合结果
submit_oddeven_result() {
  check_required_vars "oddeven"

  if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 未设置 PRIVATE_KEY"
    exit 1
  fi

  if [ -z "$1" ]; then
    echo "错误: 未提供结果价格"
    echo "用法: $0 oddeven submit-result <价格>"
    exit 1
  fi

  RESULT_PRICE=$1
  echo "===== 提交奇偶回合结果 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $ODDEVEN_POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  ROUND_INFO=$(cast call $ODDEVEN_POOL_ADDRESS "getRoundInfo(uint256)(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint8,uint256,uint8)" $CURRENT_ROUND --rpc-url $RPC_URL)
  RESULT_TIME=$(echo "$ROUND_INFO" | awk 'NR==4 {printf "%.0f", $1}')
  STATUS=$(echo "$ROUND_INFO" | awk 'NR==9 {printf "%.0f", $1}')

  # 检查回合状态
  if [ "$STATUS" != "1" ]; then
    echo "错误: 当前回合状态不是已锁定 (状态: $STATUS)"
    exit 1
  fi

  # 检查是否已到结果时间
  CURRENT_TIME=$(date +%s)
  if [ "$CURRENT_TIME" -lt "$RESULT_TIME" ]; then
    echo "警告: 当前时间 $CURRENT_TIME 还未到结果时间 $RESULT_TIME"
    echo "是否继续? (y/n)"
    read CONFIRM
    if [ "$CONFIRM" != "y" ]; then
      echo "操作已取消"
      exit 0
    fi
  fi

  # 设置预言机价格（如果有预言机）
  if [ ! -z "$BTC_PRICE_FEED_ADDRESS" ]; then
    echo "设置预言机价格: ${RESULT_PRICE}000000"
    cast send --private-key $PRIVATE_KEY --rpc-url $RPC_URL $BTC_PRICE_FEED_ADDRESS "setAnswer(int256)" "${RESULT_PRICE}000000"
  fi

  # 提交结果
  TX=$(cast send --private-key $PRIVATE_KEY --rpc-url $RPC_URL $ODDEVEN_POOL_ADDRESS "submitRoundResult(uint256,uint256)" $CURRENT_ROUND $RESULT_PRICE)

  echo "交易已发送: $TX"
  echo "===== 奇偶回合结果已提交 ====="
}

# 领取奇偶池奖励
claim_oddeven_reward() {
  check_required_vars "oddeven"

  if [ -z "$1" ]; then
    echo "错误: 未提供用户地址"
    echo "用法: $0 oddeven claim-reward <用户地址>"
    exit 1
  fi

  USER_ADDRESS=$1
  USER_PRIVATE_KEY=$(get_user_private_key $USER_ADDRESS)
  if [ -z "$USER_PRIVATE_KEY" ]; then
    echo "错误: 未找到用户 $USER_ADDRESS 的私钥"
    exit 1
  fi

  echo "===== 用户 $USER_ADDRESS 领取奇偶池奖励 ====="

  # 获取用户奖励信息
  USER_REWARDS=$(cast call $ODDEVEN_POOL_ADDRESS "getUserRewards(address)(uint256,uint256,uint256,uint256,uint256)" $USER_ADDRESS --rpc-url $RPC_URL)
  TOTAL_REWARD=$(echo "$USER_REWARDS" | awk 'NR==1 {printf "%.0f", $1}')

  if [ "$TOTAL_REWARD" = "0" ]; then
    echo "用户没有可领取的奖励"
    exit 0
  fi

  echo "可领取奖励: $TOTAL_REWARD"

  # 发送领取交易
  TX=$(cast send --private-key $USER_PRIVATE_KEY --rpc-url $RPC_URL $ODDEVEN_POOL_ADDRESS "claimRewards(uint256)" $TOTAL_REWARD)

  echo "交易已发送: $TX"
  echo "===== 奇偶池奖励已领取 ====="
}

# ==================== 通用函数 ====================

prepare_all_users() {
  echo "===== 为所有用户准备账户 ====="
  local USERS=(
    "$USER1_ADDRESS:$USER1_PRIVATE_KEY"
    "$USER2_ADDRESS:$USER2_PRIVATE_KEY"
    "$USER3_ADDRESS:$USER3_PRIVATE_KEY"
    "$REFERRER_ADDRESS:$REFERRER_PRIVATE_KEY"
  )

  # 为价格预测池准备用户
  if [ ! -z "$PREDICTION_VAULT_ADDRESS" ]; then
    echo ""
    echo "🔧 为价格预测池准备用户账户..."
    for USER_INFO in "${USERS[@]}"; do
      IFS=':' read -r USER_ADDR USER_KEY <<< "$USER_INFO"
      echo ""
      echo "🔧 准备用户: $USER_ADDR (价格预测池)"
      if ! prepare_user_account "$USER_ADDR" "$USER_KEY" "$PREDICTION_VAULT_ADDRESS"; then
        echo "❌ 为价格预测池准备用户 $USER_ADDR 失败"
        return 1
      fi
    done
  fi

  # 为奇偶池准备用户
  if [ ! -z "$ODDEVEN_VAULT_ADDRESS" ]; then
    echo ""
    echo "🔧 为奇偶池准备用户账户..."
    for USER_INFO in "${USERS[@]}"; do
      IFS=':' read -r USER_ADDR USER_KEY <<< "$USER_INFO"
      echo ""
      echo "🔧 准备用户: $USER_ADDR (奇偶池)"
      if ! prepare_user_account "$USER_ADDR" "$USER_KEY" "$ODDEVEN_VAULT_ADDRESS"; then
        echo "❌ 为奇偶池准备用户 $USER_ADDR 失败"
        return 1
      fi
    done
  fi

  echo ""
  echo "✅ 所有用户账户准备完成"
  echo "===== 用户准备完毕 ====="
}

# 执行完整价格预测回合流程
run_price_full_round() {
  check_required_vars "price"

  if [ -z "$PRIVATE_KEY" ] || [ -z "$USER1_PRIVATE_KEY" ] || [ -z "$USER2_PRIVATE_KEY" ] || [ -z "$USER3_PRIVATE_KEY" ]; then
    echo "错误: 未设置必要的私钥"
    exit 1
  fi

  echo "===== 执行比特币价格预测池完整回合流程 ====="

  # 0. 准备所有用户账户
  echo "0. 准备所有用户账户..."
  prepare_all_users

  # 1. 用户1下注
  echo "1. 用户1下注..."
  place_price_bet $USER1_ADDRESS 8797656 1 $REFERRER_ADDRESS

  # 2. 用户2下注
  echo "2. 用户2下注..."
  place_price_bet $USER2_ADDRESS 8800000 1 "0x0000000000000000000000000000000000000000"

  # 3. 用户3下注
  echo "3. 用户3下注..."
  place_price_bet $USER3_ADDRESS 8797656 1 "0x0000000000000000000000000000000000000000"

  # 4. 查询当前回合状态
  check_price_round_status

  # 5. 锁定回合
  echo "4. 锁定当前回合..."
  lock_price_round

  # 6. 提交结果
  echo "5. 提交回合结果..."
  submit_price_result 8797656000000

  # 7. 查询用户状态
  echo "6. 查询用户状态..."
  check_price_user_status $USER1_ADDRESS
  check_price_user_status $USER2_ADDRESS
  check_price_user_status $USER3_ADDRESS
  check_price_user_status $REFERRER_ADDRESS

  # 8. 领取奖励
  echo "7. 领取用户奖励..."
  claim_price_reward $USER1_ADDRESS
  claim_price_reward $USER3_ADDRESS
  claim_price_reward $REFERRER_ADDRESS

  # 9. 再次查询用户状态
  echo "8. 查询领取后的用户状态..."
  check_price_user_status $USER1_ADDRESS
  check_price_user_status $USER3_ADDRESS
  check_price_user_status $REFERRER_ADDRESS

  echo "===== 价格预测池完整回合流程执行完毕 ====="
}

# 执行完整奇偶回合流程
run_oddeven_full_round() {
  check_required_vars "oddeven"

  if [ -z "$PRIVATE_KEY" ] || [ -z "$USER1_PRIVATE_KEY" ] || [ -z "$USER2_PRIVATE_KEY" ] || [ -z "$USER3_PRIVATE_KEY" ]; then
    echo "错误: 未设置必要的私钥"
    exit 1
  fi

  echo "===== 执行奇偶池完整回合流程 ====="

  # 0. 准备所有用户账户
  echo "0. 准备所有用户账户..."
  prepare_all_users

  # 1. 用户1下注奇数
  echo "1. 用户1下注奇数..."
  place_oddeven_bet $USER1_ADDRESS 1 $((100 * ONE_USDT)) $REFERRER_ADDRESS

  # 2. 用户2下注偶数
  echo "2. 用户2下注偶数..."
  place_oddeven_bet $USER2_ADDRESS 0 $((150 * ONE_USDT)) "0x0000000000000000000000000000000000000000"

  # 3. 用户3下注奇数
  echo "3. 用户3下注奇数..."
  place_oddeven_bet $USER3_ADDRESS 1 $((200 * ONE_USDT)) "0x0000000000000000000000000000000000000000"

  # 4. 查询当前回合状态
  check_oddeven_round_status

  # 5. 锁定回合
  echo "4. 锁定当前回合..."
  lock_oddeven_round

  # 6. 提交结果 (奇数价格)
  echo "5. 提交回合结果..."
  submit_oddeven_result 8797657  # 奇数价格，奇数方获胜

  # 7. 查询用户状态
  echo "6. 查询用户状态..."
  check_oddeven_user_status $USER1_ADDRESS
  check_oddeven_user_status $USER2_ADDRESS
  check_oddeven_user_status $USER3_ADDRESS
  check_oddeven_user_status $REFERRER_ADDRESS

  # 8. 领取奖励
  echo "7. 领取用户奖励..."
  claim_oddeven_reward $USER1_ADDRESS
  claim_oddeven_reward $USER3_ADDRESS
  claim_oddeven_reward $REFERRER_ADDRESS

  # 9. 再次查询用户状态
  echo "8. 查询领取后的用户状态..."
  check_oddeven_user_status $USER1_ADDRESS
  check_oddeven_user_status $USER3_ADDRESS
  check_oddeven_user_status $REFERRER_ADDRESS

  echo "===== 奇偶池完整回合流程执行完毕 ====="
}

# 执行Foundry脚本
run_forge_script() {
  if [ -z "$1" ]; then
    echo "错误: 未提供脚本路径"
    exit 1
  fi

  SCRIPT_PATH=$1
  FUNCTION_SIG=${2:-""}

  echo "===== 执行Foundry脚本 ====="
  echo "脚本路径: $SCRIPT_PATH"

  # 构造命令
  CMD="forge script $SCRIPT_PATH"

  # 添加函数签名
  if [ ! -z "$FUNCTION_SIG" ]; then
    CMD="$CMD --sig \"$FUNCTION_SIG\""
  fi

  # 添加RPC URL
  if [ ! -z "$RPC_URL" ]; then
    CMD="$CMD --rpc-url $RPC_URL"
  fi

  # 添加私钥
  if [ ! -z "$PRIVATE_KEY" ]; then
    CMD="$CMD --private-key $PRIVATE_KEY"
  fi

  # 添加广播标志
  CMD="$CMD --broadcast --slow"

  # 执行命令
  echo "执行命令: $CMD"
  eval $CMD

  echo "===== Foundry脚本执行完毕 ====="
}

# 主函数
main() {
  # 解析命令行参数
  POOL_TYPE=""
  COMMAND=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h|--help)
        show_help
        exit 0
        ;;
      price)
        POOL_TYPE="price"
        shift
        case "$1" in
          run-round)
            COMMAND="price-run-round"
            shift
            ;;
          start-round)
            COMMAND="price-start-round"
            shift
            ;;
          check-user)
            COMMAND="price-check-user"
            shift
            USER_ADDRESS="$1"
            shift
            ;;
          place-bet)
            COMMAND="price-place-bet"
            shift
            USER_ADDRESS="$1"
            BET_VALUE="$2"
            BET_COUNT="$3"
            REFERRER="${4:-0x0000000000000000000000000000000000000000}"
            shift 3
            if [ ! -z "$1" ]; then shift; fi
            ;;
          lock-round)
            COMMAND="price-lock-round"
            shift
            ;;
          submit-result)
            COMMAND="price-submit-result"
            shift
            RESULT_PRICE="$1"
            shift
            ;;
          claim-reward)
            COMMAND="price-claim-reward"
            shift
            USER_ADDRESS="$1"
            shift
            ;;
          check-round)
            COMMAND="price-check-round"
            shift
            ;;
          *)
            echo "未知价格预测池命令: $1"
            show_help
            exit 1
            ;;
        esac
        ;;
      oddeven)
        POOL_TYPE="oddeven"
        shift
        case "$1" in
          run-round)
            COMMAND="oddeven-run-round"
            shift
            ;;
          start-round)
            COMMAND="oddeven-start-round"
            shift
            ;;
          check-user)
            COMMAND="oddeven-check-user"
            shift
            USER_ADDRESS="$1"
            shift
            ;;
          place-bet)
            COMMAND="oddeven-place-bet"
            shift
            USER_ADDRESS="$1"
            BET_CHOICE="$2"
            BET_AMOUNT="$3"
            REFERRER="${4:-0x0000000000000000000000000000000000000000}"
            shift 3
            if [ ! -z "$1" ]; then shift; fi
            ;;
          lock-round)
            COMMAND="oddeven-lock-round"
            shift
            ;;
          submit-result)
            COMMAND="oddeven-submit-result"
            shift
            RESULT_PRICE="$1"
            shift
            ;;
          claim-reward)
            COMMAND="oddeven-claim-reward"
            shift
            USER_ADDRESS="$1"
            shift
            ;;
          check-round)
            COMMAND="oddeven-check-round"
            shift
            ;;
          *)
            echo "未知奇偶池命令: $1"
            show_help
            exit 1
            ;;
        esac
        ;;
      prepare-users)
        COMMAND="prepare-users"
        shift
        ;;
      mint-usdt)
        COMMAND="mint-usdt"
        shift
        USER_ADDRESS="$1"
        shift
        ;;
      forge-script)
        COMMAND="forge-script"
        shift
        SCRIPT_PATH="$1"
        FUNCTION_SIG="$2"
        shift
        if [ ! -z "$1" ]; then shift; fi
        ;;
      *)
        echo "未知选项: $1"
        show_help
        exit 1
        ;;
    esac
  done

  # 如果没有提供命令，显示帮助
  if [ -z "$COMMAND" ]; then
    show_help
    exit 1
  fi

  # 加载合约地址
  load_contract_addresses

  # 加载私钥
  load_private_keys

  # 执行命令
  case "$COMMAND" in
    # 价格预测池命令
    "price-run-round")
      run_price_full_round
      ;;
    "price-start-round")
      start_new_price_round
      ;;
    "price-check-user")
      check_price_user_status "$USER_ADDRESS"
      ;;
    "price-place-bet")
      place_price_bet "$USER_ADDRESS" "$BET_VALUE" "$BET_COUNT" "$REFERRER"
      ;;
    "price-lock-round")
      lock_price_round
      ;;
    "price-submit-result")
      submit_price_result "$RESULT_PRICE"
      ;;
    "price-claim-reward")
      claim_price_reward "$USER_ADDRESS"
      ;;
    "price-check-round")
      check_price_round_status
      ;;
    # 奇偶池命令
    "oddeven-run-round")
      run_oddeven_full_round
      ;;
    "oddeven-start-round")
      start_new_oddeven_round
      ;;
    "oddeven-check-user")
      check_oddeven_user_status "$USER_ADDRESS"
      ;;
    "oddeven-place-bet")
      place_oddeven_bet "$USER_ADDRESS" "$BET_CHOICE" "$BET_AMOUNT" "$REFERRER"
      ;;
    "oddeven-lock-round")
      lock_oddeven_round
      ;;
    "oddeven-submit-result")
      submit_oddeven_result "$RESULT_PRICE"
      ;;
    "oddeven-claim-reward")
      claim_oddeven_reward "$USER_ADDRESS"
      ;;
    "oddeven-check-round")
      check_oddeven_round_status
      ;;
    # 通用命令
    "prepare-users")
      prepare_all_users
      ;;
    "mint-usdt")
      if [ -z "$USER_ADDRESS" ]; then
        echo "错误: 未提供用户地址"
        echo "用法: $0 mint-usdt <用户地址>"
        exit 1
      fi
      mint_usdt_to_user "$USER_ADDRESS"
      ;;
    "forge-script")
      run_forge_script "$SCRIPT_PATH" "$FUNCTION_SIG"
      ;;
    *)
      echo "未知命令: $COMMAND"
      show_help
      exit 1
      ;;
  esac
}

# 执行主函数
main "$@"
