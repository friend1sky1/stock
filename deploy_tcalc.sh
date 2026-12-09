#!/usr/bin/env bash
# 做T计算器（t-calc）唯一允许的部署方式
# 为什么要有这个脚本：2026-12-08 因为手工拼部署目录漏了 functions/，
# 把 /cloud 转发函数一起删了，整站登录/同步瘫痪。手工重建目录必错，故固化。
#
# 用法：./deploy_tcalc.sh            # 部署 + 全套验收
#       ./deploy_tcalc.sh --check    # 只验收（不部署）
#
# 任何一步不过 → 非零退出，明确告诉你哪一步坏了。
set -uo pipefail

REPO="friend1sky1/stock"
PROJECT="t-calc"
BRANCH="main"
SITE="https://t.ai-zhihui.cn"
SECRETS="/root/.openclaw/workspace/.secrets/cloudflare_pages.env"
STATIC_FILES=(index.html overview.html recover.html clear.html stock_names.js supabase.min.js \
              manifest.webmanifest sw.js favicon.ico \
              icons/icon-192.png icons/icon-512.png icons/icon-maskable-512.png icons/apple-touch-icon-180.png)
FUNC_PATH="functions/cloud/[[path]].js"
FUNC_API="repos/$REPO/contents/functions/cloud/%5B%5Bpath%5D%5D.js?ref=$BRANCH"

fail() { echo "❌ $*" >&2; exit 1; }
ok()   { echo "✅ $*"; }

CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

STAGE=$(mktemp -d /tmp/tcalc-deploy.XXXXXX)
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT
mkdir -p "$STAGE/icons" "$STAGE/functions/cloud"

# ── 1. 从 GitHub main 拉「全套」：6 个静态文件 + functions/
echo "── 拉取线上正式文件 ──"
for f in "${STATIC_FILES[@]}"; do
  gh api "repos/$REPO/contents/$f?ref=$BRANCH" --jq '.content' | base64 -d > "$STAGE/$f" \
    || fail "拉取失败：$f"
  [ -s "$STAGE/$f" ] || fail "$f 是空文件"
done
gh api "$FUNC_API" --jq '.content' | base64 -d > "$STAGE/$FUNC_PATH" || fail "拉取失败：$FUNC_PATH"
[ -s "$STAGE/$FUNC_PATH" ] || fail "$FUNC_PATH 是空文件"

# ── 2. 前置校验：函数必须真的在里面（不是占位、不是 404 页面）
grep -q "UPSTREAM" "$STAGE/$FUNC_PATH" || fail "$FUNC_PATH 内容异常（找不到 UPSTREAM），可能拉到了错误页面"
grep -q "<!DOCTYPE html>" "$STAGE/$FUNC_PATH" && fail "$FUNC_PATH 里是 HTML，说明拉错了"
# PWA 三件套必须真的在（manifest / sw / 图标），否则手机上装不了
grep -q '"display": "standalone"' "$STAGE/manifest.webmanifest" || fail "manifest 缺 standalone，手机装不成 App"
grep -q "caches.open" "$STAGE/sw.js" || fail "sw.js 内容异常（找不到 caches.open）"
# favicon.ico 必须是真图标，不能是 HTML（Pages 的 SPA 兜底会把 /favicon.ico 返回 index.html）
head -c 4 "$STAGE/favicon.ico" | grep -q "<" && fail "favicon.ico 是 HTML，说明拉错了（SPA 兜底页面）"
for ic in icons/icon-192.png icons/icon-512.png icons/icon-maskable-512.png icons/apple-touch-icon-180.png; do
  [ -s "$STAGE/$ic" ] || fail "图标缺失：$ic"
done
ok "待部署：${#STATIC_FILES[@]} 个静态文件 + $FUNC_PATH（$(wc -c < "$STAGE/$FUNC_PATH") 字节）"

