### 安装和卸载 Dante SOCKS5 代理服务器
```
curl -sL -o install_socks5.sh "https://gist.githubusercontent.com/Q303835/0f55e768d21d11a34f40a3d5ccd4c493/raw/9f4655f1d8f578cd8f20943da652621723816752/install_socks5.sh" && chmod +x install_socks5.sh && sudo ./install_socks5.sh && rm -f install_socks5.sh
```
```
curl -sL -o install_socks5.sh "https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/install_socks5.sh" && chmod +x install_socks5.sh && sudo ./install_socks5.sh && rm -f install_socks5.sh
```

### 安装dockge
```
bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/install_dockge.sh)

```
### 安装SSH防护fail2ban
```
bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/install_fail2ban.sh)
```
### 修改主机名
```
bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/VPSbash/refs/heads/main/set-name.sh)
```
### 修改主机名 推荐
```
bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/re_vps-hostname.sh)
```

### SSH_仅密钥登录
```
bash <(curl -Ls https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/ssh/setup_ssh-only-Pubkey.sh)
```
### SSH_密码+密钥登录
```
bash <(curl -Ls https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/ssh/setup_ssh-password.sh)
```

### 青龙面板
```
bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/qinglong/install-qinglong-debian.sh)
```

### 安装GO
```
bash <(curl -Ls https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/install_go.sh)
```

### 甲骨文云获取IPv6
先运行脚本获取IPv6地址，再到甲骨文控制台 Subnet 的 Route Table 添加 `::/0` → Internet Gateway
```
bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/fix-oracle-ipv6.sh)
```

### 安装Tailscale组网
先在 Tailscale 后台 Access controls 加 `"tagOwners": { "tag:vps": ["autogroup:admin"] }`，再到 Settings → Keys 生成授权密钥（Reusable 开、Ephemeral 关、Pre-approved 开、Tags 填 `tag:vps`），然后在每台 VPS 上以 root 运行，粘贴密钥并给机器起名（如 `oracle-tokyo-arm`）。默认不接管服务器 DNS、不动路由和现有 SSH；已加入的机器重跑不会改动。
```
bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/install_tailscale.sh)
```
卸载回滚：
```
bash -s -- --uninstall < <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/install_tailscale.sh)
```
