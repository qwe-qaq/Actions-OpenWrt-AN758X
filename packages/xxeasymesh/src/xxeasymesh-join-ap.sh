#!/bin/sh
# XxEasyMesh Transparent AP Mode & Lightweight Agent Join Helper
# Converts an OpenWrt router into a transparent L2 AP + XxEasyMesh Agent:
#   - Backs up /etc/config/{network,dhcp,xxeasymesh}
#   - Disables WAN section bound to --uplink (e.g. wan2 / wan on lan1)
#   - Bridges --uplink into br-lan
#   - Disables local DHCP/DHCPv6/RA server on lan (dhcp.lan.ignore=1)
#   - Switches network.lan to dhcp (or optional --mgmt-ip)
#   - Configures xxeasymesh.main role=agent, bridge=br-lan, controller_url=...

set -eu

UPLINK="lan1"
CONTROLLER_URL=""
MGMT_IP=""
NETMASK="255.255.255.0"
GATEWAY=""
DNS=""
DRY_RUN=0

log() { printf '[XxEasyMesh join-ap] %s\n' "$*"; }
die() { printf '[XxEasyMesh join-ap ERROR] %s\n' "$*" >&2; exit 1; }

run_cmd() {
	if [ "$DRY_RUN" -eq 1 ]; then
		printf '[DRY-RUN] %s\n' "$*"
		return 0
	fi
	"$@"
}

while [ "$#" -gt 0 ]; do
	case "$1" in
	--uplink) [ "$#" -ge 2 ] || die "--uplink needs value"; UPLINK="$2"; shift 2 ;;
	--controller-url) [ "$#" -ge 2 ] || die "--controller-url needs value"; CONTROLLER_URL="$2"; shift 2 ;;
	--mgmt-ip) [ "$#" -ge 2 ] || die "--mgmt-ip needs value"; MGMT_IP="$2"; shift 2 ;;
	--netmask) [ "$#" -ge 2 ] || die "--netmask needs value"; NETMASK="$2"; shift 2 ;;
	--gateway) [ "$#" -ge 2 ] || die "--gateway needs value"; GATEWAY="$2"; shift 2 ;;
	--dns) [ "$#" -ge 2 ] || die "--dns needs value"; DNS="$2"; shift 2 ;;
	--dry-run) DRY_RUN=1; shift ;;
	-h|--help)
		echo "Usage: sh join-agent-ap.sh --uplink lan1 [--controller-url http://192.168.1.1:17890/] [--mgmt-ip 192.168.1.211 --gateway 192.168.1.1] [--dry-run]"
		exit 0
		;;
	*) die "Unknown option: $1" ;;
	esac
done

