#!/usr/bin/env bash
# install_tailscale.sh — VPS 一键安装 Tailscale 并加入自己的 tailnet
#
# 用法(交互式,推荐):
#   bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/install_tailscale.sh)
# 带参数:
#   bash -s -- --hostname=oracle-tokyo-arm < <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/install_tailscale.sh)
# 卸载(回滚):
#   bash -s -- --uninstall < <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/install_tailscale.sh)
#
# 加入前准备(在 Tailscale 管理后台,只做一次):
#   1. Access controls 策略里加 tagOwners(已有就合并进去):
#        "tagOwners": { "tag:vps": ["autogroup:admin"] }
#   2. Settings -> Keys -> Generate auth key:
#        Reusable 开 / Ephemeral 关 / Pre-approved 开 / Tags 填 tag:vps / 过期选 7 天
#      带 tag:vps 的密钥加入的机器不会 180 天后掉线;全队装完后把这个密钥删掉。
#   3. 自己的电脑/手机也装 Tailscale 并登录同一账号。
#
# 默认行为(针对服务器,刻意保守):
#   --accept-dns=false    不让 Tailscale 改服务器的 /etc/resolv.conf,避免 DNS 被接管出问题;
#                         从电脑上用名字访问这台机器不受影响,机器之间互访用 100.x 地址。
#   --accept-routes=false 不接受其他机器广播的子网路由,不动现有路由表。
#   不开 exit node、不广播子网、不开 Tailscale SSH(登录仍用原来的 SSH 密钥)。
#   已加入 tailnet 的机器重跑本脚本不会改动任何东西,直接显示现状退出。
#
# 授权密钥只通过隐藏输入或 --authkey-file 读取,写入 600 权限临时文件传给
# tailscale up --auth-key=file:...,不出现在命令行、进程列表和日志里,用完即删。
set -u
set -o pipefail

INSTALLER_URL="https://tailscale.com/install.sh"

OPT_HOSTNAME=""
OPT_AUTHKEY_FILE=""
OPT_LOGIN=0
OPT_ACCEPT_DNS="false"
OPT_SSH="false"
OPT_UPGRADE=0
OPT_FORCE_REAUTH=0
OPT_YES=0
OPT_DRY_RUN=0
OPT_UNINSTALL=0
OPT_INSTALL_ONLY=0

TMP_INSTALLER=""
TMP_KEYFILE=""

info()  { printf '%s\n' "$*"; }
warn()  { printf '⚠️  %s\n' "$*" >&2; }
die()   { printf '❌ %s\n' "$*" >&2; exit 1; }

cleanup() {
  [ -n "$TMP_INSTALLER" ] && rm -f "$TMP_INSTALLER"
  [ -n "$TMP_KEYFILE" ] && rm -f "$TMP_KEYFILE"
  return 0
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
用法: install_tailscale.sh [选项]

  --hostname=名字      在 tailnet 里的机器名(小写字母/数字/连字符)
                       不填则交互询问,默认用当前主机名;建议格式 厂商-城市-架构
                       例: oracle-tokyo-arm / azure-hongkong / aliyun-wuhan
  --authkey-file=路径  从文件读授权密钥(文件权限建议 600),不交互粘贴
  --login              用浏览器登录链接加入(不用授权密钥;机器多时不推荐)
  --accept-dns         让 Tailscale 接管本机 DNS(默认关,服务器不建议开)
  --ssh                开启 Tailscale SSH(默认关,继续用原来的 SSH 密钥登录)
  --upgrade            已安装时也重跑官方安装脚本升级到最新版
  --force-reauth       已加入时也重新认证(改名/换账号/换 tag 时用,会重置 Tailscale 设置)
  --yes                跳过确认提示(授权密钥仍会交互询问,除非给了 --authkey-file/--login)
  --dry-run            只打印检测结果和将要执行的动作,不改动系统
  --install-only       只安装并设开机自启,暂不加入 tailnet(账号还没注册时先装好)
  --uninstall          退出 tailnet 并卸载 Tailscale(回滚)
  -h, --help           显示本帮助
EOF
}

