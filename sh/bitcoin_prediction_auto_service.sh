#!/bin/bash

# 比特币预测池自动化服务 - 极简版本
set -e

BITCOIN_POOL_SCRIPT="./sh/bitcoin_prediction_pool.sh"
MONITOR_INTERVAL=${MONITOR_INTERVAL:-120}  # 监控间隔（秒）

# 日志函数
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"
}

# 获取比特币价格
get_bitcoin_price() {
    # 使用CoinGecko API获取价格
    local price=$(curl -s "https://api.coingecko.com/api/v3/simple/price?ids=bitcoin&vs_currencies=usd" | \
                  grep -o '"usd":[0-9.]*' | cut -d: -f2)

    if [ -n "$price" ] && [ "$price" != "0" ]; then
        # 转换为整数
        printf "%.0f" "$price"
        return 0
    fi

    # 备用API - Coinbase
    price=$(curl -s "https://api.coinbase.com/v2/exchange-rates?currency=BTC" | \
            grep -o '"USD":"[0-9.]*"' | cut -d'"' -f4)

    if [ -n "$price" ] && [ "$price" != "0" ]; then
        printf "%.0f" "$price"
        return 0
    fi

    return 1
}

# 解析回合状态信息
parse_round_info() {
    local output="$1"
    local current_time=$(echo "$output" | grep "当前时间:" | grep -o "[0-9]\+" | head -1)
    local bet_end_time=$(echo "$output" | grep "投注结束时间:" | grep -o "[0-9]\+" | head -1)
    local result_time=$(echo "$output" | grep "结果时间:" | grep -o "[0-9]\+" | head -1)
    local settle_time=$(echo "$output" | grep "结算时间:" | grep -o "[0-9]\+" | head -1)
    local status=$(echo "$output" | grep "状态:" | grep -o "[0-9]\+" | head -1)
    local phase=$(echo "$output" | grep "当前阶段:" | cut -d: -f2 | xargs)
    echo "CURRENT_TIME:$current_time"
    echo "BET_END_TIME:$bet_end_time"
    echo "RESULT_TIME:$result_time"
    echo "SETTLE_TIME:$settle_time"
    echo "STATUS:$status"
    echo "PHASE:$phase"
}
# 检查池状态并执行操作
process_pool_with_time() {
    local pool_type=$1
    local pool_name=$2

    log "检查 $pool_name"

    # 查询状态
    local status_output=$($BITCOIN_POOL_SCRIPT $pool_type check-round 2>/dev/null || echo "ERROR")

    if [ "$status_output" = "ERROR" ]; then
        log "查询 $pool_name 状态失败"
        return 1
    fi

    local parsed_info=$(parse_round_info "$status_output")
    local current_time=$(echo "$parsed_info" | grep "CURRENT_TIME:" | cut -d: -f2)
    local bet_end_time=$(echo "$parsed_info" | grep "BET_END_TIME:" | cut -d: -f2)
    local result_time=$(echo "$parsed_info" | grep "RESULT_TIME:" | cut -d: -f2)
    local settle_time=$(echo "$parsed_info" | grep "SETTLE_TIME:" | cut -d: -f2)
    local status=$(echo "$parsed_info" | grep "STATUS:" | cut -d: -f2)
    local phase=$(echo "$parsed_info" | grep "PHASE:" | cut -d: -f2)
    log "$pool_name 状态: $phase (状态码: $status)"
    # 根据状态执行操作
    case "$status" in
        "0") # BETTING
            if [ "$current_time" -ge "$bet_end_time" ]; then
                log "🔒 时间已到，锁定回合: $pool_name"
                if $BITCOIN_POOL_SCRIPT $pool_type lock-round >/dev/null 2>&1; then
                    log "✅ 回合锁定成功: $pool_name"
                else
                    log "❌ 回合锁定失败: $pool_name"
                fi
            else
                local remaining=$((bet_end_time - current_time))
                log "⏰ $pool_name 投注中，距离锁定还有 ${remaining}秒"
            fi
            ;;
        "1") # LOCKED
            if [ "$current_time" -ge "$result_time" ]; then
        local btc_price="$(get_bitcoin_price)00000000"
        if [ -n "$btc_price" ]; then
                    log "📈 时间已到，提交结果: $pool_name, 价格: $btc_price"
                    if $BITCOIN_POOL_SCRIPT $pool_type submit-result $btc_price >/dev/null 2>&1; then
                        log "✅ 结果提交成功: $pool_name"
        else
                        log "❌ 结果提交失败: $pool_name"
                    fi
                else
                    log "❌ 获取比特币价格失败: $pool_name"
        fi
            else
                local remaining=$((result_time - current_time))
                log "🔐 $pool_name 已锁定，距离出结果还有 ${remaining}秒"
    fi
            ;;
        "2") # RESULTED
            log "📊 $pool_name 已出结果，等待结算时间"
            ;;
        "3") # SETTLED
            if [ "$current_time" -ge "$settle_time" ]; then
                log "🚀 时间已到，开始新回合: $pool_name"
                if $BITCOIN_POOL_SCRIPT $pool_type start-round >/dev/null 2>&1; then
                    log "✅ 新回合开始成功: $pool_name"
                else
                    log "❌ 新回合开始失败: $pool_name"
                fi
            else
                local remaining=$((settle_time - current_time))
                log "⏳ $pool_name 已结算，距离开始新回合还有 ${remaining}秒"
            fi
            ;;
        *)
            log "❓ $pool_name 状态未知: $status"
            ;;
    esac
}

# 主监控循环
main_loop() {
    log "🚀 启动时间感知自动化监控，间隔: ${MONITOR_INTERVAL}秒"

    while true; do
        log "=== 监控周期开始 ==="
        # 处理价格预测池
        process_pool_with_time "price" "价格预测池"
        sleep 3

        # 处理奇偶池
        process_pool_with_time "oddeven" "奇偶池"

        log "=== 监控周期结束，等待 ${MONITOR_INTERVAL}秒 ==="
        sleep $MONITOR_INTERVAL
    done
}

# 服务控制
case "${1:-start}" in
    start)
        echo $$ > /tmp/bitcoin_prediction_service.pid
        main_loop
        ;;
    stop)
        if [ -f ./log/bitcoin_prediction_service.pid ]; then
            kill $(cat ./log/bitcoin_prediction_service.pid) 2>/dev/null || true
            rm -f ./log/bitcoin_prediction_service.pid
            log "服务已停止"
        fi
        ;;
    status)
        process_pool_with_time "price" "价格预测池"
        echo ""
        process_pool_with_time "oddeven" "奇偶池"
        ;;
    *)
        echo "用法: $0 {start|stop|status}"
        exit 1
        ;;
esac
