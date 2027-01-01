#!/usr/bin/env bash
# PixelOS 17 QPR2 源码同步进度查看 / 启停脚本
#
# 用法:
#   ./sync-progress.sh              查看一次进度（同步未运行时会自动启动/续传）
#   ./sync-progress.sh watch [N]    每 N 秒（默认 10）刷新显示，Ctrl-C 退出
#   ./sync-progress.sh status       只看一次状态，不启动
#   ./sync-progress.sh start        只启动同步（后台），不等待
#   ./sync-progress.sh stop         停止同步
#
# 日志: /mnt/pixelOS/sync.log
# 说明: 已配置 git insteadOf 把 android.googlesource.com 改写到清华 TUNA 镜像；
#       REPO_SKIP_SELF_UPDATE=1 跳过 repo 自更新（gerrit.googlesource.com 不通）。

set -u

ROOT=/mnt/pixelOS
REPO_MAIN="$ROOT/.repo/repo/main.py"
LOG="$ROOT/sync.log"
JOBS="${JOBS:-8}"
AOSP_MIRROR="https://mirrors.tuna.tsinghua.edu.cn/git/AOSP/"
export PATH="$HOME/.local/bin:$PATH"
export REPO_SKIP_SELF_UPDATE=1

# 确保 AOSP 走清华镜像
if ! git config --global --get-regexp '^url\..*\.insteadof$' 2>/dev/null | grep -q 'android.googlesource.com'; then
    git config --global url."$AOSP_MIRROR".insteadOf "https://android.googlesource.com/"
fi

sync_pids() {
    pgrep -f "^/usr/bin/python3 $ROOT/.repo/repo/main\.py" 2>/dev/null
}

start_sync() {
    if [ -n "$(sync_pids)" ]; then
        return 0
    fi
    if ! command -v repo >/dev/null 2>&1; then
        echo "!! 找不到 repo 命令（检查 ~/.local/bin）" >&2
        return 1
    fi
    ( cd "$ROOT" && setsid nohup repo sync -c -j"$JOBS" --force-sync --no-clone-bundle --no-tags >>"$LOG" 2>&1 & )
    sleep 2
}

human_bytes() { awk -v b="$1" 'BEGIN{ if (b>=1073741824) printf "%.1fG", b/1073741824; else if (b>=1048576) printf "%.0fM", b/1048576; else printf "%.0fK", b/1024 }'; }