# ---------- 参数 ----------
while [ $# -gt 0 ]; do
  case "$1" in
    --hostname=*)     OPT_HOSTNAME="${1#*=}" ;;
    --hostname)       shift; [ $# -gt 0 ] || die "--hostname 需要一个名字"; OPT_HOSTNAME="$1" ;;
    --authkey-file=*) OPT_AUTHKEY_FILE="${1#*=}" ;;
    --authkey-file)   shift; [ $# -gt 0 ] || die "--authkey-file 需要一个路径"; OPT_AUTHKEY_FILE="$1" ;;
    --login)          OPT_LOGIN=1 ;;
    --accept-dns)     OPT_ACCEPT_DNS="true" ;;
    --ssh)            OPT_SSH="true" ;;
    --upgrade)        OPT_UPGRADE=1 ;;
    --force-reauth)   OPT_FORCE_REAUTH=1 ;;
    --yes|-y)         OPT_YES=1 ;;
    --dry-run)        OPT_DRY_RUN=1 ;;
    --install-only)   OPT_INSTALL_ONLY=1 ;;
    --uninstall)      OPT_UNINSTALL=1 ;;
    -h|--help)        usage; exit 0 ;;
    *) die "不认识的参数: $1(用 --help 看用法)" ;;
  esac
  shift
done

# ---------- 交互输入(优先 /dev/tty,管道运行也能问) ----------
have_tty() { [ -r /dev/tty ] && [ -w /dev/tty ]; }

ask() { # ask 提示语 变量名 [默认值]
  local prompt="$1" var="$2" def="${3:-}" ans=""
  if have_tty; then
    printf '%s' "$prompt" > /dev/tty
    IFS= read -r ans < /dev/tty || ans=""
  else
    printf '%s' "$prompt"
    IFS= read -r ans || ans=""
  fi
  [ -z "$ans" ] && ans="$def"
  printf -v "$var" '%s' "$ans"
}

ask_hidden() { # ask_hidden 提示语 变量名
  local prompt="$1" var="$2" ans=""
  if have_tty; then
    printf '%s' "$prompt" > /dev/tty
    IFS= read -r -s ans < /dev/tty || ans=""
    printf '\n' > /dev/tty
  else
    printf '%s' "$prompt"
    IFS= read -r -s ans || ans=""
    printf '\n'
  fi
  printf -v "$var" '%s' "$ans"
}

confirm() { # confirm 提示语 -> 0 继续 / 1 取消
  [ "$OPT_YES" = 1 ] && return 0
  local ans=""
  ask "$1 [y/N] " ans ""
  case "$ans" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

# ---------- 系统检测 ----------
detect_system() {
  OS_ID="unknown"; OS_NAME="unknown"
  if [ -r /etc/os-release ]; then
    OS_ID=$(sed -n 's/^ID=//p' /etc/os-release | head -n1 | tr -d '"')
    OS_NAME=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release | head -n1 | tr -d '"')
    [ -z "$OS_ID" ] && OS_ID="unknown"
    [ -z "$OS_NAME" ] && OS_NAME="$OS_ID"
  fi
  ARCH=$(uname -m 2>/dev/null || echo unknown)
  if [ -d /run/systemd/system ] || command -v systemctl >/dev/null 2>&1; then
    INIT="systemd"
  elif command -v rc-service >/dev/null 2>&1; then
    INIT="openrc"
  else
    INIT="unknown"
  fi
  RAW_HOSTNAME=$(hostname -s 2>/dev/null || hostname 2>/dev/null || echo vps)
}

sanitize_hostname() {
  printf '%s' "$1" \
    | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9-]+/-/g; s/-+/-/g; s/^-+//; s/-+$//' \
    | cut -c1-63 \
    | sed -E 's/-+$//'
}

valid_hostname() {
  printf '%s' "$1" | grep -Eq '^[a-z0-9]([a-z0-9-]*[a-z0-9])?$'
}

require_root() {
  [ "$(id -u)" = 0 ] && return 0
  # 脚本是文件形式时可用 sudo 重跑;bash <(curl...) 形式 fd 传不过去,提示先 sudo -i
  if [ -f "${BASH_SOURCE[0]:-}" ] && command -v sudo >/dev/null 2>&1; then
    info "当前不是 root,用 sudo 重新运行..."
    exec sudo bash "${BASH_SOURCE[0]}" "$@"
  fi
  die "需要 root 运行。先执行 sudo -i 切到 root,再运行一键命令(AWS 的 admin/ubuntu 机器就是这种情况)。"
}

