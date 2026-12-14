# N60 Pro 原库 25.12 版 — ImmortalWrt 25.12

基于官方 ImmortalWrt 源码（openwrt-25.12 分支）的定制固件，面向磊科 N60 Pro（512MB 内存 / 128MB 闪存），有线主路由用途，无线默认关闭。

## 一、固件配置

### 底版

- ImmortalWrt 25.12，内核 6.12，包管理 apk
- 硬件流量分载内置（无 TurboACC 包：官方 25.12 源没有 luci-app-turboacc；社区版的 TurboACC-MTK 是 padavanonly 专属）
- 标准 mac80211 无线驱动（已装，默认关闭）

### 默认设置

- LAN：192.168.10.1/24，DHCP 192.168.10.100–249，租期 7 天
- IPv6：WAN6 DHCPv6 前缀委派，LAN RA + DHCPv6 分 /64
- 无线：默认关闭（遍历全部 wifi-device 节区；开无线在 LuCI 里启用并设 SSID/密码）
- root：无密码，首次进 LuCI 后立即设置
- 时区：Asia/Shanghai（CST-8），NTP 为国内服务器
- LuCI：Argon 主题，简体中文
- 每周日 03:00 cron 定时重启（autoreboot 插件已删，sleep 70 防无 RTC 循环）

### 文件说明

- `.github/workflows/build.yml`：GitHub Actions 工作流（手动触发永远编；每周日 03:00 检查上游，有更新才编）
- `n60-pro.config`：编译配置（目标机型 + 软件包清单，config 显式 74 个包）
- `diy-part1.sh`：第三方源（OpenClash dev、luci-app-temp-status clone）
- `diy-part2.sh`：编译后处理（Rust 编译修复、双核注入：默认 Smart（clash_meta/clash_smart），Meta 备份 clash_meta_meta、adblock-fast 补丁2、p910nd 菜单移动）
- `files/etc/uci-defaults/99-n60pro-defaults-20261214`：首次启动设置（LAN 10.1、DHCP 租期 7 天、IPv6、关无线、Argon、中文、时区、adblock-fast、自定义命令、定时重启）
- `files/usr/bin/n60pro-extroot.sh`：U盘一键扩容 /overlay（extroot）
- `files/etc/sysupgrade.conf`：升级保留清单（只保 OpenClash 四个数据子目录，防内核被旧副本遮蔽）
- `files/etc/openclash/config/openclash-n60pro-template.yaml`：OpenClash 脱敏模板（无节点信息，刷后在 LuCI 配置列表里复制填节点）
- `last-built-upstream-sha.txt`：上次编进的上游提交（工作流自动写，供定时检查比对）

## 二、功能效果

| 功能 | 插件与效果 |
|---|---|
| 代理 | OpenClash dev 分支（run #17 manifest 实测 0.48.022）+ Mihomo 双核（默认 Smart，Meta 备份 clash_meta_meta）；fallback 组（组内 urltest） |
| 去广告 | adblock-fast 五列表（StevenBlack / 1Hosts-Lite / AdAway / anti-AD / Hagezi-DoH-Bypass） |
| 远程访问 | WireGuard（luci-proto-wireguard + wireguard-tools） |
| 动态域名 | DDNS |
| 限速 | eqos（官方源）；QoSmate 未装（与硬件加速互斥） |
| 流量统计 | nlbwmon + statistics（collectd 历史曲线） |
| 上网管控 | banip |
| 固定 IP | DHCP 静态租约 |
| IPTV | igmpproxy + udpxy（含 LuCI 界面）；igmpproxy 无界面，手写配置 |
| 端口转发 | UPnP（miniupnpd，实际为 nftables 版） |
| 唤醒 | WoL |
| 硬件加速 | 内置 flow offload + BBR |
| 无线 | 标准驱动 + LuCI；默认关闭 |
| USB 存储 | block-mount、usb-storage(-uas)、usb2/usb3、ext4/exfat/f2fs/ntfs3/vfat、e2fsprogs、parted、usbutils |
| USB 打印 | p910nd（服务菜单） |
| 网页终端 | ttyd |
| 软件包管理 | package-manager（apk 版） |
| 自定义命令 | commands（重启 OpenClash / 重启网络 / U盘扩容） |
| 定时重启 | cron 每周日 03:00（sleep 70） |
| 断网自愈 | watchcat（ping 223.5.5.5 / 119.29.29.29，6h） |
| 通用优化 | nlbwmon 缓冲与 sysctl rmem/wmem 上限 10485760；UDP conntrack 超时 30/60；BT 高位端口真实 IP 流防火墙层 return 绕过 Mihomo；adblock-fast 超时 60/30、并行 4、每周四 05:04 更新 |

效果说明：

- 去广告只留 adblock-fast 五列表（canary 开，强制 DNS 53+853，每周四 05:04 更新）。
- OpenClash 分流：国内直连、国外走代理；嗅探用模板里的修正版（override-destination: false，微信相关域名跳过）。
- 硬件流量分载内置，已能跑满千兆；无 TurboACC 包。

