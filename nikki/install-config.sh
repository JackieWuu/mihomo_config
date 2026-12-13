#!/bin/sh
# ============================================================
# nikki/install-config.sh — 一键获取 Nikki 配置并启动
#
# 用法（路由器上以 root 执行）：
#   wget -O /tmp/nikki-install-config.sh <本文件地址>
#   ash /tmp/nikki-install-config.sh
#
# 非交互：
#   ash /tmp/nikki-install-config.sh --fake --sub-url 'https://...'
#   ash /tmp/nikki-install-config.sh --real --sub-url 'https://...'
#
# 自检（只下载、注入订阅、mihomo -t；不写 profile、不改 UCI、不重启）：
#   NIKKI_CONFIG_TEST=1 sh /tmp/nikki-install-config.sh --fake
# ============================================================

set -u

FAKE_FILE="nikki-Fake-IP-v11.yaml"
REAL_FILE="nikki-Real-IP-v11.yaml"

# 有序下载源列表（空白分隔的 base URL）：公共镜像优先，gh-proxy.org 末位兜底。
# 可用环境变量 NIKKI_CONFIG_SOURCES 覆盖（用于断源演练/注入本地源），默认行为不变。
DEFAULT_SOURCES="https://cdn.jsdelivr.net/gh/JackieWuu/mihomo_config@main/nikki https://gcore.jsdelivr.net/gh/JackieWuu/mihomo_config@main/nikki https://fastly.jsdelivr.net/gh/JackieWuu/mihomo_config@main/nikki https://raw.githubusercontent.com/JackieWuu/mihomo_config/main/nikki https://gh-proxy.org/https://raw.githubusercontent.com/JackieWuu/mihomo_config/main/nikki"
SOURCES="${NIKKI_CONFIG_SOURCES:-$DEFAULT_SOURCES}"

PROFILES_DIR="${NIKKI_PROFILES_DIR:-/etc/nikki/profiles}"
RUN_DIR="${NIKKI_RUN_DIR:-/etc/nikki/run}"
MIHOMO_BIN="${MIHOMO_BIN:-/usr/bin/mihomo}"
YQ_BIN="${YQ_BIN:-yq}"
TEST_MODE="${NIKKI_CONFIG_TEST:-0}"

VARIANT=""
SUB_URL=""
ANSWER=""

say() { printf '%s\n' "$*"; }
warn() { printf '⚠️  %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 2; }

usage() {
	cat <<'EOF'
用法: ash install-config.sh [--fake|--real] [--sub-url URL]

  --fake          使用 Fake-IP 配置（默认）
  --real          使用 Real-IP 配置
  --sub-url URL   机场订阅链接；省略则交互输入，回车可跳过
  --help          显示本帮助

环境变量:
  NIKKI_CONFIG_TEST=1  自检模式：只下载、注入、mihomo -t，不改 Nikki
  NIKKI_CONFIG_SOURCES    覆盖下载源列表（空白分隔的 base URL；默认 公共镜像优先、gh-proxy 兜底）
  NIKKI_PROFILES_DIR      覆盖 Nikki profiles 目录
  NIKKI_RUN_DIR           覆盖 Nikki 运行目录
  MIHOMO_BIN              覆盖 mihomo 二进制路径
  YQ_BIN                  覆盖 yq 命令
EOF
}

ask() {
	prompt="$1"
	if [ -t 0 ]; then
		printf '%s' "$prompt"
		IFS= read -r ANSWER || return 1
	else
		printf '%s' "$prompt" > /dev/tty 2>/dev/null || return 1
		IFS= read -r ANSWER < /dev/tty || return 1
	fi
	return 0
}

choose_variant() {
	say "请选择配置文件："
	say "  1) Fake-IP（默认，适合大多数场景）"
	say "  2) Real-IP（需要真实解析结果的场景）"
	ask "请输入 1 或 2 [1]: " || die "无法读取输入；请先把脚本下载到本地再执行 ash"
	case "${ANSWER:-1}" in
		1) VARIANT="fake" ;;
		2) VARIANT="real" ;;
		*) die "无效选择：${ANSWER}" ;;
	esac
}