show() {
    local pids total fetched pct filled empty bar elapsed used avail logtail errs conn
    pids=$(sync_pids)

    total=$(cat "$ROOT/.repo/expected_projects" 2>/dev/null)
    if [ -z "$total" ] || [ "$total" -eq 0 ] 2>/dev/null; then total=$(python3 - "$ROOT" <<'PYEOF' 2>/dev/null
import re, sys, os
root = sys.argv[1]
md = os.path.join(root, ".repo", "manifests")
paths = set()
def scan(f):
    try:
        t = open(f, encoding="utf-8", errors="ignore").read()
    except OSError:
        return
    for m in re.finditer(r"<project\s+([^>]*?)/?>", t):
        a = m.group(1)
        p = re.search(r'path="([^"]+)"', a)
        if p:
            paths.add(p.group(1))
for f in ["default.xml", "snippets/lineage.xml", "snippets/pixelos.xml"]:
    scan(os.path.join(md, f))
removed = set()
try:
    t = open(os.path.join(md, "snippets/remove.xml"), encoding="utf-8", errors="ignore").read()
    for m in re.finditer(r"<remove-project\s+([^>]*?)/?>", t):
        a = m.group(1)
        for k in ("path", "name"):
            x = re.search(k + r'="([^"]+)"', a)
            if x:
                removed.add((k, x.group(1)))
except OSError:
    pass
# map name->path for removal by name
if removed:
    try:
        t = open(os.path.join(md, "default.xml"), encoding="utf-8", errors="ignore").read()
        for m in re.finditer(r"<project\s+([^>]*?)/?>", t):
            a = m.group(1)
            p = re.search(r'path="([^"]+)"', a)
            n = re.search(r'name="([^"]+)"', a)
            if p and n and ("name", n.group(1)) in removed:
                paths.discard(p.group(1))
    except OSError:
        pass
for k, v in removed:
    if k == "path":
        paths.discard(v)
print(len(paths) if paths else "")
PYEOF
)
    fi
    [ -z "$total" ] || [ "$total" -eq 0 ] 2>/dev/null && total=1235
    fetched=$(find "$ROOT/.repo/projects" -name '*.git' -type d 2>/dev/null | wc -l | tr -d ' ')
    checked=$(python3 - "$ROOT" <<'PYEOF' 2>/dev/null
import os, sys
root = sys.argv[1]
pd = os.path.join(root, ".repo", "projects")
n = 0
for dp, dns, _ in os.walk(pd):
    for d in dns:
        if d.endswith(".git"):
            rel = os.path.relpath(os.path.join(dp, d), pd)[:-4]
            if os.path.exists(os.path.join(root, rel, ".git")):
                n += 1
print(n)
PYEOF
)
    [ -z "$checked" ] && checked=0
    pct=$(( checked * 100 / total ))
    filled=$(( pct * 24 / 100 ))
    bar=""
    for ((i = 0; i < filled; i++)); do bar+="█"; done
    for ((i = filled; i < 24; i++)); do bar+="░"; done

    used=$(df -B1 --output=used /mnt | tail -1 | tr -d ' ')
    avail=$(df -B1 --output=avail /mnt | tail -1 | tr -d ' ')
    conn=$(ss -tnp 2>/dev/null | grep -c 'git-remote' || true)
    errs=$(grep -iE 'error|fatal|失败|无法访问|timeout' "$LOG" 2>/dev/null | grep -vcE 'BrokenPipe|resource_tracker|leaked' || true); errs=${errs:-0}
    [ -z "$errs" ] && errs=0

    echo "════════ PixelOS 17 QPR2 同步进度  $(date '+%H:%M:%S') ════════"
    if [ -n "$pids" ]; then
        for p in $pids; do
            elapsed=$(ps -o etime= -p "$p" 2>/dev/null | tr -d ' ')
            echo "  状态: ▶ 运行中   (PID $p, 已运行 ${elapsed:-?})"
        done
    else
        if [ "$fetched" -ge $(( total - 5 )) ]; then
            echo "  状态: ✅ 已完成（没有同步进程，项目已全部拉取）"
        else
            echo "  状态: ⏸ 未运行   （上次中断；运行本脚本会自动继续）"
        fi
    fi
    echo "  进度: [$bar]  检出 $checked / $total（已拉取 $fetched / $total）"
    echo "  磁盘: /mnt 已用 $(human_bytes "$used") / 剩余 $(human_bytes "$avail")（总 $(human_bytes "$(( used + avail ))")）"
    echo "  网络: ${conn} 个 git 连接活跃"
    if [ "$errs" != "0" ]; then
        echo "  日志: $errs 条 error/失败记录（日志: $LOG）"
        grep -iE 'error|fatal|失败|无法访问|timeout' "$LOG" 2>/dev/null | grep -vE 'BrokenPipe|resource_tracker|leaked' | tail -2 | sed 's/^/        /' | cut -c1-140
    else
        echo "  日志: 无错误（日志: $LOG）"
    fi
    logtail=$(tail -n 3 "$LOG" 2>/dev/null | grep -v '^$' | cut -c1-120)
    if [ -n "$logtail" ]; then
        echo "  最近输出:"
        echo "$logtail" | sed 's/^/        /'
    fi
    echo "──────────────────────────────────────────────"
    echo "  命令: $0 watch    持续刷新 | $0 stop  停止 | tail -f $LOG  看日志"
}

cmd=${1:-auto}
case "$cmd" in
    auto)
        if [ -z "$(sync_pids)" ]; then
            done_n=$(python3 - "$ROOT" <<'PYEOF' 2>/dev/null
import os, sys
root = sys.argv[1]
pd = os.path.join(root, ".repo", "projects")
n = tot = 0
for dp, dns, _ in os.walk(pd):
    for d in dns:
        if d.endswith(".git"):
            tot += 1
            rel = os.path.relpath(os.path.join(dp, d), pd)[:-4]
            if os.path.exists(os.path.join(root, rel, ".git")):
                n += 1
print(n, tot)
PYEOF
)
            set -- $done_n
            c=${1:-0}; t=${2:-0}
            if [ -f "$ROOT/.sync.done" ] || { [ "$t" -gt 0 ] && [ "$c" -ge $(( t - 2 )) ]; }; then
                touch "$ROOT/.sync.done"
            else
                echo "▶ 同步未运行，正在启动 repo sync ..."
                start_sync
            fi
        fi
        show
        ;;
    status)
        show
        ;;
    watch)
        interval=${2:-10}
        if [ -z "$(sync_pids)" ] && [ ! -f "$ROOT/.sync.done" ]; then
            echo "▶ 同步未运行，正在启动 repo sync ..."
            start_sync
            sleep 3
        fi
        trap 'echo; exit 0' INT TERM
        while true; do
            clear 2>/dev/null || printf '\033[2J\033[H'
            show
            sleep "$interval"
        done
        ;;
    start)
        if [ -n "$(sync_pids)" ]; then
            echo "已在运行。"
        else
            start_sync
            echo "已启动，日志: $LOG"
        fi
        ;;
    stop)
        pids=$(sync_pids)
        if [ -z "$pids" ]; then
            echo "没有在运行。"
        else
            echo "正在停止: $pids"
            for p in $pids; do kill -TERM -- -"$p" 2>/dev/null; kill -TERM "$p" 2>/dev/null; done
            sleep 2
            for p in $(sync_pids); do kill -9 -- -"$p" 2>/dev/null; kill -9 "$p" 2>/dev/null; done
            echo "已停止。"
        fi
        ;;
    -h|--help|help)
        sed -n '2,16p' "$0"
        ;;
    *)
        echo "未知命令: $cmd（参见 $0 --help）" >&2
        exit 1
        ;;
esac
