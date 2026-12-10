#!/bin/bash
# diy-part2.sh - post-config tweaks (runs inside openwrt/ after .config is loaded)
# Wireless-off + Argon default theme + Chinese UI are set by
# files/etc/uci-defaults/99-n60pro-defaults on first boot.
#
# 2026-12-10 v1 官方版按社区版调整（用户定）：Mihomo 注入 + p910nd 菜单移动 +
# adblock-fast 补丁2 均与社区版相同；mtwifi 补丁不移植（见下）。
#
# Rust host build fix (2026-11-15, build #2 failed on this):
# The host rustc (1.96.0) tries to download a prebuilt LLVM from Rust CI
# (`download-ci-llvm`), but that CI artifact URL returns 404, so the whole
# build fails with "ERROR: failed to download llvm from ci".
# Fix: force the Rust package to build LLVM from source instead.
# (Known upstream issue: https://github.com/immortalwrt/packages/issues/1854)
# Side effect: LLVM compiles from source, adding roughly 1 hour to the build.
# 2026-12-10 v1 注：sing-box（原触发者）已随 PassWall2 删除，但本行保留作兜底
# （任一包拉起 Rust 工具链时仍可能触发）；sed 未命中只报 WARNING，不停编。
sed -i 's/ci-llvm=true/ci-llvm=false/g' feeds/packages/lang/rust/Makefile
if grep -q 'ci-llvm=false' feeds/packages/lang/rust/Makefile; then
  echo "diy-part2: rust download-ci-llvm disabled"
else
  echo "diy-part2: WARNING: ci-llvm pattern not found in feeds/packages/lang/rust/Makefile"
fi

# 2026-12-09 v3（用户定方案 A，社区版同款，官方版照搬）：Mihomo 内核编译时注入。
# v2 的 CONFIG_LUCI_APP_OPENCLASH_INCLUDE_CORE=y 是假选项（上游无此选项，
# defconfig 静默丢弃，v2 实际未预装内核）。这里直接从 MetaCubeX/mihomo
# releases 下载钉死版本的 arm64 内核，SHA256 校验后解包进
# openwrt/files/etc/openclash/core/clash_meta（可执行），随 files/ 一起进
# squashfs。下载/校验/解包任一步失败即报错停编，不出无内核的坏固件。
# 版本与校验值（2026-12-09 实测：云端浏览器下载原文件本地 sha256sum 复核一致，
# 解包后为 ARM aarch64 ELF 静态链接、内含 v1.19.34 字串）：
#   MIHOMO v1.19.34，mihomo-linux-arm64-v1.19.34.gz，20,684,679 字节
#   SHA256 daaf78a6240a282cdfd75bcbf98fe321f6bd52765cc29e79f344191198f0b50f
# 升级内核时改下面两行（版本号 + SHA256），二进制不进 git。
MIHOMO_VER="1.19.34"
MIHOMO_SHA256="daaf78a6240a282cdfd75bcbf98fe321f6bd52765cc29e79f344191198f0b50f"
MIHOMO_GZ="/tmp/mihomo-linux-arm64-v${MIHOMO_VER}.gz"
MIHOMO_URL="https://github.com/MetaCubeX/mihomo/releases/download/v${MIHOMO_VER}/mihomo-linux-arm64-v${MIHOMO_VER}.gz"
echo "diy-part2: downloading Mihomo core v${MIHOMO_VER} ..."
curl -fsSL -o "${MIHOMO_GZ}" "${MIHOMO_URL}" || { echo "diy-part2: ERROR: Mihomo core download failed (${MIHOMO_URL})"; exit 1; }
echo "${MIHOMO_SHA256}  ${MIHOMO_GZ}" | sha256sum -c - || { echo "diy-part2: ERROR: Mihomo core SHA256 mismatch"; exit 1; }
mkdir -p files/etc/openclash/core
gunzip -c "${MIHOMO_GZ}" > files/etc/openclash/core/clash_meta || { echo "diy-part2: ERROR: Mihomo core gunzip failed"; exit 1; }
chmod +x files/etc/openclash/core/clash_meta
if [ ! -x files/etc/openclash/core/clash_meta ] || [ "$(stat -c %s files/etc/openclash/core/clash_meta)" -lt 10000000 ]; then
  echo "diy-part2: ERROR: clash_meta missing or suspiciously small after unpack"
  exit 1
fi
echo "diy-part2: Mihomo core v${MIHOMO_VER} injected ($(stat -c %s files/etc/openclash/core/clash_meta) bytes)"
rm -f "${MIHOMO_GZ}"

# 2026-11-18: NAS 菜单并入服务（用户要求；标准版 #5 实测：NAS 下只有硬盘休眠与 p910nd 两项）。
# hd-idle 与 p910nd 的 menu.d 把入口注册在 admin/nas 下；改到 admin/services 后 NAS 一级菜单自动消失。
# 注意：menu.d 在 feeds 安装后才存在，必须放 diy-part2.sh（diy-part1.sh 时还没有）。
# 2026-12-07: 定位改家庭网络中枢、不做 NAS 功能，hd-idle / diskman 已从配置删，
# p910nd 2026-12-07 19:09 用户定保留。两项分开判断：存在哪项就移哪项，不存在即跳过，
# 避免 sed 对不存在的文件报错；移完后无包注册在 admin/nas 下，顶级 NAS 菜单消失。
if [ -f feeds/luci/applications/luci-app-hd-idle/root/usr/share/luci/menu.d/luci-app-hd-idle.json ]; then
  sed -i 's|"admin/nas/hd_idle"|"admin/services/hd_idle"|' feeds/luci/applications/luci-app-hd-idle/root/usr/share/luci/menu.d/luci-app-hd-idle.json
  if grep -q '"admin/services/hd_idle"' feeds/luci/applications/luci-app-hd-idle/root/usr/share/luci/menu.d/luci-app-hd-idle.json; then
    echo "diy-part2: hd-idle moved to Services"
  else
    echo "diy-part2: WARNING: hd-idle menu move failed"
  fi
