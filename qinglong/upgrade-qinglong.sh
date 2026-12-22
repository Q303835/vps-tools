#!/usr/bin/env bash
# 青龙面板一键升级：备份 data -> 拉新镜像 -> 重建容器 -> 验证版本
# 用法: bash upgrade-qinglong.sh [--dry-run] [--yes] [--container 容器名]
# 自动探测 compose 目录和 data 挂载路径，不写死机器信息。
set -euo pipefail

CONTAINER="qinglong"
DRY_RUN=0
ASSUME_YES=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --yes|-y) ASSUME_YES=1 ;;
    --container) shift; CONTAINER="${1:?--container 需要容器名}" ;;
    *) echo "未知参数: $1"; exit 1 ;;
  esac
  shift
done

command -v docker >/dev/null || { echo "❌ 没装 docker"; exit 1; }
docker inspect "$CONTAINER" >/dev/null 2>&1 || { echo "❌ 找不到容器 $CONTAINER"; exit 1; }

IMAGE=$(docker inspect -f '{{.Config.Image}}' "$CONTAINER")
COMPOSE_DIR=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$CONTAINER" 2>/dev/null || true)
SERVICE=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.service"}}' "$CONTAINER" 2>/dev/null || true)
DATA_SRC=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/ql/data"}}{{.Source}}{{end}}{{end}}' "$CONTAINER")
OLD_VER=$(docker exec "$CONTAINER" sh -c 'grep -m1 "\"version\"" /ql/package.json' 2>/dev/null | sed 's/[^0-9.]//g' || echo "未知")

echo "容器: $CONTAINER"
echo "镜像: $IMAGE"
echo "当前版本: $OLD_VER"
echo "compose 目录: ${COMPOSE_DIR:-（不是 compose 部署）}（服务名: ${SERVICE:-未知}）"
echo "data 目录: ${DATA_SRC:-（未找到 /ql/data 挂载）}"

[ -n "$DATA_SRC" ] && [ -d "$DATA_SRC" ] || { echo "❌ data 不是宿主机目录挂载，升级会丢数据，已停止"; exit 1; }
if [ -z "$COMPOSE_DIR" ] || { [ ! -f "$COMPOSE_DIR/docker-compose.yml" ] && [ ! -f "$COMPOSE_DIR/compose.yml" ] && [ ! -f "$COMPOSE_DIR/docker-compose.yaml" ] && [ ! -f "$COMPOSE_DIR/compose.yaml" ]; }; then
  echo "❌ 没找到 compose 文件，这个脚本只支持 compose 部署，已停止"; exit 1
fi

if [ -z "$SERVICE" ]; then
  echo "❌ 没探测到 compose 服务名，为避免连带重启同 compose 的其他服务，已停止"; exit 1
fi

BACKUP="${DATA_SRC}.bak-$(date +%F-%H%M%S)"
[ -e "$BACKUP" ] && BACKUP="${BACKUP}-$$"
echo "备份到: $BACKUP"

if [ "$DRY_RUN" = 1 ]; then
  echo "（dry-run，不执行）将备份 data、docker compose pull、up -d 重建并验证版本"
  exit 0
fi

if [ "$ASSUME_YES" != 1 ]; then
  printf "确认升级？面板会中断一两分钟 [y/N] "
  read -r ans
  case "$ans" in y|Y|yes) ;; *) echo "已取消"; exit 0 ;; esac
fi

echo "== 备份 data =="
cp -a "$DATA_SRC" "$BACKUP"
echo "备份完成: $BACKUP"

cd "$COMPOSE_DIR"
# 镜像写死了版本号（如 whyour/qinglong:2.24.0-debian）时 pull 永远拉不到新版，改成滚动标签
case "$IMAGE" in
  whyour/qinglong:debian|whyour/qinglong:latest) ;;
  whyour/qinglong:*)
    echo "⚠️ 镜像写死了版本 $IMAGE，改成滚动标签 whyour/qinglong:debian（compose 已备份 .bak）"
    for f in docker-compose.yml compose.yml docker-compose.yaml compose.yaml; do
      if [ -f "$f" ] && grep -q 'whyour/qinglong:' "$f"; then
        cp -a "$f" "$f.bak-$(date +%F-%H%M%S)"
        sed -i "s|image:[[:space:]]*[\"']\{0,1\}whyour/qinglong:[^[:space:]\"']*[\"']\{0,1\}|image: whyour/qinglong:debian|" "$f"
      fi
    done
    if ! grep -qs 'image:[[:space:]]*whyour/qinglong:debian' docker-compose.yml compose.yml docker-compose.yaml compose.yaml; then
      echo "❌ compose 里没改成滚动标签（镜像写法可能特殊），已停止，请手动把镜像改成 whyour/qinglong:debian 后重跑"
      exit 1
    fi
    ;;
esac
echo "== 拉取新镜像 =="
docker compose pull ${SERVICE:+"$SERVICE"}
echo "== 重建容器 =="
docker compose up -d ${SERVICE:+"$SERVICE"}

# 容器重建后 apt 装的 Linux 依赖会丢，确保 extra.sh 里有，重启自动重装
if ! docker exec "$CONTAINER" sh -c 'grep -q "chromium" /ql/data/config/extra.sh' 2>/dev/null; then
  echo "⚠️ extra.sh 里没有 Chromium 安装命令，已补上（以后重启自动装）"
  docker exec "$CONTAINER" sh -c 'echo "apt-get update && apt-get install -y chromium chromium-driver fonts-wqy-zenhei" >> /ql/data/config/extra.sh'
fi
if ! docker exec "$CONTAINER" sh -c 'command -v chromium >/dev/null && command -v chromedriver >/dev/null' 2>/dev/null; then
  echo "== 补装 Chromium/驱动/中文字体（重建容器后丢失）=="
  docker exec "$CONTAINER" sh -c 'apt-get update && apt-get install -y chromium chromium-driver fonts-wqy-zenhei'
fi

echo "== 等待面板就绪 =="
READY=0
for i in $(seq 1 30); do
  if docker exec "$CONTAINER" sh -c 'wget -qO- http://127.0.0.1:5700 >/dev/null 2>&1 || curl -sf http://127.0.0.1:5700 >/dev/null 2>&1'; then
    READY=1
    break
  fi
  sleep 5
done
[ "$READY" = 1 ] || echo "⚠️ 等了 150 秒面板还没响应，看日志: docker logs $CONTAINER"

NEW_VER=$(docker exec "$CONTAINER" sh -c 'grep -m1 "\"version\"" /ql/package.json' 2>/dev/null | sed 's/[^0-9.]//g' || echo "未知")
if [ "$NEW_VER" = "$OLD_VER" ]; then
  echo "⚠️ 版本未变化: $OLD_VER -> $NEW_VER（可能已是最新版，或镜像仍写死版本，请检查 compose 里的 image）"
else
  echo "✅ 升级完成: $OLD_VER -> $NEW_VER"
fi
echo "备份保留在 $BACKUP，确认任务/环境变量正常后可删除。"
echo "回滚（只停青龙服务，不动同 compose 的其他服务）: cd $COMPOSE_DIR && docker compose stop $SERVICE && mv \"$DATA_SRC\" \"${DATA_SRC}.failed-$(date +%F-%H%M%S)\" && mv \"$BACKUP\" \"$DATA_SRC\"，再把 compose 里镜像改回旧版后 docker compose up -d $SERVICE"
