#!/usr/bin/env bash
# fix-oracle-ipv6.sh
# 甲骨文云 Ubuntu/Debian (netplan) 重装后获取 IPv6 修复脚本
#
# 作用:
#   1. 自动探测默认网卡 (可用 --iface 指定)
#   2. 备份 /etc/netplan 到 /root/netplan-backup-<时间>
#   3. 写入 /etc/netplan/99-oci-ipv6.yaml, 开启 dhcp6 + accept-ra
#      (覆盖重装脚本留下的 accept-ra: false, 不动现有 IPv4 配置)
#   4. netplan apply 后等待 DHCPv6 发下公网 IPv6 并验证出站
#   5. 若拿到地址但出站不通, 打印甲骨文控制台补路由的步骤
#
# 用法:
#   bash fix-oracle-ipv6.sh              # 交互式, 执行前确认
#   bash fix-oracle-ipv6.sh --dry-run    # 只预览将要做的事, 不改任何东西
#   bash fix-oracle-ipv6.sh --yes        # 不询问, 直接执行
#   bash fix-oracle-ipv6.sh --iface 网卡名
#
# 回滚:
#   rm /etc/netplan/99-oci-ipv6.yaml && netplan apply
#   (备份目录在脚本输出里, 不要删)

set -u

YES=0
DRY_RUN=0
FORCE=0
IFACE_ARG=""

usage() {
    sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        -y|--yes) YES=1 ;;
        --dry-run) DRY_RUN=1 ;;
        --force) FORCE=1 ;;
        --iface)
            shift
            [ $# -gt 0 ] || { echo "错误: --iface 后面要跟网卡名" >&2; exit 1; }
            IFACE_ARG="$1"
            ;;
        -h|--help) usage; exit 0 ;;
        *) echo "未知参数: $1 (用 --help 查看用法)" >&2; exit 1 ;;
    esac
    shift
done

confirm() {
    # $1 = 提示语; --yes 时直接通过
    [ "$YES" -eq 1 ] && return 0
    printf '%s [y/N] ' "$1"
    read -r ans
    case "$ans" in
        y|Y|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

detect_iface() {
    local dev
    dev=$(ip -4 route show default 2>/dev/null | awk '{print $5; exit}')
    [ -n "$dev" ] && { echo "$dev"; return; }
    dev=$(ip route show default 2>/dev/null | awk '{print $5; exit}')
    [ -n "$dev" ] && { echo "$dev"; return; }
    ip -o link show up 2>/dev/null | awk -F': ' '$2 != "lo" {print $2; exit}' | cut -d@ -f1
}

IFACE="${IFACE_ARG:-$(detect_iface)}"
if [ -z "$IFACE" ]; then
    echo "错误: 没探测到网卡, 请用 --iface 网卡名 指定 (ip -br link 查看)" >&2
    exit 1
fi
case "$IFACE" in
    *[!A-Za-z0-9_.-]*)
        echo "错误: 网卡名不合法: $IFACE" >&2
        exit 1
        ;;
esac
if [ "$DRY_RUN" -eq 0 ] && ! ip link show dev "$IFACE" >/dev/null 2>&1; then
    echo "错误: 网卡 $IFACE 不存在, 现有网卡:" >&2
    ip -br link >&2
    exit 1
fi

OS_NAME="unknown"
[ -r /etc/os-release ] && OS_NAME=$(. /etc/os-release; echo "${PRETTY_NAME:-unknown}")
echo "系统: $OS_NAME"
echo "网卡: $IFACE"
echo "当前 IPv6:"
ip -6 addr show dev "$IFACE" 2>/dev/null | grep -E 'inet6' || echo "  (无)"

NETPLAN_FILE="/etc/netplan/99-oci-ipv6.yaml"

if [ "$DRY_RUN" -eq 1 ]; then
    echo
    echo "[dry-run] 将要执行, 不会修改任何东西:"
    echo "  1. 备份 /etc/netplan 到 /root/netplan-backup-<时间>"
    echo "  2. 写入 $NETPLAN_FILE:"
    cat <<EOF
network:
  version: 2
  ethernets:
    $IFACE:
      dhcp6: true
      accept-ra: true
EOF
    echo "  3. chmod 600 $NETPLAN_FILE"
    echo "  4. netplan generate && netplan apply"
    echo "  5. 等待 DHCPv6 发下公网 IPv6, 并用 curl -6 验证出站"
    exit 0
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "错误: 请用 root 运行这个脚本" >&2
    exit 1
fi

if ! command -v netplan >/dev/null 2>&1; then
    echo "错误: 没找到 netplan, 这个脚本只适用于 Ubuntu/Debian 的 netplan 系统" >&2
    exit 1
fi

# 已经能正常用 IPv6 就不用改了
if [ "$FORCE" -eq 0 ] \
   && ip -6 addr show dev "$IFACE" scope global 2>/dev/null | grep -q 'inet6' \
   && command -v curl >/dev/null 2>&1 \
   && [ -n "$(curl -6 -m 10 -s https://api64.ipify.org 2>/dev/null)" ]; then
    echo "IPv6 已经正常 (有公网地址且出站通), 不需要修复。强制重跑加 --force"
    exit 0
fi