else
  echo "diy-part2: hd-idle not in config, skip"
fi
if [ -f feeds/luci/applications/luci-app-p910nd/root/usr/share/luci/menu.d/luci-app-p910nd.json ]; then
  sed -i 's|"admin/nas/p910nd"|"admin/services/p910nd"|' feeds/luci/applications/luci-app-p910nd/root/usr/share/luci/menu.d/luci-app-p910nd.json
  if grep -q '"admin/services/p910nd"' feeds/luci/applications/luci-app-p910nd/root/usr/share/luci/menu.d/luci-app-p910nd.json; then
    echo "diy-part2: p910nd moved to Services"
  else
    echo "diy-part2: WARNING: p910nd menu move failed"
  fi
else
  echo "diy-part2: p910nd not in config, skip"
fi

# 2026-12-10 v1 注：mtwifi 补丁不移植。
# 社区版的 mtwifi 补丁改的是 package/mtk/applications/mtwifi-cfg/files/mtwifi.sh
#（padavanonly 专属的 MTK 闭源驱动包）；官方 25.12 源码树里没有 package/mtk，
#无线驱动是开源 mt76，随 target 自动带入。无线默认关闭只靠 99 脚本遍历全部
# wifi-device 节区（驱动无关，见 99-n60pro-defaults），不需要第二道补丁。

# 2026-12-09 v3 补丁2（用户定：补 LuCI JS，社区版同款，官方版照搬）：
# luci-app-adblock-fast 1.2.4-r4 在 LuCI 里点“保存并应用”开每周自动更新时报
# "Failed to update cron schedule."，刷新后仍是禁用。
# 实测：cron 服务在运行、/etc/crontabs/root 可写、UCI 无 cron 字段（属正常，
# auto_update_* 是虚拟字段、不写 UCI，crontab 才是唯一来源）、init 脚本不管 cron；
# 论坛同款报错。
# 上游 overview.js handleSaveApply 的写法是先 ui.changes.apply() 再
# self.collectSchedule(map)，apply 后 map 已重渲染、读回的是改前默认值，
# syncCron 拿到的就是错的 schedule（论坛补丁思路，作者自述未必是完整修法，
# 故这里只做最小改动：保存前先抓 schedule，RPC 参数其余不动，不改后端）。
# 2026-12-10 核：25.12 的 overview.js handleSaveApply 与 24.10 逐字相同
# （diff IDENTICAL），故同一补丁直接适用。
# 补丁用 python3 做锚点校验：两个锚点各须恰好出现 1 次，否则报错停编，
# 不出“声称已修、实际未修”的固件。build.yml 另有门禁复核。
ADB_JS="feeds/luci/applications/luci-app-adblock-fast/htdocs/luci-static/resources/view/adblock-fast/overview.js"
if [ ! -f "$ADB_JS" ]; then
  echo "diy-part2: ERROR: adblock-fast overview.js missing ($ADB_JS)"
  exit 1
fi
python3 - "$ADB_JS" <<'PYEOF'
import re, sys
path = sys.argv[1]
src = open(path, encoding='utf-8').read()
if 'n60pro-adbf-cron-fix' in src:
    print('diy-part2: adblock-fast overview.js already patched, skip')
    sys.exit(0)
m = re.search(r'^(\s*)var self = this, map = this\._map;\s*$', src, re.M)
if not m:
    print('diy-part2: ERROR: handleSaveApply anchor not found in overview.js')
    sys.exit(1)
indent = m.group(1)
src = src[:m.end()] + '\n' + indent + '// n60pro-adbf-cron-fix: capture schedule BEFORE ui.changes.apply(),\n' + indent + '// otherwise collectSchedule() reads back pre-edit defaults.\n' + indent + 'var schedule = self.collectSchedule(map);' + src[m.end():]
old = 'adb.syncCron(pkg.Name, null, self.collectSchedule(map))'
if src.count(old) != 1:
    print('diy-part2: ERROR: syncCron anchor count != 1 in overview.js: %d' % src.count(old))
    sys.exit(1)
src = src.replace(old, 'adb.syncCron(pkg.Name, null, schedule)')
open(path, 'w', encoding='utf-8').write(src)
print('diy-part2: adblock-fast overview.js patched (capture schedule before apply)')
PYEOF
if grep -q 'n60pro-adbf-cron-fix' "$ADB_JS" && grep -q 'adb.syncCron(pkg.Name, null, schedule)' "$ADB_JS"; then
  echo "diy-part2: adblock-fast cron fix verified in overview.js"
else
  echo "diy-part2: ERROR: adblock-fast cron fix verification failed"
  exit 1
fi
