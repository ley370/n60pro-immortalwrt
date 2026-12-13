#!/bin/sh
# route-audit.sh - read-only unified routing view for N60 Pro (2026-12-14).
# One shot: policy rules, all routing tables (v4+v6), nftables summary and
# bt-bypass rules, conntrack usage, /overlay mount source. Read-only: it
# changes nothing and prints no credentials. LuCI's routes page only shows
# the main table; OpenClash TUN policy routing lives in the other tables.
# Usage: /usr/sbin/route-audit.sh   (or LuCI Custom Commands > 路由统一查看)
sec() { echo; echo "===== $1 ====="; }

sec "overlay mount"
df -h /overlay 2>/dev/null || true
grep ' /overlay ' /proc/mounts 2>/dev/null || echo "(no /overlay line in /proc/mounts)"

sec "ip rule (IPv4 policy routing)"
ip rule show 2>/dev/null || echo "(ip rule unavailable)"
sec "ip -6 rule (IPv6 policy routing)"
ip -6 rule show 2>/dev/null || echo "(ip -6 rule unavailable)"

sec "ip route show table all (IPv4)"
ip route show table all 2>/dev/null || echo "(ip route unavailable)"
sec "ip -6 route show table all (IPv6)"
ip -6 route show table all 2>/dev/null || echo "(ip -6 route unavailable)"

sec "nftables tables and chains (summary)"
nft list tables 2>/dev/null || echo "(nft unavailable)"
for _chain in openclash openclash_mangle openclash_mangle_v6; do
  echo "--- inet fw4 chain $_chain (first 20 lines) ---"
  nft list chain inet fw4 "$_chain" 2>/dev/null | head -20 || echo "(chain $_chain not present)"
done

sec "bt-bypass rules (count + lines)"
_n=$(nft list ruleset 2>/dev/null | grep -c 'bt-bypass' || true)
echo "bt-bypass matching lines: ${_n:-0}"
nft list ruleset 2>/dev/null | grep 'bt-bypass' || echo "(no bt-bypass rules found)"

sec "conntrack usage"
_count=$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null)
_max=$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null)
echo "nf_conntrack_count=${_count:-unknown} nf_conntrack_max=${_max:-unknown}"
echo "udp_timeout=$(cat /proc/sys/net/netfilter/nf_conntrack_udp_timeout 2>/dev/null) udp_timeout_stream=$(cat /proc/sys/net/netfilter/nf_conntrack_udp_timeout_stream 2>/dev/null)"

echo
echo "===== route-audit done (read-only, nothing changed) ====="
exit 0
