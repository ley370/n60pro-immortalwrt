#!/bin/bash
# diy-part1.sh - add third-party feeds (runs inside openwrt/ before feeds update)
#
# 2026-12-10 v1 官方版按社区版调整（用户定）：PassWall2 源删除，改加 OpenClash
# dev 源；temp-status clone 保留（社区版同做法）。
#
# OpenClash feed（vernesong/OpenClash，dev 分支）：
# - 官方 25.12 luci feed 自带 luci-app-openclash 0.48.002（2026-12-10 核），
#   社区版用 dev 分支 0.48.020（2026-12-09 核，dev commit f6d01455）。
# - feeds install 是“先装先赢”：同一包名在多个 feed 里时，先处理的 feed 胜出，
#   后面的被跳过（scripts/feeds install 逻辑：已装即 return 0，除非 core 包
#   加 -f 强制覆盖；luci-app-openclash 不是 core 包，-f 不适用）。
#   feeds.conf.default 默认顺序是 packages、luci、routing……，若把 openclash
#   追加到末尾，官方 luci 的 0.48.002 会先装、dev 的 0.48.020 被跳过。
# - 因此这里把 openclash 源插到 luci 源之前（sed 锚点 ^src-git luci ），
#   dev 0.48.020 先装先赢。grep 守卫保证幂等（跑两次不重复加）。
# - dev 浮动，不钉 commit hash（pinning a commit hash failed in B #2:
#   `git clone --branch` does not accept a 40-char hash,
#   "fatal: Remote branch <sha> not found in upstream origin"）。
# - The workflow then runs `./scripts/feeds update -a && ./scripts/feeds install -a`,
#   so this feed is picked up automatically.
# - Verified against upstream Makefile (luci-app-openclash/Makefile, dev 0.48.020):
#   PKG_NAME:=luci-app-openclash, PKGARCH:=all, DEPENDS +dnsmasq-full +bash
#   +curl +ca-bundle +ip-full +ruby +ruby-yaml +kmod-tun +unzip; the Mihomo core
#   is injected at build time by diy-part2.sh (see n60-pro.config), NOT by any
#   upstream Makefile option — there is no INCLUDE_CORE option upstream.
if ! grep -q '^src-git openclash ' feeds.conf.default; then
  sed -i '/^src-git luci /i src-git openclash https://github.com/vernesong/OpenClash.git;dev' feeds.conf.default || { echo "diy-part1: ERROR: failed to insert openclash feed before luci"; exit 1; }
fi
grep -q '^src-git openclash ' feeds.conf.default || { echo "diy-part1: ERROR: openclash feed missing in feeds.conf.default"; exit 1; }
# 门禁：openclash 源必须在 luci 源之前，否则 dev 0.48.020 会被官方 0.48.002 抢先。
if [ "$(grep -n '^src-git openclash ' feeds.conf.default | cut -d: -f1)" -gt "$(grep -n '^src-git luci ' feeds.conf.default | cut -d: -f1)" ]; then
  echo "diy-part1: ERROR: openclash feed is after luci feed (dev 0.48.020 would lose to official 0.48.002)"
  exit 1
fi
echo "diy-part1: openclash dev feed inserted before luci"

# luci-app-temp-status clone。CPU 温度显示插件，第三方包，不在官方 feeds 里
# （24.10/25.12 官方 luci 索引均无此包，2026-12-10 核）。
# gSpotx2f/luci-app-temp-status 仓库根目录即包目录（Makefile 在根目录）。
# clone 失败或 Makefile 缺失即报错停编，不出缺温度的静默坏固件（门禁在 build.yml）。
if [ ! -d package/luci-app-temp-status ]; then
  git clone --depth=1 https://github.com/gSpotx2f/luci-app-temp-status package/luci-app-temp-status || { echo "diy-part1: ERROR: luci-app-temp-status clone failed"; exit 1; }
fi
test -f package/luci-app-temp-status/Makefile || { echo "diy-part1: ERROR: luci-app-temp-status/Makefile missing after clone"; exit 1; }

# 2026-12-10 v1：PassWall2 源已删（用户定：按社区版换 OpenClash）。
# 原 diy-part1.sh 的 passwall_packages + passwall2 两行删除，不再加源；
# PassWall2 相关包已从 n60-pro.config 全部删除（见该文件 Proxy 一节）。
