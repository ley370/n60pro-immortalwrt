#!/bin/bash
# diy-part2.sh - post-config tweaks (runs inside openwrt/ after .config is loaded)
# Wireless-off + Argon default theme + Chinese UI are set by
# files/etc/uci-defaults/99-n60pro-defaults-20261214 on first boot.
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

# 2026-12-13 双内核（用户定）：Meta 内核走上游原版选项
# CONFIG_LUCI_APP_OPENCLASH_INCLUDE_CORE=y（vernesong/OpenClash dev 分支
# Makefile 新增，2026-12-09 时不存在、现已真实存在），编译时下载浮动最新
# Meta 内核装入 /etc/openclash/core/clash_meta，不再 diy 钉版注入。
# Smart 内核上游无编译选项，这里 diy 下载注入为离线备份二进制
# files/etc/openclash/core/clash_smart。注意：OpenClash 插件本身只认
# clash_meta 一个路径（init.d/openclash 与 openclash_core.sh 均如此，
# 靠 clash_meta -v 是否含 smart 判型），clash_smart 不会被自动启用；
# 离线切换 Smart：cp /etc/openclash/core/clash_smart /etc/openclash/core/clash_meta
# 后在 LuCI 启用 Smart（-v 含 smart，插件不再联网下载）；切回 Meta：
# rm /etc/openclash/core/clash_meta（删 overlay 副本，露出 squashfs 内
# 原版 Meta）后关闭 Smart。不钉版本，与 Meta 浮动口径一致。
SMART_URL="https://raw.githubusercontent.com/vernesong/OpenClash/core/master/smart/clash-linux-arm64.tar.gz"
SMART_TGZ="/tmp/clash-smart-linux-arm64.tar.gz"
echo "diy-part2: downloading Smart core (floating latest) ..."
curl -fsSL --connect-timeout 30 --retry 3 -o "${SMART_TGZ}" "${SMART_URL}" || { echo "diy-part2: ERROR: Smart core download failed (${SMART_URL})"; exit 1; }
mkdir -p files/etc/openclash/core /tmp/clash-smart-extract
tar -xzf "${SMART_TGZ}" -C /tmp/clash-smart-extract clash || { echo "diy-part2: ERROR: Smart core untar failed"; exit 1; }
install -m 0755 /tmp/clash-smart-extract/clash files/etc/openclash/core/clash_smart || { echo "diy-part2: ERROR: Smart core install failed"; exit 1; }
if [ ! -x files/etc/openclash/core/clash_smart ] || [ "$(stat -c %s files/etc/openclash/core/clash_smart)" -lt 10000000 ]; then
  echo "diy-part2: ERROR: clash_smart missing or suspiciously small after unpack"
  exit 1
fi
echo "diy-part2: Smart core injected ($(stat -c %s files/etc/openclash/core/clash_smart) bytes)"
rm -rf "${SMART_TGZ}" /tmp/clash-smart-extract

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

# 上游 INCLUDE_CORE 的 Makefile 转义 bug 修复（2026-12-13 run #13 实测）：
# Build/Compile 里 $$CORE_ARCH 经 package.mk 二次展开被吃成 ORE_ARCH，
# 下载 URL 变成 clash-ORE_ARCH.tar.gz 404。补一层转义 $$$$ 后恢复。
OC_MK="feeds/openclash/luci-app-openclash/Makefile"
if [ -f "$OC_MK" ] && grep -q '\$\$CORE_ARCH' "$OC_MK"; then
  sed -i 's/\$\$CORE_ARCH/$$$$CORE_ARCH/g' "$OC_MK"
  echo "diy-part2: patched OpenClash Makefile CORE_ARCH escaping"
fi

