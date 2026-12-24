#!/usr/bin/env bash
# Oracle Cloud idle-instance keepalive: hold CPU and memory utilization
# above the Always Free idle threshold (all of CPU/network/memory < 20%
# over 7 days). Defaults: CPU 30% of all cores, memory 30% of total RAM.
# Both scripts recompute cores/RAM at container start, so they adapt
# automatically after an instance resize + reboot.
#
# Usage:
#   bash install-keepalive.sh
#   CPU_PERCENT=25 MEM_PERCENT=25 bash install-keepalive.sh
# Uninstall:
#   cd /opt/stacks/keepalive && docker compose down
set -euo pipefail

CPU_PERCENT="${CPU_PERCENT:-30}"
MEM_PERCENT="${MEM_PERCENT:-30}"
STACK_DIR="${STACK_DIR:-/opt/stacks/keepalive}"
RAW_BASE="${RAW_BASE:-https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/keepalive}"
# For local testing: KEEPALIVE_SRC_DIR=/path/to/keepalive bash install-keepalive.sh
KEEPALIVE_SRC_DIR="${KEEPALIVE_SRC_DIR:-}"

if [ "$(id -u)" -ne 0 ]; then
  echo "请用 root 运行" >&2
  exit 1
fi

case "$CPU_PERCENT" in ''|*[!0-9]*) echo "CPU_PERCENT 必须是整数: $CPU_PERCENT" >&2; exit 1;; esac
case "$MEM_PERCENT" in ''|*[!0-9]*) echo "MEM_PERCENT 必须是整数: $MEM_PERCENT" >&2; exit 1;; esac
if [ "$CPU_PERCENT" -lt 1 ] || [ "$CPU_PERCENT" -gt 90 ] || [ "$MEM_PERCENT" -lt 1 ] || [ "$MEM_PERCENT" -gt 80 ]; then
  echo "百分比超出安全范围 (CPU 1-90, MEM 1-80)" >&2
  exit 1
fi

# --- Docker ---
if ! command -v docker >/dev/null 2>&1; then
  echo "未检测到 Docker，尝试用 apt 安装..."
  if command -v apt-get >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq docker.io docker-compose-v2 || apt-get install -y -qq docker.io docker-compose
  else
    echo "非 apt 系统，请先手动安装 Docker 再重跑" >&2
    exit 1
  fi
fi
systemctl enable --now docker >/dev/null 2>&1 || true

if docker compose version >/dev/null 2>&1; then
  COMPOSE="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
  COMPOSE="docker-compose"
else
  echo "未检测到 docker compose，请先安装 compose 插件" >&2
  exit 1
fi

# --- Files ---
mkdir -p "$STACK_DIR"
if [ -f "$STACK_DIR/compose.yaml" ]; then
  BACKUP="$STACK_DIR/backup-$(date +%Y%m%d%H%M%S)"
  mkdir -p "$BACKUP"
  cp -a "$STACK_DIR/compose.yaml" "$STACK_DIR/cpu_keepalive.py" "$STACK_DIR/mem_keepalive.py" "$BACKUP/" 2>/dev/null || true
  echo "已有配置已备份到 $BACKUP"
fi

for f in compose.yaml cpu_keepalive.py mem_keepalive.py; do
  if [ -n "$KEEPALIVE_SRC_DIR" ]; then
    cp "$KEEPALIVE_SRC_DIR/$f" "$STACK_DIR/$f"
  else
    curl -fsSL "$RAW_BASE/$f" -o "$STACK_DIR/$f"
  fi
done

cat > "$STACK_DIR/.env" <<EOF
CPU_PERCENT=$CPU_PERCENT
MEM_PERCENT=$MEM_PERCENT
EOF

echo "部署到 $STACK_DIR (CPU ${CPU_PERCENT}%, MEM ${MEM_PERCENT}%)"
cd "$STACK_DIR"
$COMPOSE up -d
sleep 5
$COMPOSE ps
echo "--- 占用 (docker stats 的 CPU% 是单核口径, 除以核数才是整机占比) ---"
docker stats --no-stream --format '{{.Name}} cpu={{.CPUPerc}} mem={{.MemUsage}} memperc={{.MemPerc}}' cpu-keepalive mem-keepalive || true
free -m | head -2
echo "完成。卸载: cd $STACK_DIR && $COMPOSE down"
