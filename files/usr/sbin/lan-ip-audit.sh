#!/bin/sh
# lan-ip-audit.sh - static IP four-source audit (2026-12-13)
# Sources: UCI dhcp @host[] (SSoT) / /tmp/dhcp.leases / ARP neigh / DNS .lan
# Exit: 0 all OK, 1 only WARN, 2 any ERR. Pure ash+awk, no deps.
LEASES=/tmp/dhcp.leases
TMPD=$(mktemp -d /tmp/lan-ip-audit.XXXXXX) || exit 2
trap 'rm -rf "$TMPD"' EXIT
uci -q show dhcp > "$TMPD/uci" 2>/dev/null
ip -4 neigh show dev br-lan > "$TMPD/neigh" 2>/dev/null
[ -f "$LEASES" ] || : > "$TMPD/noleases"
# Extract hosts: name mac ip (lowercase mac)
awk -F"'" '
/^dhcp\.@host\[[0-9]+\]\.name=/ {n=$2}
/^dhcp\.@host\[[0-9]+\]\.mac=/ {m=tolower($2)}
/^dhcp\.@host\[[0-9]+\]\.ip=/ {print n, m, $2; n=""; m=""}
' "$TMPD/uci" > "$TMPD/hosts"
# Duplicate check
awk '{print $2}' "$TMPD/hosts" | sort | uniq -d > "$TMPD/dupmac"
awk '{print $3}' "$TMPD/hosts" | sort | uniq -d > "$TMPD/dupip"
worst=0
printf '%-16s %-15s %-17s %-22s %s\n' HOST CONFIG_IP MAC LEASE/ARP/DNS STATUS
while read -r name mac ip; do
  [ -n "$ip" ] || continue
  status=OK; detail=""
  if grep -qx "$mac" "$TMPD/dupmac" || grep -qx "$ip" "$TMPD/dupip"; then
    status=ERR_DUP_CONFIG
  fi
  # Lease by MAC
  lease=$(awk -v m="$mac" 'tolower($2)==m {print $1, $3}' "$LEASES" 2>/dev/null | head -1)
  lease_exp=${lease%% *}; lease_ip=${lease#* }
  # ARP by IP
  arp=$(awk -v ip="$ip" '$1==ip {m=""; for(i=1;i<=NF;i++) if($i=="lladdr") m=tolower($(i+1)); print m, $NF}' "$TMPD/neigh" | head -1)
  arp_mac=${arp%% *}; arp_state=${arp#* }
  # DNS
  dns=$(nslookup "$name.lan" 127.0.0.1 2>/dev/null | awk '/^Address/ && $2!~/:/ {a=$2} END{print a}')
  detail="lease=${lease_ip:-none}/${lease_exp:-} arp=${arp_state:-none} dns=${dns:-none}"
  if [ "$status" = OK ]; then
    if [ -n "$lease_ip" ] && [ "$lease_ip" != "$ip" ]; then
      status=WARN_NOT_RENEWED
    elif [ -n "$arp_mac" ] && [ "$arp_mac" != "$mac" ]; then
      status=ERR_MAC_MISMATCH
    elif [ "$arp_state" = PERMANENT ]; then
      status=WARN_ARP_PERM
    elif [ -z "$lease_ip" ] && [ -z "$arp_mac" ]; then
      status=WARN_OFFLINE
    elif [ "$dns" != "$ip" ]; then
      status=ERR_DNS_HIJACK
    fi
  fi
  case "$status" in
    ERR_*) worst=2 ;;
    WARN_*) [ "$worst" -lt 1 ] && worst=1 ;;
  esac
  printf '%-16s %-15s %-17s %-22s %s\n' "$name" "$ip" "$mac" "$detail" "$status"
done < "$TMPD/hosts"
echo "--- static-segment strays (.2-.99 in ARP, not in UCI) ---"
strays=$(awk '{print $3}' "$TMPD/hosts" > "$TMPD/known"; awk -v known="$TMPD/known" '
BEGIN{while((getline l<known)>0) k[l]=1}
{ split($1,a,"."); m=""; for(i=1;i<=NF;i++) if($i=="lladdr") m=tolower($(i+1)); if (a[4]>=2 && a[4]<=99 && !($1 in k) && $NF!="FAILED") print $1, m, $NF }' "$TMPD/neigh")
if [ -n "$strays" ]; then echo "$strays"; [ "$worst" -lt 1 ] && worst=1; else echo "none"; fi
exit $worst