# === 2026-12-14 batch: dual-core default Smart + Zashboard removal ===
# Item 2: firmware default clash_meta must be the Smart build. The plugin
# only knows the clash_meta path and crash-loops when smart_enable=1 meets
# a Meta clash_meta (run #20). diy now downloads BOTH cores (floating
# latest, same URLs the plugin itself uses) and installs:
#   clash_meta      = Smart (default, matches smart_enable=1)
#   clash_smart     = Smart (same build, migration auto-match source)
#   clash_meta_meta = Meta  (offline switch-back: cp clash_meta_meta
#                            clash_meta + disable Smart in LuCI)
# files/ overlay is applied after packages in prepare_rootfs, so the
# files/ clash_meta wins over the INCLUDE_CORE package copy.
META_URL="https://raw.githubusercontent.com/vernesong/OpenClash/core/master/meta/clash-linux-arm64.tar.gz"
META_TGZ="/tmp/clash-meta-linux-arm64.tar.gz"
echo "diy-part2: downloading Meta core (floating latest) ..."
curl -fsSL --connect-timeout 30 --retry 3 -o "${META_TGZ}" "${META_URL}" || { echo "diy-part2: ERROR: Meta core download failed (${META_URL})"; exit 1; }
mkdir -p /tmp/clash-meta-extract
tar -xzf "${META_TGZ}" -C /tmp/clash-meta-extract clash || { echo "diy-part2: ERROR: Meta core untar failed"; exit 1; }
install -m 0755 /tmp/clash-meta-extract/clash files/etc/openclash/core/clash_meta_meta || { echo "diy-part2: ERROR: clash_meta_meta install failed"; exit 1; }
install -m 0755 files/etc/openclash/core/clash_smart files/etc/openclash/core/clash_meta || { echo "diy-part2: ERROR: clash_meta (Smart) install failed"; exit 1; }
for _core in clash_meta clash_smart clash_meta_meta; do
  if [ ! -x "files/etc/openclash/core/$_core" ] || [ "$(stat -c %s "files/etc/openclash/core/$_core")" -lt 10000000 ]; then
    echo "diy-part2: ERROR: $_core missing or suspiciously small"
    exit 1
  fi
done
if ! cmp -s files/etc/openclash/core/clash_meta files/etc/openclash/core/clash_smart; then
  echo "diy-part2: ERROR: clash_meta is not the Smart build (cmp clash_smart failed)"
  exit 1
fi
echo "diy-part2: cores installed: clash_meta=Smart, clash_smart=Smart, clash_meta_meta=Meta"
rm -rf "${META_TGZ}" /tmp/clash-meta-extract

# Item 5 (2026-12-14 user decision): panel simplification, keep only
# Metacubexd, remove Zashboard UI (~4.34 MiB) and its buttons so no dead
# link remains. Anchor-checked: any missing anchor stops the build.
OC_PKG="feeds/openclash/luci-app-openclash"
if [ ! -d "$OC_PKG/root/usr/share/openclash/ui/zashboard" ] || [ ! -d "$OC_PKG/root/usr/share/openclash/ui/metacubexd" ]; then
  echo "diy-part2: ERROR: openclash ui dirs not found under $OC_PKG (zashboard/metacubexd)"
  exit 1
fi
rm -rf "$OC_PKG/root/usr/share/openclash/ui/zashboard"
python3 - "$OC_PKG" <<'PYEOF'
import re, sys
pkg = sys.argv[1]
def patch(path, pairs):
    src = open(path, encoding='utf-8').read()
    if 'n60pro-zashboard-removed' in src:
        print('diy-part2: already patched, skip', path); return
    for old, new in pairs:
        if src.count(old) != 1:
            print('diy-part2: ERROR: anchor count != 1 in %s: %r (%d)' % (path, old[:60], src.count(old)))
            sys.exit(1)
        src = src.replace(old, new)
    open(path, 'w', encoding='utf-8').write(src)
    print('diy-part2: patched', path)
# settings.lua: drop the Zashboard DummyValue block
patch(pkg + '/luasrc/model/cbi/openclash/settings.lua', [(
    'o = s:taboption("dashboard", DummyValue, "Zashboard", translate("Update Zashboard Version"))\no.template="openclash/switch_dashboard"\no.rawhtml = true\n',
    '-- n60pro-zashboard-removed (2026-12-14): Zashboard UI not shipped, Metacubexd only\n')])