# 公开密钥（网页里本来就有，用于验收读表）
APKEY=$(grep -o "sb_publishable_[A-Za-z0-9_=-]*" "$STAGE/index.html" | head -1)
[ -n "$APKEY" ] || fail "index.html 里没找到公开密钥，无法做验收"

# ── 3. 部署
if [ "$CHECK_ONLY" -eq 0 ]; then
  echo "── 部署 ──"
  # shellcheck disable=SC1090
  set -a; source "$SECRETS"; set +a
  export WRANGLER_SEND_METRICS=false
  export NODE_OPTIONS="--dns-result-order=ipv4first --network-family-autoselection-attempt-timeout=5000"
  OUT=$(cd "$STAGE" && timeout 300 wrangler pages deploy . --project-name="$PROJECT" --branch="$BRANCH" 2>&1)
  RC=$?
  echo "$OUT" | tail -4
  [ $RC -eq 0 ] || fail "wrangler 部署失败（rc=$RC）"
  # 关键断言：日志里必须出现 Functions bundle，没有就等于 functions/ 没打进去
  echo "$OUT" | grep -q "Uploading Functions bundle" \
    || fail "部署日志里没有「Uploading Functions bundle」→ functions/ 没打进去，云通道会被删掉"
  ok "部署完成，Functions bundle 已上传"
  sleep 8
fi

# ── 4. 线上验收：逐文件 md5 + 云通道健康 + 数据库权限
echo "── 线上验收 ──"
for f in "${STATIC_FILES[@]}"; do
  okd=0
  safe=$(echo "$f" | tr '/' '_')
  for i in 1 2 3 4 5; do
    curl -sL --max-time 20 "$SITE/$f" -o "$STAGE/live_$safe" || true
    if [ -s "$STAGE/live_$safe" ] && cmp -s "$STAGE/$f" "$STAGE/live_$safe"; then okd=1; break; fi
    sleep 4
  done
  [ $okd -eq 1 ] || fail "线上 $f 与仓库不一致（不是同一个副本）"
  ok "$f 线上=仓库（md5 $(md5sum "$STAGE/$f" | cut -d' ' -f1)）"
done

# /cloud 必须由函数应答：裸 GET 应返回函数 JSON，而不是网页
# 刚部署完 Functions 有 10~30 秒传播延迟，重试 6 次再判死
BODY=""
for i in 1 2 3 4 5 6; do
  BODY=$(curl -s --max-time 20 "$SITE/cloud" | head -c 80)
  echo "$BODY" | grep -q "requested path is invalid" && break
  echo "   …/cloud 尚未生效，等待 8 秒（第 $i 次）"
  BODY=""; sleep 8
done
echo "$BODY" | grep -q "requested path is invalid" \
  || fail "/cloud 没被函数接管（返回的是「$BODY」）→ 云端通道异常"
ok "/cloud 由 Functions 应答"

CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$SITE/cloud/auth/v1/health" -H "apikey: $APKEY")
[ "$CODE" = "200" ] || fail "/cloud/auth/v1/health 返回 $CODE（应为 200）→ 上游数据库不通"
ok "/cloud → 数据库健康 200"

# PWA 资源必须可访问（手机上才能安装）
for f in manifest.webmanifest sw.js icons/icon-192.png icons/icon-512.png; do
  CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$SITE/$f")
  [ "$CODE" = "200" ] || fail "$f 线上返回 $CODE（应为 200）→ 手机装不了 App"
done
ok "PWA 资源齐全（manifest / sw.js / 图标 均 200）"

ANON=$(curl -s --max-time 20 "$SITE/cloud/rest/v1/user_profiles?select=user_id&limit=3" -H "apikey: $APKEY")
[ "$ANON" = "[]" ] || fail "匿名读 user_profiles 返回「$ANON」（应为 []）→ 行级权限可能被放开"
ok "匿名读用户表 = []（RLS 正常）"

echo
ok "全部通过。部署与验收结束。"