[ -n "$UPLINK" ] || die "--uplink cannot be empty"
if [ "$DRY_RUN" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
	die "Must run as root"
fi

TS="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="/etc/xxeasymesh/backup/apmode-${TS}"
log "Backing up network/dhcp/xxeasymesh to $BACKUP_DIR..."
run_cmd mkdir -p "$BACKUP_DIR"
if [ "$DRY_RUN" -eq 0 ]; then
	for f in network dhcp xxeasymesh; do
		[ -f "/etc/config/$f" ] && cp "/etc/config/$f" "$BACKUP_DIR/$f"
	done
fi

# 1. Disable any non-lan network interface currently claiming $UPLINK (e.g. wan2 on .211)
if command -v uci >/dev/null 2>&1; then
	WAN_SECS="$(uci show network 2>/dev/null | awk -F'[.=]' -v up="$UPLINK" '
		$3 == "device" || $3 == "ifname" {
			val = $4
			gsub(/[\x27"]/, "", val)
			if (val == up && $2 != "lan" && substr($2, 1, 1) != "@") {
				print $2
			}
		}
	' | sort -u)"
	for sec in $WAN_SECS; do
		log "Disabling routed WAN section network.${sec} (was using ${UPLINK})..."
		run_cmd uci set "network.${sec}.disabled=1"
		run_cmd uci set "network.${sec}.auto=0"
	done

	# 2. Add $UPLINK to br-lan bridge device ports (DSA) or legacy lan.ifname
	BR_IDX="$(uci show network 2>/dev/null | awk -F'[.=]' '
		$3 == "name" {
			val = $4
			gsub(/[\x27"]/, "", val)
			if (val == "br-lan") { print $2; exit }
		}
	')"
	if [ -n "$BR_IDX" ]; then
		CUR_PORTS="$(uci -q get "network.${BR_IDX}.ports" || true)"
		FOUND=0
		for p in $CUR_PORTS; do
			[ "$p" = "$UPLINK" ] && FOUND=1
		done
		if [ "$FOUND" -eq 0 ]; then
			log "Bridging ${UPLINK} into network.${BR_IDX} (br-lan)..."
			run_cmd uci add_list "network.${BR_IDX}.ports=${UPLINK}"
		else
			log "${UPLINK} already bridged in network.${BR_IDX}"
		fi
	else
		CUR_IF="$(uci -q get network.lan.ifname || true)"
		FOUND=0
		for p in $CUR_IF; do
			[ "$p" = "$UPLINK" ] && FOUND=1
		done
		if [ "$FOUND" -eq 0 ]; then
			log "Adding ${UPLINK} to legacy network.lan.ifname..."
			run_cmd uci set "network.lan.ifname=${CUR_IF} ${UPLINK}"
		fi
	fi

	# 3. Configure LAN management IP (DHCP from Controller by default, or static in Controller subnet)
	if [ -n "$MGMT_IP" ]; then
		log "Setting static LAN management IP ${MGMT_IP}/${NETMASK}..."
		run_cmd uci set network.lan.proto='static'
		run_cmd uci set "network.lan.ipaddr=${MGMT_IP}"
		run_cmd uci set "network.lan.netmask=${NETMASK}"
		[ -n "$GATEWAY" ] && run_cmd uci set "network.lan.gateway=${GATEWAY}"
		[ -n "$DNS" ] && run_cmd uci set "network.lan.dns=${DNS}"
	else
		log "Setting network.lan.proto='dhcp' (receives management IP from Controller)..."
		run_cmd uci set network.lan.proto='dhcp'
		run_cmd uci -q delete network.lan.ipaddr || true
		run_cmd uci -q delete network.lan.netmask || true
		run_cmd uci -q delete network.lan.gateway || true
	fi

	# 4. Disable local DHCP / DHCPv6 / RA on LAN so Controller is the single DHCP authority
	log "Disabling local DHCP server on lan (dhcp.lan.ignore=1)..."
	run_cmd uci set dhcp.lan.ignore='1'
	run_cmd uci set dhcp.lan.dhcpv6='disabled'
	run_cmd uci set dhcp.lan.ra='disabled'

	# 5. Configure XxEasyMesh Agent role (bridged br-lan automatically includes $UPLINK + Wi-Fi APs)
	log "Configuring xxeasymesh.main as lightweight Agent..."
	run_cmd uci set xxeasymesh.main.enabled='1'
	run_cmd uci set xxeasymesh.main.role='agent'
	run_cmd uci set xxeasymesh.main.bridge='br-lan'
	run_cmd uci set xxeasymesh.main.ifaces=''
	run_cmd uci set xxeasymesh.main.backhaul_mode='auto'
	[ -n "$CONTROLLER_URL" ] && run_cmd uci set "xxeasymesh.main.controller_url=${CONTROLLER_URL}"

	run_cmd uci commit network
	run_cmd uci commit dhcp
	run_cmd uci commit xxeasymesh
else
	log "Warning: uci not available (allowed in --dry-run)"
fi

# 6. Apply changes cleanly (disable dnsmasq DHCP on lan, reload network, restart xxeasymesh)
if [ -x /etc/init.d/dnsmasq ]; then
	run_cmd /etc/init.d/dnsmasq restart || true
fi
if [ -x /etc/init.d/network ]; then
	run_cmd /etc/init.d/network reload || true
fi
if [ -x /etc/init.d/xxeasymesh ]; then
	run_cmd /etc/init.d/xxeasymesh enable || true
	run_cmd /etc/init.d/xxeasymesh restart || true
fi

log "Transparent AP + lightweight Agent conversion complete! Backup saved at ${BACKUP_DIR}"
