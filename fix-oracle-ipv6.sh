#!/usr/bin/env bash
# fix-oracle-ipv6.sh
# 甲骨文云 Ubuntu/Debian 重装后获取 IPv6 修复脚本
# 支持的网络管理方式 (自动探测): netplan / systemd-networkd / ifupdown / NetworkManager
#
# 作用:
#   1. 自动探测默认网卡和网络管理方式 (网卡可用 --iface 指定)
#   2. 若已有公网 IPv6: 只验证出站, 不改任何配置
#      出站不通时打印甲骨文控制台补 Route Table 路由的步骤
#   3. 若没有公网 IPv6: 先备份现有网络配置, 再按管理方式开启 DHCPv6 + 接受 RA
#      netplan:        写入 /etc/netplan/99-oci-ipv6.yaml (dhcp6 + accept-ra)
#      systemd-networkd: 修改匹配的 .network 文件 (DHCP=yes + IPv6AcceptRA=yes)
#      ifupdown:       添加 iface <网卡> inet6 dhcp 配置
#      NetworkManager: nmcli 设置 ipv6.method=auto
#   4. 应用配置后等待 DHCPv6 发下公网 IPv6 并验证出站
#
# 用法:
#   bash fix-oracle-ipv6.sh              # 交互式, 执行前确认
#   bash fix-oracle-ipv6.sh --dry-run    # 只预览将要做的事, 不改任何东西
#   bash fix-oracle-ipv6.sh --yes        # 不询问, 直接执行
#   bash fix-oracle-ipv6.sh --iface 网卡名
#   bash fix-oracle-ipv6.sh --force      # 已有 IPv6 也强制重新配置
#
# 回滚方法会在脚本输出里打印, 备份目录不要删

set -u

YES=0
DRY_RUN=0
FORCE=0
IFACE_ARG=""
BK=""
ROLLBACK_MSG=""

