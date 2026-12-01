#!/bin/sh
# 规避上游 rust 包的一个坑：它会去下载「预编译 LLVM」，而那份产物经常不存在。
#
# 现象（2026-12-01 的 #33 构建就是这么死的）：
#   downloading https://ci-artifacts.rust-lang.org/rustc-builds/<commit>/rust-dev-1.96.0-x86_64-unknown-linux-gnu.tar.xz
#   curl: (22) The requested URL returned error: 404
#   ERROR: failed to download llvm from ci
#   Bootstrap failed while executing `--ci false ... dist build-manifest rustc rust-std cargo ...`
#   ERROR: package/feeds/packages/rust [host] failed to build.
#
# 根因在 feeds/packages/lang/rust/Makefile 里写死的这一行：
#   --set=llvm.download-ci-llvm=true
# rustc 的 bootstrap 会按 PKG_VERSION 对应的 commit 去 ci-artifacts.rust-lang.org 取
# 预编译 LLVM。稳定版发布用的 commit 通常没有这份 CI 产物，于是必然 404。
# 关掉它并不划算——那会改用源码编译 LLVM，单这一步就要 1~3 小时。
#
# 本仓库的配置里所有 rust 相关包都是关闭的（CONFIG_PACKAGE_rust、shadowsocks-rust-*、
# rustdesk-*、dns2socks-rust、librespeed-cli-rust、python3-cryptography 全为 n），
# 这个 host 包根本用不上。所以：确认真没人要 rust，就把它的 Makefile 换成占位文件，
# 让 package/compile 在这个目录下无事可做。
#
# 一旦将来有包真的需要 rust，这里会告警并**原样保留**，让构建按上游行为走，
# 而不是静默跳过导致后面出现更难理解的错误。
#
# 用法: fix-rust-host.sh <openwrt 目录>
set -u

TOP="${1:-openwrt}"
MK="$TOP/feeds/packages/lang/rust/Makefile"
CFG="$TOP/.config"

[ -d "$TOP" ] || { echo "错误: 目录不存在 $TOP" >&2; exit 2; }
[ -f "$MK" ] || { echo "没有 feeds/packages/lang/rust，无需处理"; exit 0; }
[ -f "$CFG" ] || { echo "::error::找不到 $CFG，本脚本要在生成 .config 之后运行" >&2; exit 2; }

if grep -q 'rust-host-neutralized' "$MK" 2>/dev/null; then
	echo "rust host 已处理过，跳过"
	exit 0
fi

# 找出配置里有没有真的选中 rust 相关的东西。
#
# 只看「实际被选中的包」。必须排除 *_INCLUDE_* 这类 app 内部的子开关：
#   CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Client=y
# 在 luci-app-passwall 本体关闭时只是一行残留（kconfig 不会清掉它），
# 并不会选中任何 rust 包。真被选中时会出现独立的
#   CONFIG_PACKAGE_shadowsocks-rust-sslocal=y
# 所以查实际包符号就够了，比查 _INCLUDE_ 准。
NEED=""
for s in $(grep -oE '^CONFIG_PACKAGE_[A-Za-z0-9_.+-]+=y' "$CFG" | sed 's/^CONFIG_PACKAGE_//; s/=y$//'); do
	case "$s" in
	*_INCLUDE_*) continue ;;
	esac
	case "$s" in
	*rust*|*Rust*|python3-cryptography) NEED="$NEED $s" ;;
	esac
done
NEED=$(echo "$NEED" | sed 's/^ *//; s/  */ /g')

if [ -n "$NEED" ]; then
	echo "::warning::配置里有 rust 相关包被启用（$NEED），保留 rust host 编译不改动"
	echo "            如果这次构建在 rust 上报 'failed to download llvm from ci'，"
	echo "            说明该版本对应的 CI 产物已不存在，只能关掉这个包或等上游修。"
	exit 0
fi

echo "配置里没有任何 rust 包被启用，把 rust host 编译改成空操作"
echo "  替身文件: $MK"
cat > "$MK" <<'STUB'
# rust-host-neutralized
#
# 本文件由 scripts/fix-rust-host.sh 替换为占位文件，不是上游原始内容。
#
# 原因：上游 Makefile 写死了 --set=llvm.download-ci-llvm=true，会按 PKG_VERSION
# 对应的 commit 去 ci-artifacts.rust-lang.org 下载预编译 LLVM。稳定版的 commit
# 往往没有这份产物，结果是 curl 404 → "ERROR: failed to download llvm from ci"，
# 整个 world 构建失败。而当前配置里所有 rust 包都是关闭的，这个 host 包用不上。
#
# 要恢复上游行为：删掉本文件后重新 ./scripts/feeds update -a，或
#   git -C feeds/packages checkout -- lang/rust/Makefile
#
# 如果将来 enable 了任何 rust 包，scripts/fix-rust-host.sh 会检测到并跳过替换。

include $(TOPDIR)/rules.mk
STUB

# 确认替身确实生效（目录下不该再有 package / host 定义）
if grep -q 'HostBuild' "$MK" 2>/dev/null; then
	echo "::error::替身文件写入后仍包含 HostBuild，处理失败" >&2
	exit 1
fi
echo "✅ rust host 编译已置空；如需恢复见 $MK 文件头注释"
exit 0
