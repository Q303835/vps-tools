#!/usr/bin/env bash
# 全新机器一键安装青龙面板 Debian 版 + 常用依赖
# 镜像 whyour/qinglong:2.24.0-debian（Debian 12 + Node 24 + Python 3.11）
# 做什么：
#   1. 没有 Docker 就装 Docker（含 compose 插件）
#   2. 写 compose.yaml 起青龙，data 数据卷持久化
#   3. 容器里装 Chromium + ChromeDriver + 文泉驿中文字体，并写进 extra.sh
#      （以后重建/升级容器会自动装回，不用手动再装）
#   4. 装 Python 依赖到 /ql/data/dep_cache/python3（和面板依赖管理同一个位置，
#      数据卷里，重建容器不丢），逐个装、逐个验证 import，最后汇总失败项
# 注意：脚本装的依赖不会出现在面板「依赖管理」列表里（那是面板数据库记录），
#       但任务里 import 完全正常。想让面板列表里也显示，之后在面板里把同名
#       依赖再添加一遍即可，有缓存装得很快。
set -uo pipefail

#IMAGE="whyour/qinglong:2.24.0-debian"
IMAGE="whyour/qinglong:debian"
CONTAINER="qinglong"

# Python 依赖清单（按现有面板截图去重：requests、webdriver_manager 各重复一次；
PY_DEPS=(
  ddddocr
  requests
  pycryptodome
  PySocks
  cryptography
  loguru
  selenium
  curl_cffi
  beautifulsoup4
  undetected-chromedriver
  webdriver_manager
  bs4
  cloudscraper
)

die() { echo "❌ $*" >&2; exit 1; }

echo "=== 青龙 Debian 版一键安装 ==="
echo "系统: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-未知}")  架构: $(uname -m)"
[ "$(id -u)" = "0" ] || die "请用 root 运行（你平时就是 root@IP 登录）"

read -r -p "安装目录 [/opt/stacks/qinglong]: " INSTALL_DIR
INSTALL_DIR="${INSTALL_DIR:-/opt/stacks/qinglong}"
read -r -p "面板端口 [5700]: " PANEL_PORT
PANEL_PORT="${PANEL_PORT:-5700}"
case "$PANEL_PORT" in *[!0-9]*) die "端口必须是数字: $PANEL_PORT";; esac

# ---------- Docker ----------
if ! command -v docker >/dev/null 2>&1; then
  read -r -p "这台机器没有 Docker，现在安装？[y/N]: " ans
  [ "$ans" = "y" ] || die "已取消。先装好 Docker 再跑本脚本"
  echo "==> 安装 Docker（官方脚本）"
  curl -fsSL https://get.docker.com | sh || die "Docker 安装失败，看上面报错"
  systemctl enable --now docker 2>/dev/null || service docker start 2>/dev/null || true
fi
docker info >/dev/null 2>&1 || die "Docker 装了但没在运行，先 systemctl start docker 再重跑"
docker compose version >/dev/null 2>&1 || die "没有 docker compose 插件，先装 docker-compose-plugin 再重跑"
echo "Docker: $(docker --version)"

# ---------- 前置检查 ----------
if docker inspect "$CONTAINER" >/dev/null 2>&1; then
  docker ps -a --filter "name=^/${CONTAINER}$" --format '{{.Names}}\t{{.Image}}\t{{.Status}}'
  die "已经有名为 $CONTAINER 的容器了，脚本不覆盖。要重装先 docker rm -f $CONTAINER 再跑"
fi
if command -v ss >/dev/null 2>&1 && ss -lnt | grep -q ":${PANEL_PORT} "; then
  die "端口 $PANEL_PORT 已被占用，换一个端口重跑"
fi

# ---------- compose ----------
mkdir -p "$INSTALL_DIR/data" || die "建不了目录 $INSTALL_DIR"
COMPOSE_FILE="$INSTALL_DIR/compose.yaml"
if [ -f "$COMPOSE_FILE" ]; then
  BAK="$COMPOSE_FILE.bak-$(date +%Y%m%d-%H%M%S)"
  cp -a "$COMPOSE_FILE" "$BAK" && echo "已有 compose.yaml，已备份到 $BAK"
fi
cat > "$COMPOSE_FILE" <<EOF
services:
  web:
    image: $IMAGE
    container_name: $CONTAINER
    hostname: $CONTAINER
    restart: unless-stopped
    ports:
      - "$PANEL_PORT:5700"
    volumes:
      - ./data:/ql/data
    environment:
      - TZ=Asia/Shanghai
EOF
echo "已写 $COMPOSE_FILE"

cd "$INSTALL_DIR" || die "进不了 $INSTALL_DIR"
echo "==> 拉镜像并启动（首次拉取约 200MB）"
docker compose up -d || die "容器启动失败，看上面报错；compose 文件在 $COMPOSE_FILE"

