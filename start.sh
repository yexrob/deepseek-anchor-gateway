#!/usr/bin/env bash
#
# deepseek-anchor-gateway 启动脚本
#
# 用法:
#   ./start.sh [start|stop|restart|status]
#
# 行为:
#   - 配置从项目根目录 .env 读取（参考 .env.example）：
#       ANCHOR_UPSTREAM_KEY  上游 API key（必填）
#       ANCHOR_UPSTREAM_URL  上游端点根，缺省用 server.mjs 内置默认
#       ANCHOR_PORT / ANCHOR_DEBUG 等其余变量也可放进 .env
#   - 已存在的环境变量优先于 .env
#   - 默认开启 ANCHOR_PROMOTE_AFTER_FIRST=1（首轮锚定后提升全量工具）
#   - 用 pidfile 管理单实例（默认 ~/.local/run/deepseek-anchor-gateway.pid）
#   - 日志追加到项目目录 gateway.log

set -euo pipefail

# ── 路径 ────────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER="${SCRIPT_DIR}/server.mjs"
ENVFILE="${SCRIPT_DIR}/.env"
LOGFILE="${SCRIPT_DIR}/gateway.log"
RUNDIR="${XDG_RUNTIME_DIR:-${HOME}/.local/run}"
PIDFILE="${RUNDIR}/deepseek-anchor-gateway.pid"

DEFAULT_PORT=8787

# ── 加载 .env（已存在的环境变量优先，不覆盖）───────────────────────────────
load_env() {
  [ -f "$ENVFILE" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line#"${line%%[![:space:]]*}"}"      # 去行首空白
    case "$line" in
      '' | '#'*) continue ;;
      export\ *) line="${line#export }" ;;
    esac
    key="${line%%=*}"
    value="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"         # 去 key 尾部空白
    value="${value%$'\r'}"                       # 去 CRLF 行尾
    case "$value" in
      \"*\") value="${value#\"}"; value="${value%\"}" ;;
      \'*\') value="${value#\'}"; value="${value%\'}" ;;
    esac
    case "$key" in
      '' | *[!A-Za-z0-9_]*) continue ;;          # 跳过空/非法变量名
    esac
    [ -n "${!key+x}" ] && continue               # 环境变量优先
    export "$key=$value"
  done <"$ENVFILE"
}
load_env

# ── 子命令 ──────────────────────────────────────────────────────────────────
is_running() {
  [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null
}

cmd_start() {
  if is_running; then
    echo "already running (pid $(cat "$PIDFILE"))"
    return 0
  fi

  local key="${ANCHOR_UPSTREAM_KEY:-}"
  if [ -z "$key" ]; then
    echo "✗ 未设置 ANCHOR_UPSTREAM_KEY：请在 ${ENVFILE} 中配置（参考 .env.example）"
    echo "  或先用环境变量 ANCHOR_UPSTREAM_KEY=... 指定"
    exit 1
  fi

  mkdir -p "$RUNDIR"
  local env_args=(
    ANCHOR_UPSTREAM_KEY="$key"
    ANCHOR_PORT="${ANCHOR_PORT:-$DEFAULT_PORT}"
    ANCHOR_PROMOTE_AFTER_FIRST="${ANCHOR_PROMOTE_AFTER_FIRST:-1}"
  )
  if [ -n "${ANCHOR_UPSTREAM_URL:-}" ]; then
    env_args+=(ANCHOR_UPSTREAM_URL="$ANCHOR_UPSTREAM_URL")
  fi

  echo "starting deepseek-anchor-gateway ..."
  echo "  upstream: ${ANCHOR_UPSTREAM_URL:-<server default>}"
  echo "  port:     ${ANCHOR_PORT:-$DEFAULT_PORT}"
  echo "  mode:     promote-after-first=${ANCHOR_PROMOTE_AFTER_FIRST:-1}"
  echo "  log:      ${LOGFILE}"

  env "${env_args[@]}" node "$SERVER" >>"$LOGFILE" 2>&1 &
  local pid=$!
  echo "$pid" > "$PIDFILE"
  echo "started (pid ${pid})"
}

cmd_stop() {
  if ! is_running; then
    echo "not running"
    return 0
  fi
  local pid="$(cat "$PIDFILE")"
  kill "$pid" 2>/dev/null || true
  # 等它退出
  for _ in $(seq 1 20); do
    if ! kill -0 "$pid" 2>/dev/null; then break; fi
    sleep 0.2
  done
  rm -f "$PIDFILE"
  echo "stopped (pid ${pid})"
}

cmd_status() {
  if is_running; then
    echo "running (pid $(cat "$PIDFILE"))"
    echo "  log: ${LOGFILE}"
  else
    echo "stopped"
  fi
}

cmd_restart() {
  cmd_stop
  sleep 0.3
  cmd_start
}

# ── 分发 ────────────────────────────────────────────────────────────────────
case "${1:-start}" in
  start)   cmd_start ;;
  stop)    cmd_stop ;;
  restart) cmd_restart ;;
  status)  cmd_status ;;
  *)       echo "usage: $0 [start|stop|restart|status]" >&2; exit 2 ;;
esac
