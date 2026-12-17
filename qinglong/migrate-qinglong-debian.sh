#!/usr/bin/env bash
# 把现有青龙容器从 Alpine 镜像迁移到 whyour/qinglong:debian（滚动标签，自动最新版）
# 支持两种部署方式，自动探测、确认后才动手：
#   A. docker compose 部署：只改 compose 里青龙服务的 image 行，重建容器
#   B. docker run 部署（如 kejilion 面板创建）：读现有容器配置（挂载/端口/
#      重启策略/hostname/环境变量），生成等价 compose.yaml 转为 compose 管理，
#      再换 Debian 镜像；失败自动用原 docker run 命令回滚
# 迁移前完整备份 data，失败恢复旧容器。
set -uo pipefail

CONTAINER="${1:-qinglong}"
NEW_IMAGE="whyour/qinglong:debian"

die() { echo "❌ $*" >&2; exit 1; }

command -v docker  >/dev/null || die "宿主机没有 docker 命令"
command -v python3 >/dev/null || die "宿主机没有 python3，无法安全处理配置，先装 python3 再跑"
docker compose version >/dev/null 2>&1 || die "docker compose 不可用（需要 Compose v2）"

docker inspect "$CONTAINER" >/dev/null 2>&1 || {
  echo "找不到容器 $CONTAINER，当前带 qinglong 的容器有："
  docker ps -a --format '{{.Names}}\t{{.Image}}\t{{.Status}}' | grep -i qinglong || true
  die "用正确容器名重跑：bash $0 <容器名>"
}

OLD_IMAGE="$(docker inspect "$CONTAINER" --format '{{.Config.Image}}')"
WORKDIR="$(docker inspect "$CONTAINER" --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}')"
SERVICE="$(docker inspect "$CONTAINER" --format '{{index .Config.Labels "com.docker.compose.service"}}')"
CONFIG_CSV="$(docker inspect "$CONTAINER" --format '{{index .Config.Labels "com.docker.compose.project.config_files"}}')"
DATA_SRC="$(docker inspect "$CONTAINER" --format '{{range .Mounts}}{{if eq .Destination "/ql/data"}}{{.Source}}{{end}}{{end}}')"

[ -n "$DATA_SRC" ] && [ -d "$DATA_SRC" ] \
  || die "没找到 /ql/data 的宿主机挂载目录，停下来确认，别直接换镜像，数据会丢"
[ "$OLD_IMAGE" != "$NEW_IMAGE" ] || die "已经是 $NEW_IMAGE 了，不用迁"

if [ -n "$WORKDIR" ] && [ -n "$SERVICE" ] && [ -n "$CONFIG_CSV" ]; then
  MODE="compose"
  IFS=',' read -ra CONFIG_FILES <<< "$CONFIG_CSV"
  for f in "${CONFIG_FILES[@]}"; do [ -f "$f" ] || die "compose 文件不存在：$f"; done
else
  MODE="run"
  SERVICE="web"
  # compose 文件放在 data 目录的父目录，如 /home/docker/qinglong/compose.yaml
  WORKDIR="$(dirname "$DATA_SRC")"
  CONFIG_FILES=("$WORKDIR/compose.yaml")
fi

echo "探测结果："
echo "  容器       : $CONTAINER"
echo "  部署方式   : $([ "$MODE" = compose ] && echo 'docker compose' || echo 'docker run（将转为 compose 管理）')"
echo "  当前镜像   : $OLD_IMAGE"
echo "  新镜像     : $NEW_IMAGE"
echo "  compose 目录: $WORKDIR"
echo "  compose 文件: ${CONFIG_FILES[*]}"
echo "  服务名     : $SERVICE"
echo "  data 挂载  : $DATA_SRC -> /ql/data"
echo
read -r -p "确认迁移上面这台青龙？输入 y 开始迁移，其他任意键取消: " ans
[ "$ans" = "y" ] || die "已取消，未做任何改动"

echo "==> 先拉新镜像（旧容器继续跑，不停机）"
docker pull "$NEW_IMAGE" || die "拉镜像失败，旧容器未动"