choose_subscription() {
	if [ -n "$SUB_URL" ]; then
		return 0
	fi
	ask "请输入机场订阅链接（回车跳过，稍后可在 Nikki 编辑器中补）：" || die "无法读取输入"
	SUB_URL="$ANSWER"
}

validate_subscription() {
	case "$SUB_URL" in
		"") ;;
		http://*|https://*) ;;
		*) die "订阅链接必须以 http:// 或 https:// 开头" ;;
	esac
}

download_config() {
	file="$1"
	out="$2"
	# $SOURCES 是空白分隔的源列表，故意不加引号以按空白分词逐个迭代。
	# shellcheck disable=SC2086
	for base in $SOURCES; do
		url="$base/$file"
		say "尝试源：$base"
		if ! wget -T 30 -O "$out" "$url" >/dev/null 2>&1; then
			warn "下载失败，回退下一个源：$base"
			rm -f "$out"
			continue
		fi
		if [ ! -s "$out" ]; then
			warn "下载内容为空，回退下一个源：$base"
			rm -f "$out"
			continue
		fi
		if ! grep -q 'proxy-providers:' "$out" || ! grep -q "$file" "$out"; then
			warn "下载内容结构不符（缺 proxy-providers 或文件名），回退下一个源：$base"
			rm -f "$out"
			continue
		fi
		say "下载成功：$file（源 $base）"
		return 0
	done
	warn "所有配置源均失败：$file"
	return 1
}

inject_subscription() {
	file="$1"
	if [ -n "$SUB_URL" ]; then
		say "写入订阅链接 ..."
		SUB_URL="$SUB_URL" "$YQ_BIN" -i '.proxy-providers.sub-1.url = strenv(SUB_URL)' "$file" \
			|| die "写入订阅链接失败（yq 执行失败）"
	else
		warn "已跳过订阅：配置会正常启动，但没有任何代理节点"
		warn "之后请在 Nikki 配置编辑器里填写 proxy-providers.sub-1.url，或重新运行本脚本"
	fi
}

validate_config() {
	file="$1"
	say "执行 mihomo -t 校验 ..."
	if "$MIHOMO_BIN" -t -d "$RUN_DIR" -f "$file" >/tmp/nikki-config-test.log 2>&1; then
		say "配置校验通过"
		return 0
	fi
	warn "配置校验失败，最后几行日志："
	tail -12 /tmp/nikki-config-test.log >&2 || true
	return 1
}

save_old_uci() {
	OLD_ENABLED="$(uci -q get nikki.config.enabled || true)"
	OLD_PROFILE="$(uci -q get nikki.config.profile || true)"
	OLD_CORE_ONLY="$(uci -q get nikki.config.core_only || true)"
}

restore_old_uci() {
	if [ -n "${OLD_PROFILE:-}" ]; then
		uci set nikki.config.profile="$OLD_PROFILE"
	else
		uci -q delete nikki.config.profile || true
	fi
	if [ -n "${OLD_ENABLED:-}" ]; then
		uci set nikki.config.enabled="$OLD_ENABLED"
	else
		uci -q delete nikki.config.enabled || true
	fi
	if [ -n "${OLD_CORE_ONLY:-}" ]; then
		uci set nikki.config.core_only="$OLD_CORE_ONLY"
	else
		uci -q delete nikki.config.core_only || true
	fi
	uci commit nikki
}

wait_nikki() {
	i=0
	while [ "$i" -lt 20 ]; do
		st=$(/etc/init.d/nikki status 2>&1 | head -1)
		case "$st" in
			*running*)
				if "$MIHOMO_BIN" -t -d "$RUN_DIR" >/tmp/nikki-config-runtime-test.log 2>&1; then
					return 0
				fi
				;;
		esac
		sleep 1
		i=$((i + 1))
	done
	return 1
}

cleanup_on_exit() {
	# shellcheck disable=SC2317
	[ -n "${TMP_DIR:-}" ] && rm -rf "$TMP_DIR"
}