## 三、使用方法

### 刷机

产物是 `*-squashfs-sysupgrade.itb`（FIT 格式），用 LuCI 系统内升级刷入；不要用 U-Boot 网页恢复刷 `.itb`。

刷机前备份节点（订阅链接/截图）与 LuCI 备份：旧 PassWall2 配置不会自动迁移到 OpenClash，节点须在 OpenClash 里重导（订阅链接最方便），再套用固件自带的脱敏模板；建议不保留设置。

### 刷后检查

1. 设管理员密码。
2. 确认无线两个射频均为禁用。
3. OpenClash 双核在位（clash_meta/clash_smart 为 Smart 默认、clash_meta_meta 为 Meta 备份），面板只剩 Metacubexd，模板在 LuCI 配置列表里。
4. adblock-fast 已启用（五列表），每周自动更新在 LuCI 里能保存。
5. DHCP 租期 7 天，IPv6 前缀与 LAN /64 正常。
6. `df -h /overlay`：未扩容时为内置闪存；插 USB 盘跑一键 extroot 后为 /dev/sda1。

### 注意事项

- 128MB 闪存：run #17 .itb 53,756,185 B，/overlay 余量有限；空间紧张时插 USB 3.0 U 盘扩容 /overlay（USB 驱动已编进固件，LuCI 自定义命令一键扩容）。
- 每次重新运行都会拉取最新源码和软件包，相当于升级到最新 25.12。
- 25.12 包管理是 apk（不是 opkg）；`apk update` / `apk add`，软件源在 /etc/apk/repositories.d/。

## 四、配置调整变更历史

### 修订记录

| 时间 | 版本 | 变更内容 |
|---|---|---|
| 2026-11-15 13:15 | 构建 #2 | 构建失败（Rust CI LLVM 404，2h1m44s） |
| 2026-11-15 17:00 | 构建 #3 | 编成（v11 配置，.itb 46,425 KB，SHA256 `86e7d597…`） |
| 2026-11-15 23:02 | 构建 #4 | 编成（v13 配置，.itb 42,433 KB，3h3m52s） |
| 2026-11-16 11:04 | 构建 #5 | 编成（v14，仅工作流 action 升版，配置不变；产物 78.4 MB，SHA256 `5be6a05d…`） |
| 2026-11-19 00:05 | 构建 #5（未重编） | README 按四类口径重写并增加修订记录（本条） |
| 2026-11-19 08:09 | 构建 #5（未重编） | README 口径调整：删“未包含”与“当前构建”两节，历史记录只留修订记录；README 只说明当前版本 |
| 2026-12-10 | v1（未编） | 按社区版调整：PassWall2+sing-box 换 OpenClash 0.48.020+Mihomo v1.19.34，AdGuardHome 换 adblock-fast；加 statistics、banip、arpbind、package-manager、commands、autoreboot、p910nd、extroot、模板；删 accesscontrol、luci-app-igmpproxy、turboacc、argon-config 翻译；ccache 加 CONFIG_DEVEL；工作流加每周日 03:00 上游检查与门禁 |
| 2026-12-11 | v1（未编） | 99 脚本加 swap 自启（/overlay/swapfile 存在时首次启动 swapon 并写 rc.local 持久化；随下次编译生效） |
| 2026-12-11 | v1 后（待编） | 删 luci-app-attendedsysupgrade（76→75 包；ASU 只编官方原版，误点会刷掉定制，定制更新只走 GitHub 编译） |
| 2026-12-11 | v1（未编） | DHCP 租期 30 天改 7 天（用户定；99 脚本 + README 同步；随下次编译生效） |
| 2026-12-12 | v1 待编 | 通用优化进固件：BT 防冲垮三层（防火墙 return 绕过脚本+watcher、tracker geosite fake-ip-filter、UDP conntrack 超时 30/60）、sysctl rmem/wmem 上限 + nlbwmon 缓冲 10485760、watchcat 改国内双目标、adblock-fast 超时 60/30 并行 4 + 每周四 05:04 更新、OpenClash 模板升 v4 脱敏版；build.yml 加门禁与隐私扫描；均已实机验收（社区版同款），随下次编译生效 |
| 2026-12-12 | 待编 | 日志三套保留：OpenClash log_size 16384 + 4MB 轮转归档（14 天/2GB 上限）、系统日志环形 512KB + 落盘轮转（30 天）、内核 dmesg 增量归档（30 天/512MB 上限）；归档均带 extroot 守卫，未扩容不写内置闪存；实机验收，随下次编译生效 |
| 2026-12-13 | 待编 | CI/脚本优化：make 回退简化、bt-bypass 按链计数、extroot 改 UUID 挂载 |
| 2026-12-13 | 待编 | OpenClash 模板健康检查放宽：url-test interval 60→300、fallback 60→120；log-level 保持 info（连接日志供验收排障，轮转兜底） |
| 2026-12-13 | 待编 | sysupgrade.conf 收窄为 OpenClash 四个数据子目录（防内核遮蔽）、模板显式 fake-ip-range6 + nameserver-policy + 微软连通性域名、日志容量口径分开、bt 锁龄检查 |
| 2026-12-13 | 待编 | 双内核编入（社区版同款）：Meta 改走上游原版 INCLUDE_CORE 选项浮动最新，Smart diy 注入离线备份 clash_smart；切 Smart：cp clash_smart clash_meta 后 LuCI 启用，切回：rm clash_meta 露出固件内 Meta |
| 2026-12-13 | 待编 | 护 U 盘：zram-swap 128MB（优先级 100）+ 日志归档往日文件 gzip 压缩 |
| 2026-12-13 | 待编 | sysctl 护栏：conntrack_max=65536、tcp time_wait=30、swappiness=10 |
| 2026-12-13 | 待编 | OpenClash 日志轮转阈值 4MB→1MB、保留尾部 2000→1000 行（LuCI 日志页读不动大文件，日常保持可显示） |

