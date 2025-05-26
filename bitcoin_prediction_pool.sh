#!/bin/bash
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

# 加载环境变量
if [ -f .env ]; then
  source .env
fi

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

# 显示帮助信息
show_help() {
  echo "比特币价格预测池操作脚本"
  echo ""
  echo "用法: $0 [选项] [命令]"
  echo ""
  echo "命令:"
  echo "  run-round             执行完整回合流程"
  echo "  check-user <地址>     查询用户状态"
  echo "  place-bet <地址> <价格> <数量> [推荐人]  下注"
  echo "  lock-round            锁定当前回合"
  echo "  submit-result <价格>  提交回合结果"
  echo "  claim-reward <地址>   领取用户奖励"
  echo "  check-round           查询当前回合状态"
  echo ""
  echo "选项:"
  echo "  -h, --help            显示帮助信息"
  echo ""
  echo "配置:"
  echo "  1. JSON文件: $DEPLOYMENT_JSON"
  echo "  2. 环境变量 (.env):"
  echo "     RPC_URL               RPC 节点 URL"
  echo "     POOL_ADDRESS          预测池合约地址"
  echo "     PREDICTION_VAULT_ADDRESS 预测金库地址"
  echo "     USDT_ADDRESS          USDT 合约地址"
  echo "     BTC_PRICE_FEED_ADDRESS 比特币价格预言机地址"
  echo "     PRIVATE_KEY           操作者私钥"
  echo "     USER1_PRIVATE_KEY     用户1私钥"
  echo "     USER2_PRIVATE_KEY     用户2私钥"
  echo "     USER3_PRIVATE_KEY     用户3私钥"
  echo "     REFERRER_PRIVATE_KEY  推荐人私钥"
}

# 检查必要的环境变量
check_required_vars() {
  if [ -z "$RPC_URL" ]; then
    echo "错误: 未设置 RPC_URL"
    exit 1
  fi

  if [ -z "$POOL_ADDRESS" ]; then
    echo "错误: 未设置 POOL_ADDRESS"
    exit 1
  fi
}

# 查询当前回合状态
check_round_status() {
  check_required_vars

  echo "===== 查询当前回合状态 ====="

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
  echo "是否最后回合: $IS_LAST_ROUND"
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

  echo "===== 回合状态查询完毕 ====="
}

# 查询用户状态
check_user_status() {
  check_required_vars

  if [ -z "$1" ]; then
    echo "错误: 未提供用户地址"
    echo "用法: $0 check-user <用户地址>"
    exit 1
  fi

  USER_ADDRESS=$1
  echo "===== 查询用户 $USER_ADDRESS 状态 ====="

  # 获取当前回合信息
  CURRENT_ROUND=$(cast call $POOL_ADDRESS "currentRoundId()" --rpc-url $RPC_URL)
  echo "当前回合ID: $CURRENT_ROUND"

  # 获取用户投注信息
  USER_BETS=$(cast call $POOL_ADDRESS "getUserBets(address,uint256)(uint256[])" $USER_ADDRESS $CURRENT_ROUND --rpc-url $RPC_URL)
  echo "用户投注值: $USER_BETS"

  # 获取用户奖励信息
  USER_REWARDS=$(cast call $POOL_ADDRESS "getUserRewards(address)(uint256,uint256,uint256,uint256,uint256)" $USER_ADDRESS --rpc-url $RPC_URL)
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
    echo "USDT余额: $USER_BALANCE"
  fi

  echo "===== 用户状态查询完毕 ====="
}

# 下注
place_bet() {
  check_required_vars

  if [ -z "$1" ] || [ -z "$2" ] || [ -z "$3" ]; then
    echo "错误: 参数不足"
    echo "用法: $0 place-bet <用户地址> <价格> <数量> [推荐人]"
    exit 1
  fi

  USER_ADDRESS=$1
  BET_VALUE=$2
  BET_COUNT=$3
  REFERRER=${4:-"0x0000000000000000000000000000000000000000"}

  # 获取用户私钥
  USER_PRIVATE_KEY=""
  if [ "$USER_ADDRESS" = "$USER1_ADDRESS" ]; then
    USER_PRIVATE_KEY=$USER1_PRIVATE_KEY
  elif [ "$USER_ADDRESS" = "$USER2_ADDRESS" ]; then
    USER_PRIVATE_KEY=$USER2_PRIVATE_KEY
  elif [ "$USER_ADDRESS" = "$USER3_ADDRESS" ]; then
    USER_PRIVATE_KEY=$USER3_PRIVATE_KEY
  elif [ "$USER_ADDRESS" = "$REFERRER_ADDRESS" ]; then
    USER_PRIVATE_KEY=$REFERRER_PRIVATE_KEY
  fi

  if [ -z "$USER_PRIVATE_KEY" ]; then
    echo "错误: 未找到用户 $USER_ADDRESS 的私钥"
    exit 1
  fi

  echo "===== 用户 $USER_ADDRESS 下注 ====="
  echo "投注价格: $BET_VALUE"
  echo "投注数量: $BET_COUNT"
  echo "推荐人: $REFERRER"

  # 构造投注数据
  # placeBets(Bet[],address)
  # Bet 结构: {uint256 betCounts, uint256 betValue}
  DATA=$(cast calldata "placeBets((uint256,uint256)[],address)" "[(${BET_COUNT},${BET_VALUE})]" "${REFERRER}")

  # 发送交易
  TX=$(cast send --private-key $USER_PRIVATE_KEY --rpc-url $RPC_URL $POOL_ADDRESS $DATA)

  echo "交易已发送: $TX"
  echo "===== 下注完成 ====="
}