# 系统层面把 IPv6 关了的情况
DISABLED=$(sysctl -n net.ipv6.conf.all.disable_ipv6 2>/dev/null || echo 0)
if [ "$DISABLED" = "1" ]; then
    echo "检测到 net.ipv6.conf.all.disable_ipv6 = 1, 系统把 IPv6 关了。相关配置:"
    grep -RHE 'disable_ipv6' /etc/sysctl.conf /etc/sysctl.d/ /usr/lib/sysctl.d/ 2>/dev/null || echo "  (没找到写死它的配置文件)"
    if confirm "现在开启 IPv6 并写入 /etc/sysctl.d/99-enable-ipv6.conf 持久化?"; then
        sysctl -w net.ipv6.conf.all.disable_ipv6=0 >/dev/null
        sysctl -w net.ipv6.conf.default.disable_ipv6=0 >/dev/null
        sysctl -w "net.ipv6.conf.$IFACE.disable_ipv6=0" >/dev/null 2>&1 || true
        cat > /etc/sysctl.d/99-enable-ipv6.conf <<EOF
net.ipv6.conf.all.disable_ipv6 = 0
net.ipv6.conf.default.disable_ipv6 = 0
net.ipv6.conf.$IFACE.disable_ipv6 = 0
EOF
        echo "IPv6 已开启"
    else
        echo "已取消。IPv6 被关着时拿不到地址, 先处理 disable_ipv6 再跑本脚本"
        exit 1
    fi
fi

# 网卡没出现在现有 netplan 里时提醒 (可能是 match/set-name 写法)
if ! grep -Rqs "^[[:space:]]*$IFACE:" /etc/netplan/*.yaml 2>/dev/null; then
    echo "提醒: 现有 netplan 文件里没找到网卡 $IFACE 的定义, 现有文件:"
    ls -l /etc/netplan/ 2>/dev/null
    echo "如果现有配置用的是 match/set-name 写法, 新增文件可能和它冲突"
    confirm "仍然继续写入 $NETPLAN_FILE?" || { echo "已取消"; exit 1; }
fi

confirm "确认对网卡 $IFACE 开启 DHCPv6 (dhcp6 + accept-ra) 并 netplan apply?" \
    || { echo "已取消"; exit 1; }

# 备份
BK="/root/netplan-backup-$(date +%Y%m%d-%H%M%S)"
[ -e "$BK" ] && BK="$BK-$$"
cp -a /etc/netplan "$BK" || { echo "错误: 备份 /etc/netplan 失败, 已停止" >&2; exit 1; }
echo "备份在: $BK (不要删)"

# 写入覆盖配置 (99 排序靠后, 覆盖 50-cloud-init.yaml 里的 accept-ra: false)
cat > "$NETPLAN_FILE" <<EOF
network:
  version: 2
  ethernets:
    $IFACE:
      dhcp6: true
      accept-ra: true
EOF
chmod 600 "$NETPLAN_FILE"
echo "已写入 $NETPLAN_FILE"

if ! netplan generate; then
    echo "错误: netplan generate 失败, 回滚删除 $NETPLAN_FILE" >&2
    rm -f "$NETPLAN_FILE"
    echo "原配置备份在 $BK"
    exit 1
fi

echo "正在 netplan apply (SSH 可能卡几秒, 不要关窗口)..."
if ! netplan apply; then
    echo "错误: netplan apply 失败, 回滚删除 $NETPLAN_FILE 并重新 apply" >&2
    rm -f "$NETPLAN_FILE"
    netplan apply
    echo "原配置备份在 $BK"
    exit 1
fi

# 等 DHCPv6 发地址, 最多约 30 秒
ADDR=""
i=0
while [ "$i" -lt 15 ]; do
    ADDR=$(ip -6 addr show dev "$IFACE" scope global 2>/dev/null | awk '/inet6/ {print $2; exit}')
    [ -n "$ADDR" ] && break
    sleep 2
    i=$((i + 1))
done

echo
ip -6 addr show dev "$IFACE" scope global
ip -6 route

CURL_OUT=""
if command -v curl >/dev/null 2>&1; then
    CURL_OUT=$(curl -6 -m 10 -s https://api64.ipify.org 2>/dev/null || true)
fi

echo
if [ -n "$ADDR" ] && [ -n "$CURL_OUT" ]; then
    echo "✅ IPv6 完全正常: $ADDR"
    echo "   出站验证通过 (curl -6 返回 $CURL_OUT), 控制台路由也不用再加了"
elif [ -n "$ADDR" ]; then
    echo "✅ 系统内已拿到公网 IPv6: $ADDR"
    echo "⚠️  但出站还不通 (curl -6 无返回), 这是甲骨文控制台缺 IPv6 路由"
    echo
    echo "现在去甲骨文控制台补路由:"
    echo "  1. 实例详情 -> Networking -> 点子网名 -> Route Table (蓝色链接)"
    echo "  2. Add Route Rules: Protocol Version 选 IPv6"
    echo "     Target Type: Internet Gateway"
    echo "     Destination CIDR Block: ::/0"
    echo "     Target Internet Gateway: 选现有的那个 (和 0.0.0.0/0 那条同一个)"
    echo "  3. 提交后回服务器重测: curl -6 -m 10 -s https://api64.ipify.org; echo"
    echo "  4. 若还是不通, 再查安全列表 Egress Rules 有没有 ::/0 + All Protocols 出站规则"
else
    echo "❌ 30 秒内没拿到公网 IPv6 地址 (只有 fe80:: 或没有地址)"
    echo "   先确认甲骨文控制台里这台实例的 VNIC 已分配 IPv6 地址,"
    echo "   且子网有 IPv6 前缀; 然后重启一次机器再看, DHCPv6 有时要重启才发"
    echo "   排查命令: networkctl status $IFACE --no-pager"
fi

echo
echo "回滚方法: rm $NETPLAN_FILE && netplan apply"
echo "备份目录: $BK (不要删)"

[ -n "$ADDR" ]