## 2026-12-13 编译层批次

- 删除 arpbind、autoreboot（改 cron 周日 03:00，sleep 70 防无 RTC 循环）、ntfs3/f2fs/f2fs-tools。
- luci-app-package-manager 为上游默认包集/luci 集合强制依赖，接受编入；删 GUI 决定因上游强制依赖无法落地。
- kmod-fs-ntfs3/kmod-fs-f2fs/f2fs-tools 为上游依赖强制拉回，接受编入；USB 保守瘦身后续再处理。
- 新增 collectd-mod-conntrack；UPnP/eqos/banip/DDNS 保留编入、出厂默认关。
- 99 脚本防覆盖守卫（初始化标记）、孤儿配置守卫清理、静态 IP 自检 `/usr/sbin/lan-ip-audit.sh` + 自定义命令。
- 工作流门禁：defconfig 死行报告、禁入插件硬拦、镜像体积警告/硬拦。

## 2026-12-14 批次（8 项，用户批准）

- extroot fstab 自愈（99 迁移块：merged fstab 始终含 /overlay 条目；sda1 有旧 upper 但未挂载时补条目重启一次，标记防循环）。
- 内核默认 Smart：固件 clash_meta=Smart、clash_smart=Smart、clash_meta_meta=Meta（切回 Meta：cp clash_meta_meta clash_meta 并关 Smart）；迁移块按 smart_enable 自动匹配防 crash loop。
- 99 脚本版本化文件名 99-n60pro-defaults-20261214（防 extroot whiteout 遮蔽，每批 bump 日期）。
- sysctl 护栏移 /etc/sysctl.d/99-n60pro.conf（不进保留清单，固件版恒生效；sysctl.conf 同值防旧副本反盖）。
- 面板只留 Metacubexd，删 Zashboard UI 与按钮（用户拍板，省约 4.34 MiB）。
- extroot 脚本安全化：只归档 upper/work 到 upper-old-<时间>，保留 swapfile/openclash-logs/system-logs，不再清整盘。
- adblock-fast 五列表进 factory 模板（StevenBlack/1Hosts-Lite/AdAway/anti-AD/Hagezi-DoH-Bypass，canary 开，强制 DNS 53+853，每周四 05:04，超时 60/30 并行 4）。
- 新增只读 /usr/sbin/route-audit.sh 路由统一查看 + LuCI 自定义命令。

## 刷机前检查清单（2026-12-14 run #22 事故后新增）

保留设置刷机时 sysupgrade 先把配置备份打包进 tmpfs，备份包 + 固件包必须小于 tmp 空闲，否则静默失败（卡在 Saving config files、不重启）。刷前 SSH 查：

```sh
df -h /tmp; du -sh /overlay/upper/etc/openclash/* 2>/dev/null | sort -h | tail -5
```

- upper 里不要留内核备份（meta-backup 等大文件），固件迁移块会自动清理已知残留（zashboard、meta-backup），但新产生的大文件靠刷前自查。
- tmp 空闲不足时先删 /tmp 残留文件（如旧 sysupgrade.tgz），或停 OpenClash 腾内存。
- LuCI 刷写无反应且未重启时，查 `logread | grep upgrade` 是否停在 Saving config files；清理后可用 SSH `sysupgrade -v /tmp/firmware.bin` 带日志重刷。
- 刷后验收：extroot 挂载、内核版本、enable/config_path、面板、插件日志页、route-audit、bt-bypass 规则计数。
- 刷后查内部 overlay（/mnt/ubi0_2）占用：配置备份先恢复进内部 overlay 再挂 extroot，sysupgrade.tgz 与 Geo/core 副本会残留写满内部 overlay（run #22 实测 99%），迁移块已自动清理，仍建议刷后 `df -h /mnt/ubi0_2` 确认。

## 2026-12-14 README 口径修正

- 前半部分现行口径与 config/99 脚本/run #17 manifest 对齐：74 包、adblock-fast 五列表、OpenClash dev（0.48.022 实测）、默认 Smart/Meta 备份、cron 定时重启、DHCP 7 天、sysupgrade 只保四子目录。历史修订记录行保留原样。