# ---------- 服务管理 ----------
start_service() {
  case "$INIT" in
    systemd)
      systemctl enable --now tailscaled >/dev/null 2>&1 \
        || warn "systemctl enable --now tailscaled 失败,稍后加入若报错请看: journalctl -u tailscaled -n 50"
      ;;
    openrc)
      rc-update add tailscale default >/dev/null 2>&1 || true
      rc-service tailscale start >/dev/null 2>&1 \
        || rc-service tailscaled start >/dev/null 2>&1 \
        || warn "OpenRC 服务启动失败,请手动检查: rc-service tailscale status"
      ;;
    *)
      warn "没识别出 systemd/OpenRC,尝试后台启动 tailscaled(重启后不会自启,请自行加开机启动)"
      pgrep -x tailscaled >/dev/null 2>&1 || nohup tailscaled >/var/log/tailscaled.log 2>&1 &
      ;;
  esac
  # 等 daemon 的 socket 出现,首次最多 15 秒;已等过一次就只等 3 秒,避免坏服务时干等两轮
  local i=0 max_wait=15
  [ "${SOCKET_WAITED:-0}" = 1 ] && max_wait=3
  SOCKET_WAITED=1
  while [ $i -lt $max_wait ]; do
    [ -S /run/tailscale/tailscaled.sock ] && return 0
    [ -S /var/run/tailscale/tailscaled.sock ] && return 0
    sleep 1; i=$((i+1))
  done
  warn "tailscaled socket 等待超时还没出现,继续执行;若失败请先查服务状态。"
  return 0
}

stop_service() {
  case "$INIT" in
    systemd) systemctl disable --now tailscaled >/dev/null 2>&1 || true ;;
    openrc)
      rc-service tailscale stop >/dev/null 2>&1 || rc-service tailscaled stop >/dev/null 2>&1 || true
      rc-update del tailscale default >/dev/null 2>&1 || true
      ;;
    *) pkill -x tailscaled >/dev/null 2>&1 || true ;;
  esac
}

# ---------- 安装 ----------
bootstrap_curl() {
  command -v curl >/dev/null 2>&1 && return 0
  command -v wget >/dev/null 2>&1 && return 0
  info "系统里没有 curl/wget,先装 curl..."
  case "$OS_ID" in
    debian|ubuntu)
      DEBIAN_FRONTEND=noninteractive apt-get update -qq \
        && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates ;;
    alpine) apk add --no-cache curl ca-certificates ;;
    fedora|rhel|centos|rocky|almalinux)
      if command -v dnf >/dev/null 2>&1; then dnf install -y curl ca-certificates;
      else yum install -y curl ca-certificates; fi ;;
    arch) pacman -Sy --noconfirm curl ca-certificates ;;
    *) die "不认识的系统($OS_ID),请先手动安装 curl 再重跑。" ;;
  esac || die "安装 curl 失败,请手动处理后重跑。"
}

download_installer() {
  TMP_INSTALLER=$(mktemp /tmp/tailscale-install.XXXXXX.sh) || die "创建临时文件失败"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 3 -o "$TMP_INSTALLER" "$INSTALLER_URL" \
      || die "下载官方安装脚本失败($INSTALLER_URL),检查这台机器的外网/DNS 后重跑。"
  else
    wget -qO "$TMP_INSTALLER" "$INSTALLER_URL" \
      || die "下载官方安装脚本失败($INSTALLER_URL),检查这台机器的外网/DNS 后重跑。"
  fi
}

install_tailscale() {
  bootstrap_curl
  download_installer
  info "运行 Tailscale 官方安装脚本(自动识别发行版并加官方软件源)..."
  if sh "$TMP_INSTALLER"; then
    return 0
  fi
  warn "官方安装脚本失败。"
  if [ "$OS_ID" = "alpine" ] && command -v apk >/dev/null 2>&1; then
    info "Alpine 改用 apk 安装..."
    if apk add --no-cache tailscale; then return 0; fi
    # tailscale 在 community 仓库,没启用就启用(先备份)
    if [ -f /etc/apk/repositories ] && grep -Eq '^#.*/community' /etc/apk/repositories; then
      cp /etc/apk/repositories /etc/apk/repositories.bak-tailscale
      info "已备份 /etc/apk/repositories 到 /etc/apk/repositories.bak-tailscale,启用 community 仓库重试..."
      sed -i -E 's|^#(.*/community)|\1|' /etc/apk/repositories
      apk update && apk add --no-cache tailscale && return 0
    fi
  fi
  die "安装失败。把上面的报错截图发出来再排查;或按 https://tailscale.com/download/linux 手动装好后重跑本脚本(已装好会跳过安装直接加入)。"
}

