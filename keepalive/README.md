# 甲骨文保活 (CPU / 内存)

Oracle Always Free 实例在 7 天内 CPU 95 分位、网络、内存三项利用率都低于 20% 时会被判定闲置并可能回收。本项目用两个 Docker 容器把 CPU 和内存稳定保持在闲置线以上。

- `cpu-keepalive`: 每核一个进程按占空比忙等, 总 CPU 在 `CPU_MIN_PERCENT`-`CPU_MAX_PERCENT` (默认 23-45%) 之间随机游走波动, 每 45-90 秒换一个目标
- `mem-keepalive`: 以 1% 总内存为一块逐步增减, 常驻内存 在 `MEM_MIN_PERCENT`-`MEM_MAX_PERCENT` (默认 23-38%) 之间波动, 目标每 3-6 分钟随机游走一次

两个脚本都在容器启动时按机器实际核数 / 总内存计算, 实例升配重启后自动适配新规格, 不用改配置。容器 `restart: unless-stopped`, 机器重启自动拉起。

## 安装

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/keepalive/install-keepalive.sh)
```

自定义百分比 (闲置线是 20%, 建议至少留 5 个点余量):

```bash
CPU_MIN_PERCENT=25 CPU_MAX_PERCENT=50 MEM_MIN_PERCENT=25 MEM_MAX_PERCENT=40 bash <(curl -fsSL https://raw.githubusercontent.com/Q303835/vps-tools/refs/heads/main/keepalive/install-keepalive.sh)
```

脚本自动探测 Docker / Compose, Debian/Ubuntu 无 Docker 时用 apt 安装; 已有配置会先备份到 `/opt/stacks/keepalive/backup-<时间>/`。

## 查看占用

```bash
docker stats --no-stream cpu-keepalive mem-keepalive
free -m
```

注意 `docker stats` 的 CPU% 是单核口径: 2 核机器显示 60% = 整机 30%。

## 调整 / 卸载

改 `/opt/stacks/keepalive/.env` 里的百分比后 `docker compose up -d` 即可。

```bash
cd /opt/stacks/keepalive && docker compose down
```
