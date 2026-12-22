#!/bin/bash
# ============================================================
# fail2ban 一键安装 + 防 SSH 爆破配置
# 规则：15 分钟内错 8 次，封 720 天（只封 sshd）
#   findtime = 15m, maxretry = 8, bantime = 720d
#
# 适用：Debian / Ubuntu（apt）、Oracle Linux / RHEL / Alma /
#       Rocky / CentOS（dnf/yum，需 EPEL）
# 用法：每台 VPS 上以 root 跑一次
#   chmod +x install_fail2ban.sh
#   ./install_fail2ban.sh
#   想把自己的出口 IP 加白名单（防自己输错密码被封 720 天）：
#   ./install_fail2ban.sh 1.2.3.4
#   多个 IP 用逗号隔开：./install_fail2ban.sh 1.2.3.4,5.6.7.8
#
# 注意：720 天很长，自己输错 8 次密码也会被封 720 天，
# 解封要走控制台/VNC：fail2ban-client set sshd unbanip <你的IP>
# ============================================================
set -e

BANTIME="720d"
FINDTIME="15m"
MAXRETRY="8"
MY_IP="${1:-}"

if [ "$(id -u)" -ne 0 ]; then
  echo "请用 root 跑这个脚本"
  exit 1
fi

# ---- 1. 顺手修掉之前那个 WARNING：本机主机名解析不到 ----
# fail2ban 启动时想解析 Oracle-chuncheon-ARM 这类主机名，
# /etc/hosts 里没有就会一直报
#   WARNING Unable to find a corresponding IP address for <主机名>
HOSTNAME_NOW="$(hostname)"
if ! grep -q "[[:space:]]${HOSTNAME_NOW}$" /etc/hosts 2>/dev/null; then
  echo "127.0.0.1 ${HOSTNAME_NOW}" >> /etc/hosts
  echo "已在 /etc/hosts 补主机名：${HOSTNAME_NOW}"
fi

# ---- 2. 安装 fail2ban ----
if command -v apt-get >/dev/null 2>&1; then
  echo "检测到 Debian/Ubuntu，用 apt 安装..."
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y fail2ban
elif command -v dnf >/dev/null 2>&1; then
  echo "检测到 RHEL 系，用 dnf 安装..."
  # Oracle Linux 9 / RHEL 9 的 fail2ban 在 EPEL 里
  dnf install -y oracle-epel-release-el9 2>/dev/null \
    || dnf install -y epel-release 2>/dev/null \
    || true
  dnf install -y fail2ban
elif command -v yum >/dev/null 2>&1; then
  echo "检测到 RHEL 系（yum），用 yum 安装..."
  yum install -y epel-release 2>/dev/null || true
  yum install -y fail2ban
else
  echo "没找到 apt-get / dnf / yum，不知道这是什么系统，退出"
  exit 1
fi

# ---- 3. 选封禁动作：有 nft 就用 nftables，没有就用 iptables ----
if command -v nft >/dev/null 2>&1; then
  BANACTION="nftables"
else
  BANACTION="iptables-multiport"
fi
echo "封禁动作：${BANACTION}"

# ---- 4. 写配置（只改 jail.local，不动系统自带的 jail.conf） ----
if [ -f /etc/fail2ban/jail.local ]; then
  cp -a /etc/fail2ban/jail.local "/etc/fail2ban/jail.local.bak.$(date +%Y%m%d%H%M%S)"
  echo "已备份旧 jail.local"
fi

IGNOREIP="127.0.0.1/8 ::1"
if [ -n "$MY_IP" ]; then
  IGNOREIP="${IGNOREIP} ${MY_IP//,/ }"
  echo "白名单 IP：${MY_IP}"
fi

cat > /etc/fail2ban/jail.local <<EOF
[DEFAULT]
# 本机 + 白名单 IP 永不封
ignoreip = ${IGNOREIP}
# 15 分钟内错 8 次就封
findtime = ${FINDTIME}
maxretry = ${MAXRETRY}
# 封 720 天
bantime = ${BANTIME}
banaction = ${BANACTION}

[sshd]
enabled = true
port = ssh
logpath = %(sshd_log)s
EOF

# ---- 5. 启动并验证 ----
systemctl enable --now fail2ban
systemctl restart fail2ban
sleep 2
systemctl is-active fail2ban
echo "---- 当前规则（sshd） ----"
fail2ban-client get sshd bantime
fail2ban-client get sshd findtime
fail2ban-client get sshd maxretry
fail2ban-client status sshd
echo "安装完成：15 分钟内错 8 次，封 720 天"