# ---------- 卸载(回滚) ----------
do_uninstall() {
  detect_system
  info "系统: $OS_NAME ($ARCH), init: $INIT"
  if ! command -v tailscale >/dev/null 2>&1; then
    info "这台机器没装 tailscale,无需卸载。"
    exit 0
  fi
  confirm "将退出 tailnet、停服务并卸载 Tailscale,继续?" || { info "已取消。"; exit 0; }
  tailscale down >/dev/null 2>&1 || true
  tailscale logout >/dev/null 2>&1 || true
  stop_service
  case "$OS_ID" in
    debian|ubuntu) DEBIAN_FRONTEND=noninteractive apt-get remove -y tailscale ;;
    alpine) apk del tailscale ;;
    fedora|rhel|centos|rocky|almalinux)
      if command -v dnf >/dev/null 2>&1; then dnf remove -y tailscale; else yum remove -y tailscale; fi ;;
    arch) pacman -Rns --noconfirm tailscale ;;
    *) warn "不认识的系统($OS_ID),请手动卸载 tailscale 软件包。" ;;
  esac
  info "✅ 已卸载。注意两件事:"
  info "  1. 去 Tailscale 管理后台 Machines 页把这台机器删掉(本机卸载不会自动删后台记录)。"
  info "  2. 状态目录 /var/lib/tailscale 还留着;想彻底清干净再手动删: rm -rf /var/lib/tailscale"
  exit 0
}

