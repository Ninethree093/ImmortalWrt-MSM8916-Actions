#!/bin/sh
# 把 config/base.config 与机型增量拼成一份完整 .config
#
# 用法:
#   scripts/build-config.sh <机型> [输出文件]     不给输出文件则打到 stdout
#
# 原理: kconfig 按出现顺序处理赋值，后出现的覆盖先出现的，
#       所以「base 在前、机型 delta 在后」就等价于一份完整的机型配置。
#       2026-12 改造前后做了符号级等价验证：13 个机型逐符号比较全部一致。
set -eu

DEV="${1:-}"
if [ -z "$DEV" ]; then
	echo "用法: $0 <机型> [输出文件]" >&2
	echo "可用机型:" >&2
	for f in "$(dirname "$0")"/../config/devices/*.config; do
		[ -e "$f" ] || continue
		printf '  - %s\n' "$(basename "$f" .config)" >&2
	done
	exit 1
fi

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BASE="$ROOT/config/base.config"
DELTA="$ROOT/config/devices/$DEV.config"

if [ ! -f "$BASE" ]; then
	echo "错误: 缺少 $BASE" >&2
	exit 1
fi
if [ ! -f "$DELTA" ]; then
	echo "错误: 没有机型「$DEV」的增量文件 $DELTA" >&2
	echo "可用机型:" >&2
	for f in "$ROOT"/config/devices/*.config; do
		[ -e "$f" ] || continue
		printf '  - %s\n' "$(basename "$f" .config)" >&2
	done
	exit 1
fi

if [ $# -ge 2 ] && [ "$2" != "-" ]; then
	cat "$BASE" "$DELTA" > "$2"
	echo "已生成 $2（$DEV）" >&2
else
	cat "$BASE" "$DELTA"
fi