# status.htm: drop the _webz button
src = open(pkg + '/luasrc/view/openclash/status.htm', encoding='utf-8').read()
m = re.findall(r'.*id="_webz".*\n', src)
if len(m) != 1:
    print('diy-part2: ERROR: _webz button anchor count != 1 in status.htm:', len(m)); sys.exit(1)
src = src.replace(m[0], '<!-- n60pro-zashboard-removed -->\n')
open(pkg + '/luasrc/view/openclash/status.htm', 'w', encoding='utf-8').write(src)
print('diy-part2: patched status.htm')
# status.js: drop webz cache/content/hidden handling, fix fallback panel
js = pkg + '/root/www/luci-static/resources/openclash/js/status.js'
src = open(js, encoding='utf-8').read()
if 'n60pro-zashboard-removed' not in src:
    for pat in [r".*webz: document\.getElementById\('_webz'\),\n",
                r".*var webzContent =.*\n.*updates\.push\(\{element: DOMCache\.webz.*\n",
                r".*if \(!status\.zashboard\) \{\n.*DOMCache\.webz\.classList\.add\('hidden'\);\n.*\}\n"]:
        m = re.findall(pat, src)
        if len(m) != 1:
            print('diy-part2: ERROR: status.js anchor count != 1:', pat[:50], len(m)); sys.exit(1)
        src = src.replace(m[0], '')
    if src.count("'/ui/zashboard/#/'") != 2:
        print('diy-part2: ERROR: status.js zashboard fallback count != 2'); sys.exit(1)
    src = src.replace("'/ui/zashboard/#/'", "'/ui/metacubexd/#/'")
    src = '// n60pro-zashboard-removed (2026-12-14)\n' + src
    open(js, 'w', encoding='utf-8').write(src)
    print('diy-part2: patched status.js')
PYEOF
if [ -e "$OC_PKG/root/usr/share/openclash/ui/zashboard" ]; then
  echo "diy-part2: ERROR: zashboard UI still present after removal"
  exit 1
fi
echo "diy-part2: Zashboard removed, Metacubexd only"

# Item 9 (2026-12-14 user decision): plugin log page replay. Upstream
# controller returns FINISHED on page-load probe unless a start script is
# running, and clears the start log after a watched run, so the LuCI
# plugin-log tab is always blank afterwards. Remove both guards so the
# page replays the last start log. Anchor-checked, missing anchor stops.
python3 - "$OC_PKG" <<'PYEOF'
import re, sys
pkg = sys.argv[1]
path = pkg + '/luasrc/controller/openclash.lua'
src = open(path, encoding='utf-8').read()
if 'n60pro-startlog-replay' in src:
    print('diy-part2: startlog replay already patched, skip')
else:
    pat1 = re.compile(r'\t\t-- the log is append-only[^\n]*\n\t\t-- only while[^\n]*\n\t\tif HTTP\.formvalue\("probe"\) == "1" and not \w+\([^)]*\) then\n(?:.*\n)*?\t\tend\n')
    if len(pat1.findall(src)) != 1:
        print('diy-part2: ERROR: startlog probe anchor count != 1'); sys.exit(1)
    src = pat1.sub('\t\t-- n60pro-startlog-replay (2026-12-14): page load replays last start log\n', src)
    pat2 = re.compile(r'\t-- clear the log once[^\n]*\n\t-- [^\n]*\n\tif patterns and finished[^\n]*then\n(?:.*\n)*?\tend\n')
    if len(pat2.findall(src)) != 1:
        print('diy-part2: ERROR: startlog clear anchor count != 1'); sys.exit(1)
    src = pat2.sub('\t-- n60pro-startlog-replay: keep start log for later page-load replay\n', src)
    open(path, 'w', encoding='utf-8').write(src)
    print('diy-part2: patched controller/openclash.lua (startlog replay)')
PYEOF
echo "diy-part2: plugin log page replay enabled"