# ---------- 主流程 ----------
main() {
  detect_system

  if [ "$OPT_UNINSTALL" = 1 ]; then
    [ "$OPT_DRY_RUN" = 1 ] && { info "[dry-run] 将退出 tailnet 并卸载 Tailscale($OS_NAME/$ARCH)"; exit 0; }
    require_root "$@"
    do_uninstall
  fi

  if [ "$OPT_INSTALL_ONLY" = 1 ]; then
    info "系统: $OS_NAME ($ARCH), init: $INIT"
    if [ "$OPT_DRY_RUN" = 1 ]; then
      info "[dry-run] 将只安装 Tailscale 并设开机自启,不加入 tailnet。未改动系统。"
      exit 0
    fi
    require_root "$@"
    if command -v tailscale >/dev/null 2>&1 && [ "$OPT_UPGRADE" = 0 ]; then
      info "✅ 已装 tailscale: $(tailscale version 2>/dev/null | head -n1),未改动。"
      start_service
      info "账号准备好后,不带 --install-only 重跑本脚本即可加入。"
      exit 0
    fi
    confirm "只安装 Tailscale 并设开机自启,暂不加入,继续?" || { info "已取消,系统未改动。"; exit 0; }
    install_tailscale
    command -v tailscale >/dev/null 2>&1 || die "安装后仍找不到 tailscale 命令,请把报错发出来排查。"
    start_service
    info "✅ 安装完成: $(tailscale version 2>/dev/null | head -n1),服务已设开机自启,尚未加入 tailnet。"
    info "账号准备好后,不带 --install-only 重跑本脚本即可加入。"
    exit 0
  fi

  # 机器名:参数 > 交互询问 > 当前主机名
  local default_name
  default_name=$(sanitize_hostname "$RAW_HOSTNAME")
  [ -z "$default_name" ] && default_name="vps"
  if [ -n "$OPT_HOSTNAME" ]; then
    TS_NAME=$(sanitize_hostname "$OPT_HOSTNAME")
    [ "$TS_NAME" != "$OPT_HOSTNAME" ] && warn "机器名已规范化为: $TS_NAME"
  elif [ "$OPT_YES" = 1 ] || [ "$OPT_DRY_RUN" = 1 ]; then
    TS_NAME="$default_name"
  else
    info "给这台机器在 tailnet 里起个名字,建议格式 厂商-城市-架构"
    info "例: oracle-tokyo-arm / oracle-singapore-arm-1 / azure-hongkong / aliyun-wuhan"
    ask "机器名 [$default_name]: " TS_NAME "$default_name"
    TS_NAME=$(sanitize_hostname "$TS_NAME")
  fi
  valid_hostname "$TS_NAME" || die "机器名不合法: '$TS_NAME'(只能小写字母/数字/连字符,不能以连字符开头结尾)"

  info "----------------------------------------"
  info "系统:     $OS_NAME ($ARCH), init: $INIT"
  info "当前主机名: $RAW_HOSTNAME"
  info "tailnet 机器名: $TS_NAME"
  info "接管 DNS: $OPT_ACCEPT_DNS(默认关,不动服务器 resolv.conf)"
  info "Tailscale SSH: $OPT_SSH(默认关,继续用原 SSH 密钥)"
  info "----------------------------------------"

  if [ "$OPT_DRY_RUN" = 1 ]; then
    if command -v tailscale >/dev/null 2>&1; then
      info "[dry-run] 已装 tailscale: $(tailscale version 2>/dev/null | head -n1)"
    else
      info "[dry-run] 将下载并运行官方安装脚本: $INSTALLER_URL"
    fi
    info "[dry-run] 将执行: tailscale up --reset --hostname=$TS_NAME --accept-dns=$OPT_ACCEPT_DNS --accept-routes=false --ssh=$OPT_SSH (+授权密钥文件或浏览器登录)"
    info "[dry-run] 未改动系统。"
    exit 0
  fi

  require_root "$@"

  # 已装:确保服务在跑,再看是否已加入
  if command -v tailscale >/dev/null 2>&1; then
    info "已装 tailscale: $(tailscale version 2>/dev/null | head -n1)"
    start_service
    local cur_ip
    cur_ip=$(tailscale ip -4 2>/dev/null | head -n1)
    if [ -n "$cur_ip" ] && [ "$OPT_FORCE_REAUTH" = 0 ] && [ "$OPT_UPGRADE" = 0 ]; then
      info "✅ 这台机器已经在 tailnet 里($cur_ip),未做任何改动:"
      tailscale status 2>/dev/null | head -n 5
      info "想改名/换账号/换 tag,加 --force-reauth 重跑;只升级加 --upgrade。"
      exit 0
    fi
  fi

  # 选加入方式(先问好再动系统,取消不留痕)
  local auth_args=() method=""
  if [ -n "$OPT_AUTHKEY_FILE" ]; then
    [ -f "$OPT_AUTHKEY_FILE" ] || die "授权密钥文件不存在: $OPT_AUTHKEY_FILE"
    local key_abs
    case "$OPT_AUTHKEY_FILE" in
      /*) key_abs="$OPT_AUTHKEY_FILE" ;;
      *)  key_abs="$PWD/$OPT_AUTHKEY_FILE" ;;
    esac
    auth_args=(--auth-key="file:$key_abs")
    method="授权密钥文件"
  elif [ "$OPT_LOGIN" = 1 ]; then
    method="浏览器登录链接"
  else
    if ! have_tty && [ ! -t 0 ]; then
      die "当前没有交互终端。请用 --authkey-file=路径 或 --login 指定加入方式。"
    fi
    info "加入方式:"
    info "  1) 粘贴授权密钥(推荐,机器多时一个密钥全队通用)"
    info "  2) 浏览器登录链接(打开链接点批准,每台都要点一次)"
    local choice=""
    ask "选 1 或 2 [1]: " choice "1"
    if [ "$choice" = "2" ]; then
      method="浏览器登录链接"
    else
      local key=""
      ask_hidden "粘贴授权密钥(tskey-auth- 开头,输入不显示): " key
      [ -n "$key" ] || die "没输入授权密钥,已取消,系统未改动。"
      case "$key" in
        tskey-*) ;;
        *) warn "这个密钥不是 tskey- 开头,可能粘错了;继续尝试,失败就检查后台重新生成。" ;;
      esac
      TMP_KEYFILE=$(mktemp /tmp/tailscale-authkey.XXXXXX) || die "创建临时文件失败"
      chmod 600 "$TMP_KEYFILE"
      printf '%s' "$key" > "$TMP_KEYFILE"
      key=""
      auth_args=(--auth-key="file:$TMP_KEYFILE")
      method="授权密钥"
    fi
  fi

  info "将要执行:"
  if command -v tailscale >/dev/null 2>&1 && [ "$OPT_UPGRADE" = 0 ]; then
    info "  - 跳过安装(已装),确保 tailscaled 开机自启"
  else
    info "  - 运行官方安装脚本装 Tailscale,并设开机自启"
  fi
  info "  - 以名字 $TS_NAME 加入 tailnet($method)"
  info "  - 不动现有 SSH/路由/DNS,公网端口一个不关"
  confirm "继续?" || { info "已取消,系统未改动。"; exit 0; }

  # 安装 / 升级
  if ! command -v tailscale >/dev/null 2>&1 || [ "$OPT_UPGRADE" = 1 ]; then
    install_tailscale
    command -v tailscale >/dev/null 2>&1 || die "安装后仍找不到 tailscale 命令,请把报错发出来排查。"
    info "安装完成: $(tailscale version 2>/dev/null | head -n1)"
  fi
  start_service

  # 加入
  local timeout="120s"
  [ "$method" = "浏览器登录链接" ] && timeout="300s"
  local up_args=(up --reset
    --hostname="$TS_NAME"
    --accept-dns="$OPT_ACCEPT_DNS"
    --accept-routes=false
    --ssh="$OPT_SSH"
    --timeout="$timeout")
  [ "${#auth_args[@]}" -gt 0 ] && up_args+=("${auth_args[@]}")
  [ "$OPT_FORCE_REAUTH" = 1 ] && up_args+=(--force-reauth)

  if [ "$method" = "浏览器登录链接" ]; then
    info "下面会出现一个登录链接,用浏览器打开并批准这台机器(链接 5 分钟内有效)..."
  else
    info "正在加入 tailnet..."
  fi
  if ! tailscale "${up_args[@]}"; then
    warn "加入失败,按顺序排查:"
    warn "  1. 授权密钥是否过期/被删;后台生成时 Reusable、Pre-approved 要开,Ephemeral 要关"
    warn "  2. 用 tag:vps 的密钥前,Access controls 里必须先有 tagOwners 定义 tag:vps"
    warn "  3. 后台 Machines 页看这台机器是否在等批准(device approval)"
    warn "  4. 容器/LXC 机器缺 TUN 设备会起不来;普通 VPS 不受影响"
    warn "  5. 服务日志: journalctl -u tailscaled -n 50(systemd)或 rc-service tailscale status(OpenRC)"
    die "加入失败,系统除安装 Tailscale 外未改动;修好后重跑本脚本即可。"
  fi

  # 验证
  local ip4 ip6
  ip4=$(tailscale ip -4 2>/dev/null | head -n1)
  ip6=$(tailscale ip -6 2>/dev/null | head -n1)
  if [ -z "$ip4" ]; then
    warn "tailscale up 没报错但没拿到 100.x 地址,多半在等后台批准:"
    tailscale status 2>/dev/null | head -n 10
    die "去管理后台 Machines 页批准这台机器后,运行 tailscale status 确认。"
  fi

  info "----------------------------------------"
  info "✅ 已加入 tailnet"
  info "机器名:   $TS_NAME"
  info "内网 IPv4: $ip4"
  [ -n "$ip6" ] && info "内网 IPv6: $ip6"
  tailscale status 2>/dev/null | head -n 5
  info "----------------------------------------"
  info "下一步:"
  info "  1. 电脑装 Tailscale 登录同一账号后,直接: ssh root@$TS_NAME"
  info "     面板: http://$TS_NAME:5700(换成对应端口;AWS 机器登录用户是 admin/ubuntu)"
  info "  2. 在电脑上测连接质量: tailscale ping $TS_NAME"
  info "     显示 direct 是直连;via DERP 是走中继,延迟会高一些。"
  info "  3. 若授权密钥没带 tag:vps,去后台 Machines 页对这台机器选 Disable key expiry,"
  info "     否则 180 天后会掉线;带 tag 的不用管。"
  info "  4. 先别关公网 SSH,双通道跑稳了再考虑只留内网。"
  info "回滚卸载: 本脚本加 --uninstall"
}

main "$@"