TS="$(date +%Y%m%d-%H%M%S)"
BACKUP="$WORKDIR/qinglong-backup-before-debian-$TS"
case "$BACKUP" in "$DATA_SRC"/*) BACKUP="/root/qinglong-backup-before-debian-$TS";; esac
mkdir -p "$BACKUP" && chmod 700 "$BACKUP"
echo "$OLD_IMAGE" > "$BACKUP/old-image.txt"
docker inspect "$CONTAINER" > "$BACKUP/container-inspect.json"
if [ "$MODE" = compose ]; then
  for f in "${CONFIG_FILES[@]}"; do cp -a "$f" "$BACKUP/$(basename "$f").bak"; done
  [ -f "$WORKDIR/.env" ] && cp -a "$WORKDIR/.env" "$BACKUP/.env.bak"
elif [ -f "${CONFIG_FILES[0]}" ]; then
  cp -a "${CONFIG_FILES[0]}" "$BACKUP/compose.yaml.bak"
fi
echo "备份目录: $BACKUP"

COMPOSE=(docker compose)
for f in "${CONFIG_FILES[@]}"; do COMPOSE+=(-f "$f"); done
cd "$WORKDIR" || die "进不了 $WORKDIR"

restore_compose() {
  if [ "$MODE" = compose ]; then
    for f in "${CONFIG_FILES[@]}"; do cp -a "$BACKUP/$(basename "$f").bak" "$f"; done
  elif [ -f "$BACKUP/compose.yaml.bak" ]; then
    cp -a "$BACKUP/compose.yaml.bak" "${CONFIG_FILES[0]}"
  else
    rm -f "${CONFIG_FILES[0]}"
  fi
}

# ---------- docker run 模式：先生成等价 compose + 回滚命令，校验通过才动旧容器 ----------
if [ "$MODE" = run ]; then
  echo "==> 根据现有容器配置生成 compose.yaml 和回滚命令"
  python3 - "$BACKUP/container-inspect.json" "$NEW_IMAGE" "$CONTAINER" \
      "$BACKUP/compose.yaml.new" "$BACKUP/rollback-run.sh" <<'PY' || die "生成 compose 失败，旧容器未动，把 $BACKUP/container-inspect.json 发我"
import json, shlex, sys
inspect_file, new_image, container, compose_out, rollback_out = sys.argv[1:6]
c = json.load(open(inspect_file))[0]
cfg, host = c.get("Config", {}), c.get("HostConfig", {})

# 镜像自带的环境变量不写进 compose，避免把旧镜像的默认值钉死；用户自己设的保留
IMAGE_ENV = {"PATH","HOME","LANG","LC_ALL","SHELL","QL_DIR","QL_BRANCH","PNPM_HOME",
  "PYTHON_HOME","PYTHONUSERBASE","PIP_CACHE_DIR","PYTHONPATH","NODE_PATH",
  "NODE_VERSION","YARN_VERSION","PYTHON_VERSION","PYTHON_PIP_VERSION",
  "PYTHON_SETUPTOOLS_VERSION","PYTHON_GET_PIP_URL","PYTHON_GET_PIP_SHA256","GPG_KEY"}
env = [e for e in cfg.get("Env") or [] if e.split("=",1)[0] not in IMAGE_ENV]

ports = []
for cport, binds in (host.get("PortBindings") or {}).items():
    num, _, proto = cport.partition("/")
    for b in binds or []:
        hp, hip = b.get("HostPort",""), b.get("HostIp","")
        if not hp: continue
        p = f"{hip}:{hp}:{num}" if hip else f"{hp}:{num}"
        if proto and proto != "tcp": p += f"/{proto}"
        ports.append(p)

volumes = []
for m in c.get("Mounts") or []:
    src = m.get("Name") if m.get("Type") == "volume" and m.get("Name") else m.get("Source")
    if not src or not m.get("Destination"): continue
    v = f"{src}:{m['Destination']}"
    if not m.get("RW", True): v += ":ro"
    volumes.append(v)
if not any(v.endswith(":/ql/data") or v.endswith(":/ql/data:ro") for v in volumes):
    print("挂载里没有 /ql/data，停"); sys.exit(1)

restart = (host.get("RestartPolicy") or {}).get("Name") or "unless-stopped"
if restart == "on-failure":
    n = (host.get("RestartPolicy") or {}).get("MaximumRetryCount") or 0
    restart = f"on-failure:{n}" if n else "on-failure"
hostname = cfg.get("Hostname") or container
user = cfg.get("User") or ""
privileged = bool(host.get("Privileged"))
cap_add = host.get("CapAdd") or []
networks = list((c.get("NetworkSettings", {}).get("Networks") or {}).keys())
custom_nets = [n for n in networks if n not in ("bridge","host","none")]
if len(custom_nets) > 1:
    print(f"容器连了多个自定义网络 {custom_nets}，脚本不自动处理"); sys.exit(1)
network_mode = host.get("NetworkMode") or ""
labels = {k:v for k,v in (cfg.get("Labels") or {}).items()
          if not k.startswith(("com.docker.","org.opencontainers.","maintainer"))}

def q(s): return json.dumps(str(s), ensure_ascii=False)
lines = ["services:", "  web:", f"    image: {new_image}",
         f"    container_name: {container}", f"    hostname: {hostname}",
         f"    restart: {restart}"]
if user: lines.append(f"    user: {q(user)}")
if privileged: lines.append("    privileged: true")
if cap_add:
    lines.append("    cap_add:")
    lines += [f"      - {x}" for x in cap_add]
if network_mode in ("host","none"):
    lines.append(f"    network_mode: {network_mode}")
elif custom_nets:
    lines += ["    networks:", f"      - {custom_nets[0]}"]
if ports and network_mode != "host":
    lines.append("    ports:")
    lines += [f"      - {q(p)}" for p in ports]
lines.append("    volumes:")
lines += [f"      - {q(v)}" for v in volumes]
if env:
    lines.append("    environment:")
    lines += [f"      - {q(e)}" for e in env]
if labels:
    lines.append("    labels:")
    lines += [f"      - {q(k+'='+v)}" for k,v in labels.items()]
if custom_nets:
    lines += ["networks:", f"  {custom_nets[0]}:", "    external: true"]
open(compose_out,"w",encoding="utf-8").write("\n".join(lines)+"\n")

# 回滚命令：用旧镜像和原配置 docker run 回来
cmd = ["docker","run","-d","--name",container,"--hostname",hostname,
       "--restart",restart]
if user: cmd += ["--user",user]
if privileged: cmd.append("--privileged")
for x in cap_add: cmd += ["--cap-add",x]
if network_mode in ("host","none"): cmd += ["--network",network_mode]
elif custom_nets: cmd += ["--network",custom_nets[0]]
if network_mode != "host":
    for p in ports: cmd += ["-p",p]
for v in volumes: cmd += ["-v",v]
for e in env: cmd += ["-e",e]
cmd.append(cfg.get("Image") or "")
open(rollback_out,"w",encoding="utf-8").write(
  "#!/usr/bin/env bash\n# 回滚：删掉新容器后用旧镜像和原配置重建\n"
  f"docker rm -f {shlex.quote(container)} 2>/dev/null || true\n"
  + " ".join(shlex.quote(x) for x in cmd) + "\n")
print("已生成 compose（新镜像）和 rollback-run.sh（旧镜像原配置）")
print(f"  端口: {ports or '无'}  挂载: {volumes}  环境变量: {env or '无'}")
PY
  docker compose -f "$BACKUP/compose.yaml.new" config -q \
    || die "生成的 compose 校验不过，旧容器未动，把 $BACKUP/compose.yaml.new 发我"
  echo "生成的 compose 校验通过："
  cat "$BACKUP/compose.yaml.new"
fi

# ---------- 停容器、备份 data ----------
echo "==> 停容器，打包整个 data 目录"
if [ "$MODE" = compose ]; then
  "${COMPOSE[@]}" stop "$SERVICE" || die "停容器失败，未改任何配置"
else
  docker stop "$CONTAINER" >/dev/null || die "停容器失败，未改任何配置"
fi
if ! tar -czf "$BACKUP/data.tar.gz" -C "$(dirname "$DATA_SRC")" "$(basename "$DATA_SRC")" \
   || ! tar -tzf "$BACKUP/data.tar.gz" >/dev/null; then
  if [ "$MODE" = compose ]; then "${COMPOSE[@]}" start "$SERVICE"; else docker start "$CONTAINER" >/dev/null; fi
  die "data 备份失败或校验不过，已把旧容器拉起来，未迁移"
fi
ls -lh "$BACKUP/data.tar.gz"

# ---------- 换镜像 ----------
if [ "$MODE" = compose ]; then
  echo "==> 改 compose 里的镜像为 $NEW_IMAGE（只改 $SERVICE 服务的 image 行）"
  if ! python3 - "$SERVICE" "$NEW_IMAGE" "${CONFIG_FILES[@]}" <<'PY'
import re, sys
service, new_image, files = sys.argv[1], sys.argv[2], sys.argv[3:]
# image 行：允许引号、行尾注释、CRLF
IMG = re.compile(r"^(\s+)image:\s*['\"]?([^\s'\"]+)['\"]?\s*(#.*)?\r?\n?$")

def replace(path, lines, idxs):
    for i in idxs:
        m = IMG.match(lines[i])
        old = m.group(2)
        if "$" in old:
            print(f"image 用了变量 {old}，不自动改"); sys.exit(2)
        lines[i] = f"{m.group(1)}image: {new_image}\n"
        print(f"已改 {path} 第{i+1}行: {old} -> {new_image}")
    open(path, "w", encoding="utf-8", newline="").writelines(lines)
    sys.exit(0)

for path in files:
    lines = open(path, encoding="utf-8").read().splitlines(keepends=True)
    # 第一遍：只在目标服务块内找 image 行
    in_services = in_service = False
    svc_indent = None
    for i, line in enumerate(lines):
        if re.match(r"^services:\s*(#.*)?\r?\n?$", line):
            in_services = True; continue
        if in_services and re.match(r"^\S", line):
            in_services = in_service = False
        if not in_services:
            continue
        m = re.match(r"^(\s+)" + re.escape(service) + r":\s*(#.*)?\r?\n?$", line)
        if m:
            in_service, svc_indent = True, len(m.group(1)); continue
        if in_service:
            m2 = re.match(r"^(\s+)\S", line)
            if m2 and len(m2.group(1)) <= svc_indent:
                in_service = False; continue
            if IMG.match(line):
                replace(path, lines, [i])
    # 第二遍兜底：镜像写在 YAML 锚点(x-xxx)里时服务块内没有 image 行，
    # 全文件找含 qinglong 的 image 行，值全部相同才改，避免误改别的服务
    hits = [i for i, line in enumerate(lines)
            if IMG.match(line) and "qinglong" in IMG.match(line).group(2)]
    if hits and len({IMG.match(lines[i]).group(2) for i in hits}) == 1:
        print("服务块内没找到 image 行，改用全文件唯一的青龙镜像行（可能是锚点写法）")
        replace(path, lines, hits)
    # 还是没找到：只打印 image/build 相关行帮排查，不打印 env 等可能含密钥的行
    print(f"{path} 里没找到可改的青龙 image 行，相关行如下：")
    for i, line in enumerate(lines):
        if re.search(r"^\s*(image|build):", line):
            print(f"  第{i+1}行: {line.rstrip()[:120]}")
sys.exit(1)
PY
  then
    restore_compose
    "${COMPOSE[@]}" start "$SERVICE"
    die "改 compose 失败，已恢复原文件并拉起旧容器"
  fi
  if ! "${COMPOSE[@]}" config -q; then
    restore_compose
    "${COMPOSE[@]}" up -d "$SERVICE"
    die "新 compose 校验不过，已恢复原文件并拉起旧容器"
  fi
else
  echo "==> 删旧容器，放入生成的 compose.yaml（data 目录不动）"
  docker rm "$CONTAINER" >/dev/null || { docker start "$CONTAINER" >/dev/null; die "删旧容器失败，已拉起旧容器，未迁移"; }
  cp -a "$BACKUP/compose.yaml.new" "${CONFIG_FILES[0]}"
fi

echo "==> 用 Debian 镜像重建容器（data 卷不变）"
if ! "${COMPOSE[@]}" up -d "$SERVICE"; then
  echo "❌ 新容器起不来，尝试自动回滚"
  if [ "$MODE" = run ]; then
    "${COMPOSE[@]}" down 2>/dev/null || true
    restore_compose
    if bash "$BACKUP/rollback-run.sh"; then
      die "已回滚到旧镜像原配置，面板应恢复；备份在 $BACKUP，把上面报错发我"
    fi
    die "自动回滚也失败，手动执行 bash $BACKUP/rollback-run.sh；备份在 $BACKUP"
  fi
  echo "看日志： ${COMPOSE[*]} logs --tail 100 $SERVICE"
  echo "回滚办法见脚本最后输出的说明，备份在 $BACKUP"
  exit 1
fi

for i in $(seq 1 30); do
  [ "$(docker inspect "$CONTAINER" --format '{{.State.Running}}' 2>/dev/null)" = "true" ] && break
  sleep 2
done
sleep 5
docker ps --filter "name=^/${CONTAINER}$" --format '{{.Names}}\t{{.Image}}\t{{.Status}}'
echo "--- 容器内环境 ---"
docker exec "$CONTAINER" sh -c 'grep PRETTY_NAME /etc/os-release; python3 --version; node --version' \
  || die "容器没正常起来，看日志： ${COMPOSE[*]} logs --tail 100 $SERVICE"

echo "==> 装 Chromium + ChromeDriver + 中文字体（Debian 包名）"
if docker exec "$CONTAINER" sh -c 'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y chromium chromium-driver fonts-wqy-zenhei'; then
  docker exec "$CONTAINER" sh -c 'chromium --version; chromedriver --version'
else
  echo "⚠️ Chromium 安装失败，面板本身不受影响，稍后手动装："
  echo "   docker exec -it $CONTAINER bash -c 'apt-get update && apt-get install -y chromium chromium-driver fonts-wqy-zenhei'"
fi

# 写进 extra.sh，容器以后重建时自动装回（只追加一次，旧文件先备份）
EXTRA="$DATA_SRC/config/extra.sh"
mkdir -p "$(dirname "$EXTRA")"
[ -f "$EXTRA" ] && cp -a "$EXTRA" "$BACKUP/extra.sh.bak"
if [ -f "$EXTRA" ] && grep -q '^apk ' "$EXTRA"; then
  echo "⚠️ $EXTRA 里有旧的 apk 命令，Debian 里跑不了，去面板配置管理里删掉那几行"
fi
if ! grep -qs 'qinglong-debian-chromium' "$EXTRA"; then
  cat >> "$EXTRA" <<'EOS'

# qinglong-debian-chromium: 重建容器后自动装回 Chromium + 驱动 + 中文字体
if ! command -v chromium >/dev/null 2>&1 || ! command -v chromedriver >/dev/null 2>&1 || ! fc-list :lang=zh 2>/dev/null | grep -q .; then
  apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y chromium chromium-driver fonts-wqy-zenhei
fi
EOS
  echo "已把 Chromium 自动安装写进 $EXTRA"
fi

cat <<EOF

✅ 迁移完成。接下来手动做三件事：
1. 打开面板确认能登录、任务和环境变量都在。
2. 依赖管理里把原有 Python / Node 依赖逐个重装（Alpine 编译的在 Debian 可能失效）。
   Linux 页别再加 chromium-chromedriver / font-wqy-zenhei，那是 Alpine 包名，
   Debian 里叫 chromium-driver / fonts-wqy-zenhei，脚本已经装好了。
3. 有浏览器脚本的话确认 Chromium 路径是 /usr/bin/chromium（Debian），
   不再是 /usr/lib/chromium/chromium，然后手动跑一次验证。

备份在: $BACKUP（data.tar.gz + 旧镜像名 + 容器 inspect，确认稳定前别删）
EOF
if [ "$MODE" = run ]; then
  cat <<EOF
这台原来是 docker run 部署，现已转为 compose 管理，compose 文件: ${CONFIG_FILES[0]}
以后升级/重建: cd $WORKDIR && docker compose up -d
回滚到旧镜像原配置: bash $BACKUP/rollback-run.sh（会删新容器、用旧镜像重建，data 不动；
  如需连 data 一起恢复，先停容器把当前 data 改名保留，再解压 $BACKUP/data.tar.gz）
EOF
else
  cat <<EOF
回滚办法: 把 $BACKUP 里的 compose 备份拷回原位，停容器后把当前 data 目录改名保留，
  解压 data.tar.gz 恢复原 data，再 docker compose up -d $SERVICE。
EOF
fi