usage() {
    awk 'NR == 1 {next} /^#/ {sub(/^# ?/, ""); print; next} {exit}' "$0"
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

global_addr() {
    # 只认公网地址, 排除链路本地 fe80:: 和 ULA fc00::/7
    ip -6 addr show dev "$IFACE" scope global 2>/dev/null \
        | awk '/inet6/ && $2 !~ /^(fe80|f[cd])/ {print $2; exit}'
}

CURL_OUT=""
egress_ok() {
    CURL_OUT=""
    if command -v curl >/dev/null 2>&1; then
        CURL_OUT=$(curl -6 -m 10 -s https://api64.ipify.org 2>/dev/null || true)
        [ -n "$CURL_OUT" ]
    else
        ping -6 -c 2 -W 3 2606:4700:4700::1111 >/dev/null 2>&1
    fi
}

print_console_steps() {
    echo "现在去甲骨文控制台补路由:"
    echo "  1. 实例详情 -> Networking -> 点 Subnet 名 -> Route Table (蓝色链接)"
    echo "  2. Add Route Rules: Protocol Version 选 IPv6"
    echo "     Target Type: Internet Gateway"
    echo "     Destination CIDR Block: ::/0"
    echo "     Target Internet Gateway: 选现有的那个 (和 0.0.0.0/0 那条同一个)"
    echo "  3. 提交后回服务器重测: curl -6 -m 10 -s https://api64.ipify.org; echo"
    echo "  4. 若还是不通, 再查 Security List 的 Egress Rules 有没有 ::/0 + All Protocols"
}

is_active() {
    command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet "$1" 2>/dev/null
}

detect_backend() {
    if command -v netplan >/dev/null 2>&1 \
       && ls /etc/netplan/*.yaml >/dev/null 2>&1; then
        echo netplan
    elif command -v nmcli >/dev/null 2>&1 && is_active NetworkManager \
       && nmcli -g GENERAL.STATE device show "$IFACE" 2>/dev/null | grep -qi connected; then
        echo networkmanager
    elif is_active systemd-networkd; then
        echo systemd-networkd
    elif command -v ifup >/dev/null 2>&1 && [ -f /etc/network/interfaces ]; then
        echo ifupdown
    else
        echo unknown
    fi
}

backup_dir() {
    # $1 = 要备份的目录, $2 = 备份名前缀; 设置 BK
    BK="/root/$2-backup-$(date +%Y%m%d-%H%M%S)"
    [ -e "$BK" ] && BK="$BK-$$"
    if [ -d "$1" ]; then
        cp -a "$1" "$BK" || return 1
    else
        mkdir -p "$BK" || return 1
    fi
    echo "备份在: $BK (不要删)"
}

apply_netplan() {
    local file="/etc/netplan/99-oci-ipv6.yaml"
    if ! grep -Rqs "^[[:space:]]*$IFACE:" /etc/netplan/*.yaml 2>/dev/null; then
        echo "提醒: 现有 netplan 文件里没找到网卡 $IFACE 的定义, 现有文件:"
        ls -l /etc/netplan/ 2>/dev/null
        echo "如果现有配置用的是 match/set-name 写法, 新增文件可能和它冲突"
        confirm "仍然继续写入 $file?" || return 1
    fi
    backup_dir /etc/netplan netplan || { echo "错误: 备份失败" >&2; return 1; }
    cat > "$file" <<EOF
network:
  version: 2
  ethernets:
    $IFACE:
      dhcp6: true
      accept-ra: true
EOF
    chmod 600 "$file"
    echo "已写入 $file"
    ROLLBACK_MSG="rm $file && netplan apply"
    if ! netplan generate; then
        echo "错误: netplan generate 失败, 回滚删除 $file" >&2
        rm -f "$file"
        return 1
    fi
    echo "正在 netplan apply (SSH 可能卡几秒, 不要关窗口)..."
    if ! netplan apply; then
        echo "错误: netplan apply 失败, 回滚删除 $file 并重新 apply" >&2
        rm -f "$file"
        netplan apply
        return 1
    fi
}

apply_networkd() {
    local file="" f created=0
    # 先找 networkctl 报告的正在管理这块网卡的 .network 文件
    if command -v networkctl >/dev/null 2>&1; then
        file=$(networkctl status "$IFACE" --no-pager 2>/dev/null \
               | awk -F': ' '/Network File:/ {print $2; exit}')
        case "$file" in
            /etc/systemd/network/*.network) ;;
            *) file="" ;;
        esac
    fi
    if [ -z "$file" ]; then
        for f in /etc/systemd/network/*.network; do
            [ -e "$f" ] || continue
            if grep -Eq "^[[:space:]]*Name[[:space:]]*=.*(^|[[:space:]])$IFACE([[:space:]]|$)" "$f"; then
                file="$f"
                break
            fi
        done
    fi

    backup_dir /etc/systemd/network systemd-network || { echo "错误: 备份失败" >&2; return 1; }
    mkdir -p /etc/systemd/network

    if [ -z "$file" ]; then
        file="/etc/systemd/network/10-oci-ipv6.network"
        cat > "$file" <<EOF
[Match]
Name=$IFACE

[Network]
DHCP=yes
IPv6AcceptRA=yes
EOF
        created=1
        echo "已新建 $file"
        ROLLBACK_MSG="rm $file && networkctl reconfigure $IFACE"
    else
        echo "修改现有配置: $file"
        if grep -Eq '^[[:space:]]*DHCP[[:space:]]*=' "$file"; then
            sed -i -E 's/^[[:space:]]*DHCP[[:space:]]*=.*/DHCP=yes/' "$file"
        elif grep -Eq '^\[Network\]' "$file"; then
            sed -i '/^\[Network\]/a DHCP=yes' "$file"
        else
            printf '\n[Network]\nDHCP=yes\n' >> "$file"
        fi
        if grep -Eq '^[[:space:]]*IPv6AcceptRA[[:space:]]*=' "$file"; then
            sed -i -E 's/^[[:space:]]*IPv6AcceptRA[[:space:]]*=.*/IPv6AcceptRA=yes/' "$file"
        elif grep -Eq '^\[Network\]' "$file"; then
            sed -i '/^\[Network\]/a IPv6AcceptRA=yes' "$file"
        else
            printf '\n[Network]\nIPv6AcceptRA=yes\n' >> "$file"
        fi
        ROLLBACK_MSG="cp -a $BK/$(basename "$file") $file && networkctl reconfigure $IFACE"
    fi
    grep -HE '^(DHCP|IPv6AcceptRA)=' "$file" || true
    echo "正在重新配置网卡 $IFACE (SSH 可能卡几秒, 不要关窗口)..."
    networkctl reconfigure "$IFACE" 2>/dev/null \
        || systemctl restart systemd-networkd \
        || { echo "错误: systemd-networkd 重新配置失败" >&2; return 1; }
    [ "$created" -eq 1 ] && echo "提示: 若地址仍不出现, 可能是已有更高优先级的 .network 文件在管理这块网卡"
    return 0
}

apply_ifupdown() {
    local files="/etc/network/interfaces" f existing="" method="" target=""
    for f in /etc/network/interfaces.d/*; do
        [ -f "$f" ] && files="$files $f"
    done
    for f in $files; do
        if grep -Eq "^iface[[:space:]]+$IFACE[[:space:]]+inet6[[:space:]]+" "$f"; then
            existing="$f"
            break
        fi
    done

    backup_dir /etc/network network || { echo "错误: 备份失败" >&2; return 1; }

    if [ -n "$existing" ]; then
        method=$(awk -v i="$IFACE" '$1 == "iface" && $2 == i && $3 == "inet6" {print $4; exit}' "$existing")
        echo "现有 IPv6 配置: $existing (iface $IFACE inet6 $method)"
        case "$method" in
            dhcp) echo "已经是 DHCPv6, 直接重新拉起" ;;
            auto)
                sed -i -E "s/^(iface[[:space:]]+$IFACE[[:space:]]+inet6[[:space:]]+)auto/\1dhcp/" "$existing"
                echo "已把 inet6 auto 改为 inet6 dhcp (甲骨文靠 DHCPv6 发地址)"
                ;;
            *)
                echo "错误: 现有 inet6 配置是 $method, 脚本不自动改静态配置" >&2
                echo "请手动检查 $existing, 或把该段改成 iface $IFACE inet6 dhcp" >&2
                return 1
                ;;
        esac
        ROLLBACK_MSG="cp -a $BK/$(basename "$existing") $existing (interfaces.d 里的文件在备份的 interfaces.d/ 下)"
    else
        if grep -Eq '^[[:space:]]*source[[:space:]]+/etc/network/interfaces\.d/' /etc/network/interfaces; then
            mkdir -p /etc/network/interfaces.d
            target="/etc/network/interfaces.d/99-oci-ipv6"
            cat > "$target" <<EOF
auto $IFACE
iface $IFACE inet6 dhcp
    accept_ra 1
EOF
            ROLLBACK_MSG="rm $target"
        else
            target="/etc/network/interfaces"
            cat >> "$target" <<EOF

auto $IFACE
iface $IFACE inet6 dhcp
    accept_ra 1
EOF
            ROLLBACK_MSG="cp -a $BK/interfaces /etc/network/interfaces"
        fi
        echo "已写入 IPv6 DHCP 配置: $target"
    fi

    echo "正在拉起网卡 $IFACE 的 IPv6..."
    if ! ifup "$IFACE"; then
        if command -v dhclient >/dev/null 2>&1; then
            echo "ifup 失败, 改用 dhclient -6 直接申请"
            dhclient -6 -v "$IFACE" || true
        elif command -v dhcpcd >/dev/null 2>&1; then
            dhcpcd -6 "$IFACE" || true
        else
            echo "没找到 DHCPv6 客户端 (dhclient/dhcpcd)"
            if confirm "现在 apt-get 安装 isc-dhcp-client?"; then
                apt-get update && apt-get install -y isc-dhcp-client && ifup "$IFACE"
            else
                echo "已跳过安装, 配置已写入, 装好 DHCPv6 客户端后重启即可生效"
            fi
        fi
    fi
    return 0
}

apply_nm() {
    local con old
    con=$(nmcli -g GENERAL.CONNECTION device show "$IFACE" 2>/dev/null)
    if [ -z "$con" ] || [ "$con" = "--" ]; then
        echo "错误: NetworkManager 没有管理网卡 $IFACE 的连接" >&2
        return 1
    fi
    old=$(nmcli -g ipv6.method connection show "$con" 2>/dev/null)
    BK="/root/nm-connection-backup-$(date +%Y%m%d-%H%M%S).txt"
    nmcli connection show "$con" > "$BK" 2>/dev/null && chmod 600 "$BK"
    echo "连接: $con (原 ipv6.method=$old), 备份在: $BK (不要删)"
    ROLLBACK_MSG="nmcli connection modify \"$con\" ipv6.method ${old:-auto} && nmcli connection up \"$con\""
    nmcli connection modify "$con" ipv6.method auto || return 1
    echo "正在重新激活连接 (SSH 可能卡几秒, 不要关窗口)..."
    nmcli connection up "$con" || return 1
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
BACKEND=$(detect_backend)
echo "系统: $OS_NAME"
echo "网卡: $IFACE"
echo "网络管理方式: $BACKEND"
echo "当前 IPv6:"
ip -6 addr show dev "$IFACE" 2>/dev/null | grep -E 'inet6' || echo "  (无)"

# 已有公网 IPv6: 不改配置, 只验证出站 (Debian 无 netplan 也能走到这里)
ADDR=$(global_addr)
if [ "$FORCE" -eq 0 ] && [ -n "$ADDR" ]; then
    echo
    if egress_ok; then
        echo "✅ IPv6 已经正常: $ADDR"
        [ -n "$CURL_OUT" ] && echo "   出站验证通过 (curl -6 返回 $CURL_OUT), 不需要修复"
        exit 0
    else
        echo "✅ 系统内已有公网 IPv6: $ADDR"
        echo "⚠️  但出站不通 (curl -6 无返回), 系统配置不用改, 是甲骨文控制台缺 IPv6 路由"
        echo
        print_console_steps
        exit 0
    fi
fi

if [ "$DRY_RUN" -eq 1 ]; then
    echo
    echo "[dry-run] 将要执行, 不会修改任何东西:"
    case "$BACKEND" in
        netplan)
            echo "  1. 备份 /etc/netplan 到 /root/netplan-backup-<时间>"
            echo "  2. 写入 /etc/netplan/99-oci-ipv6.yaml (dhcp6: true, accept-ra: true)"
            echo "  3. netplan generate && netplan apply"
            ;;
        systemd-networkd)
            echo "  1. 备份 /etc/systemd/network 到 /root/systemd-network-backup-<时间>"
            echo "  2. 修改匹配 $IFACE 的 .network 文件: DHCP=yes, IPv6AcceptRA=yes"
            echo "     (没有匹配文件则新建 /etc/systemd/network/10-oci-ipv6.network)"
            echo "  3. networkctl reconfigure $IFACE"
            ;;
        ifupdown)
            echo "  1. 备份 /etc/network 到 /root/network-backup-<时间>"
            echo "  2. 添加 iface $IFACE inet6 dhcp 配置"
            echo "  3. ifup $IFACE"
            ;;
        networkmanager)
            echo "  1. 备份当前连接配置到 /root/nm-connection-backup-<时间>.txt"
            echo "  2. nmcli 设置 ipv6.method=auto 并重新激活连接"
            ;;
        *)
            echo "  未探测到支持的网络管理方式, 正式运行会报错并打印排查命令"
            ;;
    esac
    echo "  之后等待 DHCPv6 发下公网 IPv6, 并用 curl -6 验证出站"
    exit 0
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "错误: 请用 root 运行这个脚本" >&2
    exit 1
fi

if [ "$BACKEND" = "unknown" ]; then
    echo "错误: 没探测到支持的网络管理方式 (netplan/systemd-networkd/ifupdown/NetworkManager)" >&2
    echo "排查命令:" >&2
    echo "  systemctl is-active systemd-networkd networking NetworkManager" >&2
    echo "  ls -l /etc/netplan/ /etc/systemd/network/ /etc/network/ 2>/dev/null" >&2
    exit 1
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

confirm "确认用 $BACKEND 给网卡 $IFACE 开启 DHCPv6 并应用?" \
    || { echo "已取消"; exit 1; }

case "$BACKEND" in
    netplan) apply_netplan ;;
    systemd-networkd) apply_networkd ;;
    ifupdown) apply_ifupdown ;;
    networkmanager) apply_nm ;;
esac
[ $? -eq 0 ] || { echo "修复未完成, 备份在: ${BK:-无}" >&2; exit 1; }

# 等 DHCPv6 发地址, 最多约 30 秒
ADDR=""
i=0
while [ "$i" -lt 15 ]; do
    ADDR=$(global_addr)
    [ -n "$ADDR" ] && break
    sleep 2
    i=$((i + 1))
done

echo
ip -6 addr show dev "$IFACE" scope global
ip -6 route

echo
if [ -n "$ADDR" ] && egress_ok; then
    echo "✅ IPv6 完全正常: $ADDR"
    [ -n "$CURL_OUT" ] && echo "   出站验证通过 (curl -6 返回 $CURL_OUT), 控制台路由也不用再加了"
elif [ -n "$ADDR" ]; then
    echo "✅ 系统内已拿到公网 IPv6: $ADDR"
    echo "⚠️  但出站还不通 (curl -6 无返回), 这是甲骨文控制台缺 IPv6 路由"
    echo
    print_console_steps
else
    echo "❌ 30 秒内没拿到公网 IPv6 地址 (只有 fe80:: 或没有地址)"
    echo "   先确认甲骨文控制台里这台实例的 VNIC 已分配 IPv6 地址,"
    echo "   且 Subnet 有 IPv6 前缀; 然后重启一次机器再看, DHCPv6 有时要重启才发"
    echo "   排查命令: networkctl status $IFACE --no-pager"
fi

echo
[ -n "$ROLLBACK_MSG" ] && echo "回滚方法: $ROLLBACK_MSG"
[ -n "$BK" ] && echo "备份: $BK (不要删)"

[ -n "$ADDR" ]
