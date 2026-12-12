#!/bin/sh
. /usr/share/openclash/log.sh
. /lib/functions.sh

LOG_TIP "Start Add Custom Firewall Rules..."

# BT bypass (2026-12-12): high-port real-IP flows return before Mihomo.
# Excludes Fake-IP ranges and common proxy ports 8080/8443/8880/8888/8889.
# Original direction only. set_firewall may run before fw4 rebuilds the
# chains, or fw4 may rebuild after us, so a short watcher re-inserts
# missing rules for 60s. Log: /tmp/bt-bypass.log
bt_count() {
	c=0
	for chain in openclash openclash_mangle openclash_mangle_v6; do
		n=$(nft list chain inet fw4 "$chain" 2>/dev/null | grep -c 'bt-bypass')
		c=$((c + n))
	done
	echo "$c"
}

add_bypass() {
	tag="$1"
	chain="$2"
	shift 2
	nft list chain inet fw4 "$chain" 2>/dev/null | grep -q "$tag" && return 0
	nft insert rule inet fw4 "$chain" "$@" counter return comment "$tag" 2>>/tmp/bt-bypass.log
}

insert_all() {
	add_bypass bt-bypass-v4-tcp openclash ct direction original ip daddr != 198.18.0.0/16 tcp dport { 1025-8079, 8081-8442, 8444-8879, 8881-8887, 8890-65535 }
	add_bypass bt-bypass-v4-udp openclash_mangle ct direction original ip daddr != 198.18.0.0/16 udp dport { 1025-8079, 8081-8442, 8444-8879, 8881-8887, 8890-65535 }
	add_bypass bt-bypass-v6-tcp openclash_mangle_v6 ct direction original ip6 daddr != 2001:2::/64 tcp dport { 1025-8079, 8081-8442, 8444-8879, 8881-8887, 8890-65535 }
	add_bypass bt-bypass-v6-udp openclash_mangle_v6 ct direction original ip6 daddr != 2001:2::/64 udp dport { 1025-8079, 8081-8442, 8444-8879, 8881-8887, 8890-65535 }
}

echo "$(date '+%H:%M:%S') called" >> /tmp/bt-bypass.log
insert_all
echo "$(date '+%H:%M:%S') after insert count=$(bt_count)" >> /tmp/bt-bypass.log

# stale lock guard: a watcher killed with -9 leaves the lock dir behind
if [ -d /tmp/bt-bypass.lock ]; then
	lock_age=$(( $(date +%s) - $(date -r /tmp/bt-bypass.lock +%s 2>/dev/null || echo 0) ))
	[ "$lock_age" -gt 120 ] && rmdir /tmp/bt-bypass.lock 2>/dev/null
fi
if mkdir /tmp/bt-bypass.lock 2>/dev/null; then
	(
		trap 'rmdir /tmp/bt-bypass.lock' EXIT
		for i in $(seq 1 12); do
			sleep 5
			insert_all
			echo "$(date '+%H:%M:%S') watcher $i count=$(bt_count)" >> /tmp/bt-bypass.log
		done
	) >/dev/null 2>&1 < /dev/null &
fi

LOG_TIP "Custom Firewall Rules Added (bt-bypass)."
exit 0