# ---------- arguments ----------
while [ "$#" -gt 0 ]; do
	case "$1" in
		--fake)
			[ -z "$VARIANT" ] || die "--fake 与 --real 只能二选一"
			VARIANT="fake"
			shift
			;;
		--real)
			[ -z "$VARIANT" ] || die "--fake 与 --real 只能二选一"
			VARIANT="real"
			shift
			;;
		--sub-url)
			[ "$#" -ge 2 ] || die "--sub-url 需要一个链接参数"
			SUB_URL="$2"
			shift 2
			;;
		--help|-h)
			usage
			exit 0
			;;
		*)
			die "未知参数：$1（--help 查看用法）"
			;;
	esac
done

[ -n "$VARIANT" ] || choose_variant
choose_subscription
validate_subscription

if [ "$TEST_MODE" != "1" ]; then
	[ "$(id -u)" = "0" ] || die "请以 root 身份运行（需要写 Nikki 配置并重启服务）"
	[ -x /etc/init.d/nikki ] || die "未找到 /etc/init.d/nikki，请先安装 Nikki"
	command -v uci >/dev/null 2>&1 || die "未找到 uci"
else
	say "== TEST MODE：只下载、注入订阅、mihomo -t，不改 Nikki =="
fi

command -v wget >/dev/null 2>&1 || die "未找到 wget"
[ -x "$MIHOMO_BIN" ] || MIHOMO_BIN="$(command -v mihomo || true)"
[ -n "$MIHOMO_BIN" ] || die "未找到 mihomo 核心"
command -v "$YQ_BIN" >/dev/null 2>&1 || die "未找到 yq"

if [ "$VARIANT" = "fake" ]; then
	CONFIG_FILE="$FAKE_FILE"
else
	CONFIG_FILE="$REAL_FILE"
fi

TMP_DIR="$(mktemp -d /tmp/nikki-config.XXXXXX)" || die "mktemp 失败"
trap cleanup_on_exit EXIT INT TERM
TMP_PROFILE="$TMP_DIR/$CONFIG_FILE"

download_config "$CONFIG_FILE" "$TMP_PROFILE" || die "所有配置源均下载失败"
inject_subscription "$TMP_PROFILE"
validate_config "$TMP_PROFILE" || die "配置校验失败，未改动 Nikki"

if [ "$TEST_MODE" = "1" ]; then
	say "TEST OK：$CONFIG_FILE 下载、订阅注入与 mihomo -t 全部通过（未安装到 Nikki）"
	exit 0
fi

save_old_uci
DEST="$PROFILES_DIR/$CONFIG_FILE"
BACKUP=""

if [ -f "$DEST" ]; then
	BACKUP="$DEST.bak-$(date +%Y%m%d%H%M%S)"
	cp -p "$DEST" "$BACKUP" || die "备份现有 profile 失败"
	say "已备份现有 profile：$BACKUP"
fi

mkdir -p "$PROFILES_DIR" || die "无法创建 profiles 目录"
cp "$TMP_PROFILE" "$DEST.tmp.$$" || die "写入 profile 失败"
mv "$DEST.tmp.$$" "$DEST" || die "替换 profile 失败"
chmod 644 "$DEST"

uci set nikki.config.enabled=1
uci set nikki.config.profile="file:$CONFIG_FILE"
uci set nikki.config.core_only=1
uci commit nikki
/etc/init.d/nikki enable >/dev/null 2>&1 || true

say "重启 Nikki ..."
/etc/init.d/nikki restart >/tmp/nikki-install-config-restart.log 2>&1 || true

if wait_nikki; then
	say "完成：$CONFIG_FILE 已安装并启动"
	say "profile=file:$CONFIG_FILE  core_only=1  enabled=1"
	[ -n "$BACKUP" ] && say "旧版本备份：$BACKUP"
	exit 0
fi

warn "Nikki 启动失败，准备恢复原配置"
tail -20 /var/log/nikki/app.log 2>/dev/null || true
tail -20 /var/log/nikki/core.log 2>/dev/null || true

if [ -n "$BACKUP" ] && [ -f "$BACKUP" ]; then
	cp -p "$BACKUP" "$DEST"
else
	rm -f "$DEST"
fi
restore_old_uci
/etc/init.d/nikki restart >/tmp/nikki-install-config-rollback.log 2>&1 || true

if wait_nikki; then
	say "已恢复原配置并重启 Nikki"
else
	warn "原配置也未能启动；请检查 /var/log/nikki/app.log 与 core.log"
fi
exit 1
