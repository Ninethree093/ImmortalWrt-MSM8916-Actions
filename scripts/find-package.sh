#!/bin/sh
# 把包名解析成 OpenWrt 的编译目标目录。
#
# 背景：OpenWrt 只支持按「目录」编译，即 make package/<相对目录>/compile。
# 而 kmod-* 大多是通过 $(eval $(call KernelPackage,...)) 定义的，没有独立目录，
# 全部挂在 package/kernel/linux 下，所以解析失败时按这个规则兜底。
#
# 用法: find-package.sh <openwrt 目录> <包名>
# 输出: 相对 openwrt 的目录，如 package/feeds/packages/luci-app-foo
# 返回: 0 找到；1 没找到
set -u

TOP="${1:-}"
PKG="${2:-}"
[ -n "$TOP" ] && [ -n "$PKG" ] || { echo "用法: $0 <openwrt目录> <包名>" >&2; exit 1; }
[ -d "$TOP" ] || { echo "错误: 目录不存在 $TOP" >&2; exit 1; }

cd "$TOP" || exit 1

# 1) 常规包：Makefile 里有 "define Package/<包名>"
MK=$(grep -rl --include=Makefile -E "^define[[:space:]]+Package/${PKG}[[:space:]]*$" package 2>/dev/null | head -1)
if [ -n "$MK" ]; then
	dirname "$MK"
	exit 0
fi

# 2) kmod：优先在 mac80211 里找（WiFi 驱动），其余都在 kernel/linux
if [ "${PKG#kmod-}" != "$PKG" ]; then
	if grep -rqs --include=Makefile -E "(KernelPackage/|Package/)${PKG}[[:space:],)]" package/kernel/mac80211 2>/dev/null; then
		echo "package/kernel/mac80211"
		exit 0
	fi
	if grep -rqs --include='*.mk' -E "(KernelPackage/|Package/)${PKG}[[:space:],)]" package/kernel/linux 2>/dev/null \
	   || grep -rqs --include=Makefile -E "(KernelPackage/|Package/)${PKG}[[:space:],)]" package/kernel/linux 2>/dev/null; then
		echo "package/kernel/linux"
		exit 0
	fi
	# 兜底：kmod 一律可以经由 kernel/linux 全量构建
	echo "package/kernel/linux" >&2
	echo "package/kernel/linux"
	exit 0
fi

# 3) 没找到，给出近似建议
echo "未找到包「$PKG」。近似匹配：" >&2
grep -rhs --include=Makefile --include='*.mk' -oE "(define[[:space:]]+Package/|KernelPackage,)[A-Za-z0-9_.+-]+" package 2>/dev/null \
	| sed -E 's/.*[\/,]//' | sort -u | grep -i -- "$(echo "$PKG" | cut -c1-6)" | head -10 | sed 's/^/  - /' >&2
exit 1
