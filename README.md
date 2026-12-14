# Netcore N60 Pro 固件（官方版 · OpenClash）

基于官方 ImmortalWrt 25.12 的 N60 Pro 有线主路由固件：代理为 OpenClash + Mihomo 双内核，无线为开源 MT76 驱动。

## 固件概览

- 设备：Netcore N60 Pro（MT7986，512MB RAM / 128MB Flash）
- 底版：ImmortalWrt 25.12（官方源码），内核 6.12
- 包管理：apk
- 镜像：sysupgrade.itb（FIT 格式）
- 定位：有线主路由，无线默认关闭（可手动开启）

## 插件与功能

### 代理

- **OpenClash**（dev 分支）：Mihomo 双内核，Smart 为默认内核、Meta 为离线备份，可离线切换；控制面板为 Metacubexd
- 预置脱敏配置模板（`/etc/openclash/config/`）：Fake-IP DNS、域名嗅探、私有段与国内直连、境外走代理、Tracker/PT 直连、高端口直连的分流规则，填入自有节点即可使用
- BT 绕过：防火墙层将高端口真实 IP 流量在进入 Mihomo 前放行直连（IPv4/IPv6），BT 下载不占用代理内核

### 去广告与 DNS

- **AdBlock-Fast**：默认启用，预置五条列表（StevenBlack、1Hosts-Lite、AdAway、anti-AD、Hagezi DoH 绕过），强制 DNS 53/853，开启 Mozilla/iCloud canary 域名，每周自动更新列表

### 网络

- **MT76**：开源无线驱动
- **EQoS**：带宽限速（默认关）
- **WireGuard**、**DDNS**（默认关）、**UPnP**（默认关）、**banip** IP 黑名单（默认关）
- **udpxy + igmpproxy**：IPTV 组播转单播
- **WoL**：网络唤醒

### 系统与维护

- **nlbwmon** 流量统计、**statistics** 系统监控、**temp-status** CPU 温度
- **watchcat**：断网自动重启（预置国内 DNS 探测）
- **ttyd** 网页终端、**commands** 自定义命令、**package-manager** 软件包管理
- **p910nd**：USB 打印机共享

### 存储

- USB 存储与 ext4/vfat/exFAT/NTFS3/F2FS 文件系统、parted/e2fsprogs 分区工具，支持 U 盘 extroot 扩容 /overlay

## 默认配置

- LAN 192.168.10.1/24，DHCP 192.168.10.100–249，租期 7 天
- IPv6：WAN6 DHCPv6 前缀委派，LAN 以 RA + DHCPv6 分发 /64
- 无线默认关闭；时区 Asia/Shanghai，国内 NTP；Argon 主题，简体中文
- 每周日 03:00 自动重启
- zram 压缩交换 128MB；extroot 上存在 swapfile 时开机自动启用
- 内核调优：conntrack 上限 65536，UDP 超时 30/60 秒，TCP TIME_WAIT 30 秒，收发缓冲上限 10MB
- 日志归档到 extroot：系统与内核日志保留 30 天，OpenClash 日志保留 7 天（无 extroot 时不归档）
- 默认关闭：UPnP、banip、EQoS、DDNS（均已编入，按需开启）

## 使用说明

- 首次刷机请不保留设置，默认 LAN 等配置才会生效；保留设置升级会保留现有配置，以及 OpenClash 的节点、订阅与规则数据
- 代理节点：复制预置模板，填入自有节点后，在 LuCI → OpenClash → 配置文件管理上传并启用；不要直接运行模板（其中节点为占位符）
- 内核切换（全程离线，不联网下载）：默认 Smart；切 Meta 执行 `cp /etc/openclash/core/clash_meta_meta /etc/openclash/core/clash_meta` 后在 LuCI 关闭 Smart；切回 Smart 执行 `cp /etc/openclash/core/clash_smart /etc/openclash/core/clash_meta` 后开启 Smart
- U 盘扩容：U 盘第一分区格式化为 ext4 后，在 LuCI → 系统 → 自定义命令运行「U盘扩容 /overlay (extroot)」
- 自定义命令还预置了重启 OpenClash、重启网络、静态 IP 自检、路由统一查看

## 刷机注意

- sysupgrade.itb 为 FIT 镜像，须使用支持 FIT 布局的 U-Boot 刷入；原厂 U-Boot 恢复页不支持 .itb，不要用恢复页刷本固件