echo "==> 等面板起来"
for i in $(seq 1 30); do
  [ "$(docker inspect "$CONTAINER" --format '{{.State.Running}}' 2>/dev/null)" = "true" ] || break
  if command -v curl >/dev/null 2>&1; then
    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "http://127.0.0.1:${PANEL_PORT}/" 2>/dev/null || echo 000)"
    [ "$code" != "000" ] && break
  else
    sleep 2; [ "$i" -ge 5 ] && break
  fi
  sleep 2
done
docker ps --filter "name=^/${CONTAINER}$" --format '{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
docker exec "$CONTAINER" sh -c 'grep PRETTY_NAME /etc/os-release; python3 --version; node --version' \
  || die "容器没正常起来，看日志: docker logs --tail 100 $CONTAINER"

# ---------- Linux 依赖：Chromium + 驱动 + 中文字体 ----------
# Debian 包名（Alpine 的 chromium-chromedriver / font-wqy-zenhei 在 Debian 里不存在）
echo "==> 装 Chromium + ChromeDriver + 中文字体（apt，几分钟）"
if docker exec "$CONTAINER" sh -c 'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y chromium chromium-driver fonts-wqy-zenhei'; then
  docker exec "$CONTAINER" sh -c 'chromium --version; chromedriver --version; fc-list :lang=zh | head -2'
else
  echo "⚠️ Chromium 安装失败，面板本身不受影响，稍后手动装："
  echo "   docker exec -it $CONTAINER bash -c 'apt-get update && apt-get install -y chromium chromium-driver fonts-wqy-zenhei'"
fi

# 写进 extra.sh：重建容器后自动装回
EXTRA="$INSTALL_DIR/data/config/extra.sh"
mkdir -p "$(dirname "$EXTRA")"
if ! grep -qs 'qinglong-debian-chromium' "$EXTRA"; then
  cat >> "$EXTRA" <<'EOS'

# qinglong-debian-chromium: 重建容器后自动装回 Chromium + 驱动 + 中文字体
if ! command -v chromium >/dev/null 2>&1 || ! command -v chromedriver >/dev/null 2>&1 || ! fc-list :lang=zh 2>/dev/null | grep -q .; then
  apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y chromium chromium-driver fonts-wqy-zenhei
fi
EOS
  echo "已把 Chromium 自动安装写进 $EXTRA"
fi

# ---------- Python 依赖 ----------
echo "==> 装 Python 依赖（共 ${#PY_DEPS[@]} 个，逐个装，失败不中断）"
FAILED=()
for pkg in "${PY_DEPS[@]}"; do
  echo "--- pip install $pkg"
  if docker exec "$CONTAINER" pip3 install --prefix /ql/data/dep_cache/python3 "$pkg" >/tmp/ql-pip-$$.log 2>&1; then
    echo "✅ $pkg"
  else
    echo "❌ $pkg 安装失败，最后几行日志："
    tail -5 /tmp/ql-pip-$$.log
    FAILED+=("$pkg")
  fi
done
rm -f /tmp/ql-pip-$$.log

echo "==> 验证 import"
docker exec "$CONTAINER" python3 - <<'PY'
mods = ["ddddocr", "requests", "Crypto", "socks", "cryptography", "loguru",
        "selenium", "curl_cffi", "bs4", "undetected_chromedriver",
        "webdriver_manager", "cloudscraper"]
bad = []
for m in mods:
    try:
        __import__(m)
        print(f"✅ import {m}")
    except Exception as e:
        print(f"❌ import {m}: {e}")
        bad.append(m)
print("IMPORT_FAIL:" + ",".join(bad) if bad else "IMPORT_ALL_OK")
PY

# ---------- 收尾 ----------
PUB_IP="$(curl -s --max-time 5 https://api.ipify.org 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}')"
cat <<EOF

✅ 安装完成。
面板地址: http://${PUB_IP:-<这台机器的公网IP>}:$PANEL_PORT
1. 马上打开面板设置管理员账号密码（新面板谁先打开谁就是管理员，别裸奔）。
2. 打不开先查甲骨文安全列表/NSG 有没有放行 TCP $PANEL_PORT 入站，脚本改不了云上防火墙。
3. 依赖装在数据卷里（$INSTALL_DIR/data），重建容器不丢；Chromium 靠 extra.sh 自动装回。
4. 脚本装的依赖不显示在面板「依赖管理」列表里，但 import 正常；想显示就去面板里
   把同名依赖再添加一遍（有缓存，很快）。Linux页面 Debian 里叫
chromium
chromium-driver
fonts-wqy-zenhei
5. 依赖名称,在依赖管理python，点击自动拆分
ddddocr
requests
pycryptodome
PySocks
cryptography
loguru
selenium
curl_cffi
beautifulsoup4
undetected-chromedriver
webdriver_manager
bs4
cloudscraper
卸载/回滚: cd $INSTALL_DIR && docker compose down（data 目录保留，删掉 $INSTALL_DIR 才是彻底删除）
EOF
if [ "${#FAILED[@]}" -gt 0 ]; then
  echo "⚠️ 以下 Python 依赖安装失败，把上面对应日志发我: ${FAILED[*]}"
fi
