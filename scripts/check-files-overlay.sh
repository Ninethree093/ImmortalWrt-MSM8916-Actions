#!/bin/sh
# 校验 files-8916 覆盖层的内部一致性。
#
# 起因：99-modem-setup 里写的是 /etc/init.d/auto-apn，实际文件叫 auto_apn，
#       enable 静默失败（uci-defaults 没有 set -e），导致自动 APN 开机从不启动，
#       而且是刷完机、插卡上不了网才发现。
#
# 检查的不变量：
#   1. 覆盖层里每个 init.d 脚本，都必须被某个 uci-defaults 脚本启用一次
#      —— 反过来说，写了 init 脚本却没人 enable，就是上面那种 bug
#   2. 引用了 /etc/init.d/<名字> 就必须真有这个文件
#   3. 会被执行的脚本必须有 shebang（可执行位只告警）
#
# 确实不想开机启用的服务，在任意 uci-defaults 里写一行注释标记：
#   # no-autoenable: <脚本名>
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OV="$ROOT/scripts/files-8916"
[ -d "$OV" ] || { echo "::error::找不到 $OV" >&2; exit 2; }

UCI_DIR="$OV/etc/uci-defaults"
INIT_DIR="$OV/etc/init.d"

# 所有 uci-defaults 的非注释内容，拼成一段用于匹配
BODY=$(for u in "$UCI_DIR"/*; do [ -f "$u" ] && sed 's/#.*//' "$u"; done 2>/dev/null)
# 允许显式跳过的服务名
SKIP=$(for u in "$UCI_DIR"/*; do [ -f "$u" ] && grep -oE 'no-autoenable:[[:space:]]*[A-Za-z0-9_.-]+' "$u" | sed 's/.*:[[:space:]]*//'; done 2>/dev/null)

fail=0

# 1. 每个 init.d 脚本都得有人 enable
for f in "$INIT_DIR"/*; do
	[ -f "$f" ] || continue
	name=$(basename "$f")
	case " $(echo $SKIP) " in *" $name "*) echo "  [SKIP] $name（标记为不自动启用）"; continue ;; esac
	# 按整词匹配：出现 $name 或其去扩展名形式都算
	if printf '%s\n' "$BODY" | grep -qE "(^|[^A-Za-z0-9_.-])${name}([^A-Za-z0-9_.-]|$)"; then
		echo "  [OK]   init.d/$name 已被 uci-defaults 启用"
	else
		echo "  [FAIL] init.d/$name 没有被任何 uci-defaults 脚本启用（开机不会运行）"
		echo "::error::files-8916/etc/init.d/$name 没有任何 uci-defaults 去 enable 它；若确实不需要开机启用，加注释 '# no-autoenable: $name'"
		fail=$((fail + 1))
	fi
done

# 2. 字面量引用的 init 脚本必须存在
for u in "$UCI_DIR"/*; do
	[ -f "$u" ] || continue
	for r in $(sed 's/#.*//' "$u" | grep -oE '/etc/init\.d/[A-Za-z0-9_.-]+' | sort -u); do
		name=$(basename "$r")
		[ -f "$INIT_DIR/$name" ] && continue
		# 允许变量拼接导致的误报：只报字面量
		echo "  [FAIL] $(basename "$u") 字面引用了 $r，但文件不存在"
		echo "::error::$(basename "$u") 引用的 $r 不存在（下划线/中划线必须完全一致）"
		fail=$((fail + 1))
	done
done

# 3. shebang 与可执行位
#    init.d / hotplug.d 会被直接执行，必须有执行位；
#    uci-defaults 由 /etc/init.d/boot 以「. 文件名」方式 source 执行，不需要执行位。
for f in "$INIT_DIR"/* "$UCI_DIR"/* "$OV"/etc/hotplug.d/*/*; do
	[ -f "$f" ] || continue
	rel=${f#"$ROOT"/}
	if ! head -c 2 "$f" | grep -q '#!'; then
		echo "  [FAIL] $rel 缺少 shebang"
		echo "::error::$rel 缺少 shebang"
		fail=$((fail + 1))
		continue
	fi
	case "$rel" in
	*/uci-defaults/*) continue ;;
	esac
	[ -x "$f" ] || {
		echo "  [WARN] $rel 没有可执行位"
		echo "::warning::$rel 没有可执行位，覆盖进固件后可能无法运行"
	}
done

if [ "$fail" -gt 0 ]; then
	echo "::error::files-8916 校验失败：$fail 项"
	exit 1
fi
echo "files-8916 校验通过"
exit 0