# 锁定回合
lock_round() {
  check_required_vars

  if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 未设置 PRIVATE_KEY"
    exit 1
  fi

  echo "===== 锁定当前回合 ====="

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
  echo "===== 回合已锁定 ====="
}

# 提交回合结果
submit_result() {
  check_required_vars

  if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 未设置 PRIVATE_KEY"
    exit 1
  fi

  if [ -z "$1" ]; then
    echo "错误: 未提供结果价格"
    echo "用法: $0 submit-result <价格>"
    exit 1
  fi

  RESULT_PRICE=$1
  echo "===== 提交回合结果 ====="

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
  echo "===== 回合结果已提交 ====="
}

# 领取奖励
claim_reward() {
  check_required_vars

  if [ -z "$1" ]; then
    echo "错误: 未提供用户地址"
    echo "用法: $0 claim-reward <用户地址>"
    exit 1
  fi

  USER_ADDRESS=$1

  # 获取用户私钥
  USER_PRIVATE_KEY=""
  if [ "$USER_ADDRESS" = "$USER1_ADDRESS" ]; then
    USER_PRIVATE_KEY=$USER1_PRIVATE_KEY
  elif [ "$USER_ADDRESS" = "$USER2_ADDRESS" ]; then
    USER_PRIVATE_KEY=$USER2_PRIVATE_KEY
  elif [ "$USER_ADDRESS" = "$USER3_ADDRESS" ]; then
    USER_PRIVATE_KEY=$USER3_PRIVATE_KEY
  elif [ "$USER_ADDRESS" = "$REFERRER_ADDRESS" ]; then
    USER_PRIVATE_KEY=$REFERRER_PRIVATE_KEY
  fi

  if [ -z "$USER_PRIVATE_KEY" ]; then
    echo "错误: 未找到用户 $USER_ADDRESS 的私钥"
    exit 1
  fi

  echo "===== 用户 $USER_ADDRESS 领取奖励 ====="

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
  echo "===== 奖励已领取 ====="
}

# 执行完整回合流程
run_full_round() {
  check_required_vars

  if [ -z "$PRIVATE_KEY" ] || [ -z "$USER1_PRIVATE_KEY" ] || [ -z "$USER2_PRIVATE_KEY" ] || [ -z "$USER3_PRIVATE_KEY" ]; then
    echo "错误: 未设置必要的私钥"
    exit 1
  fi

  echo "===== 执行比特币价格预测池完整回合流程 ====="

  # 1. 用户1下注
  echo "1. 用户1下注..."
  place_bet $USER1_ADDRESS 8797656 1 $REFERRER_ADDRESS

  # 2. 用户2下注
  echo "2. 用户2下注..."
  place_bet $USER2_ADDRESS 8800000 1 "0x0000000000000000000000000000000000000000"

  # 3. 用户3下注
  echo "3. 用户3下注..."
  place_bet $USER3_ADDRESS 8797656 1 "0x0000000000000000000000000000000000000000"

  # 4. 查询当前回合状态
  check_round_status

  # 5. 锁定回合
  echo "4. 锁定当前回合..."
  lock_round

  # 6. 提交结果
  echo "5. 提交回合结果..."
  submit_result 8797656

  # 7. 查询用户状态
  echo "6. 查询用户状态..."
  check_user_status $USER1_ADDRESS
  check_user_status $USER2_ADDRESS
  check_user_status $USER3_ADDRESS
  check_user_status $REFERRER_ADDRESS

  # 8. 领取奖励
  echo "7. 领取用户奖励..."
  claim_reward $USER1_ADDRESS
  claim_reward $USER3_ADDRESS
  claim_reward $REFERRER_ADDRESS

  # 9. 再次查询用户状态
  echo "8. 查询领取后的用户状态..."
  check_user_status $USER1_ADDRESS
  check_user_status $USER3_ADDRESS
  check_user_status $REFERRER_ADDRESS

  echo "===== 完整回合流程执行完毕 ====="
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
  COMMAND=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h|--help)
        show_help
        exit 0
        ;;
      run-round)
        COMMAND="run-round"
        shift
        ;;
      check-user)
        COMMAND="check-user"
        shift
        USER_ADDRESS="$1"
        shift
        ;;
      place-bet)
        COMMAND="place-bet"
        shift
        USER_ADDRESS="$1"
        BET_VALUE="$2"
        BET_COUNT="$3"
        REFERRER="${4:-0x0000000000000000000000000000000000000000}"
        shift 3
        if [ ! -z "$1" ]; then shift; fi
        ;;
      lock-round)
        COMMAND="lock-round"
        shift
        ;;
      submit-result)
        COMMAND="submit-result"
        shift
        RESULT_PRICE="$1"
        shift
        ;;
      claim-reward)
        COMMAND="claim-reward"
        shift
        USER_ADDRESS="$1"
        shift
        ;;
      check-round)
        COMMAND="check-round"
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

  # 加载合约地址
  load_contract_addresses

  # 加载私钥
  load_private_keys

  # 执行命令
  case "$COMMAND" in
    "run-round")
      run_full_round
      ;;
    "check-user")
      check_user_status "$USER_ADDRESS"
      ;;
    "place-bet")
      place_bet "$USER_ADDRESS" "$BET_VALUE" "$BET_COUNT" "$REFERRER"
      ;;
    "lock-round")
      lock_round
      ;;
    "submit-result")
      submit_result "$RESULT_PRICE"
      ;;
    "claim-reward")
      claim_reward "$USER_ADDRESS"
      ;;
    "check-round")
      check_round_status
      ;;
    "forge-script")
      run_forge_script "$SCRIPT_PATH" "$FUNCTION_SIG"
      ;;
    *)
      show_help
      exit 1
      ;;
  esac
}

# 执行主函数
main "$@"
