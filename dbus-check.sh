#!/usr/bin/env bash
# /cygdrive/c/Users/richter/bin/dbus-check.sh

set -uo pipefail

# Defaults
PROC_THRESHOLD=25
TOP_N=10
LOG_LINES=3000
LIMIT_WARN_PCT=75
SHOW_ALL_TOP=0

# Farben nur bei interaktivem Terminal
if [[ -t 1 ]]; then
    RED='\033[0;31m'
    YELLOW='\033[1;33m'
    GREEN='\033[0;32m'
    CYAN='\033[0;36m'
    BOLD='\033[1m'
    NC='\033[0m'
else
    RED=''; YELLOW=''; GREEN=''; CYAN=''; BOLD=''; NC=''
fi

usage() {
    cat <<EOF
Verwendung: sudo $(basename "$0") [OPTIONEN]

Prüft offene System-D-Bus-Verbindungen, identifiziert Verursacher
(inkl. Docker- und Home-Assistant-Container) und gibt passende
Behebungskommandos auf der Konsole aus. Das Skript verändert nichts.

Optionen:
  -t, --threshold N   Schwellenwert pro Prozess für Detailanalyse (Standard: ${PROC_THRESHOLD})
  -n, --top N         Anzahl angezeigter Top-Prozesse (Standard: ${TOP_N})
  -l, --log-lines N   Anzahl untersuchter HA-Logzeilen (Standard: ${LOG_LINES})
  -a, --all           Top-Prozess auch ohne Limit-Überschreitung detailliert prüfen
  -h, --help          Diese Hilfe anzeigen
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -t|--threshold) PROC_THRESHOLD="${2:?Wert fehlt}"; shift 2 ;;
        -n|--top)       TOP_N="${2:?Wert fehlt}"; shift 2 ;;
        -l|--log-lines) LOG_LINES="${2:?Wert fehlt}"; shift 2 ;;
        -a|--all)       SHOW_ALL_TOP=1; shift ;;
        -h|--help)      usage; exit 0 ;;
        *) echo "Unbekannte Option: $1" >&2; usage; exit 2 ;;
    esac
done

for val in "$PROC_THRESHOLD" "$TOP_N" "$LOG_LINES"; do
    if ! [[ "$val" =~ ^[0-9]+$ ]]; then
        echo "Fehler: Numerischer Wert erwartet, erhalten: '$val'" >&2
        exit 2
    fi
done

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    echo -e "${YELLOW}Hinweis: Bitte mit sudo ausführen, damit alle Prozesse, Sockets und Docker-Infos sichtbar sind:${NC}" >&2
    echo "  sudo $0 $*" >&2
    exit 1
fi

TMP_SS="$(mktemp)"
TMP_PARSED="$(mktemp)"
TMP_HA_LOG="$(mktemp)"
trap 'rm -f "$TMP_SS" "$TMP_PARSED" "$TMP_HA_LOG"' EXIT

section() {
    echo ""
    echo -e "${BOLD}${CYAN}=== $1 ===${NC}"
}

get_dbus_limit() {
    if command -v python3 >/dev/null 2>&1; then
        python3 - <<'PYEOF'
import glob, os, re

files = [
    "/usr/share/dbus-1/system.conf",
    "/etc/dbus-1/system.conf",
]
files.extend(sorted(glob.glob("/usr/share/dbus-1/system.d/*.conf")))
files.extend(sorted(glob.glob("/etc/dbus-1/system.d/*.conf")))
files.append("/etc/dbus-1/system-local.conf")

limit = None
source = "Standardwert (freedesktop D-Bus)"
pat = re.compile(r'<limit\s+name="max_connections_per_user"\s*>\s*(\d+)\s*</limit>')

for f in files:
    if not os.path.isfile(f):
        continue
    try:
        with open(f, "r", encoding="utf-8", errors="ignore") as fh:
            txt = re.sub(r"<!--.*?-->", "", fh.read(), flags=re.S)
        matches = pat.findall(txt)
        if matches:
            limit = int(matches[-1])
            source = f
    except OSError:
        pass

if not limit:
    limit = 256
print(f"{limit}|{source}")
PYEOF
    else
        echo "256|Standardwert (python3 nicht gefunden)"
    fi
}

# ==============================================================================
# 1. D-Bus-Status & Gesamtanzahl der Verbindungen prüfen
# ==============================================================================
section "1. System-D-Bus-Status & Verbindungslimit"

IFS='|' read -r DBUS_LIMIT DBUS_LIMIT_SRC <<< "$(get_dbus_limit)"
if ! [[ "$DBUS_LIMIT" =~ ^[0-9]+$ ]] || (( DBUS_LIMIT == 0 )); then
    DBUS_LIMIT=256
fi
echo -e "Konfiguriertes Limit (max_connections_per_user): ${BOLD}${DBUS_LIMIT}${NC} (${DBUS_LIMIT_SRC})"

if ! command -v ss >/dev/null 2>&1; then
    echo -e "${RED}Fehler: 'ss' (iproute2) ist nicht installiert.${NC}" >&2
    exit 1
fi

ss -xap > "$TMP_SS" 2>/dev/null

# Zweiphasiger Parse: Peer-Inodes am system_bus_socket -> Client-PIDs zuordnen
DBUS_STATS="$(awk '
FNR == NR {
    if ($2 == "ESTAB" && $5 ~ /\/dbus\/system_bus_socket$/ && $8 ~ /^[0-9]+$/) {
        peer[$8] = 1
        total++
    }
    next
}
{
    if ($2 == "ESTAB" && $6 in peer) {
        if ($0 !~ /"dbus-daemon"/ && match($0, /pid=[0-9]+/)) {
            pid = substr($0, RSTART + 4, RLENGTH - 4)
            cnt[pid]++
            matched++
        }
    }
}
END {
    print "TOTAL " (total + 0)
    print "MATCHED " (matched + 0)
    for (p in cnt) {
        print "PID " cnt[p] " " p
    }
}
' "$TMP_SS" "$TMP_SS")"

TOTAL_DBUS="$(awk '$1 == "TOTAL" {print $2}' <<< "$DBUS_STATS")"
MATCHED_DBUS="$(awk '$1 == "MATCHED" {print $2}' <<< "$DBUS_STATS")"
UNMATCHED_DBUS=$(( TOTAL_DBUS - MATCHED_DBUS ))

echo -e "Aktive Verbindungen am /run/dbus/system_bus_socket: ${BOLD}${TOTAL_DBUS}${NC} (davon eindeutig zu PIDs zugeordnet: ${MATCHED_DBUS})"
if (( UNMATCHED_DBUS > 0 )); then
    echo -e "  (Nicht eindeutig zugeordnet / kurzlebig: ${UNMATCHED_DBUS})"
fi

BUSCTL_FAILED=0
if command -v busctl >/dev/null 2>&1; then
    if BUSCTL_OUT="$(busctl list --system --no-pager --no-legend 2>&1)"; then
        echo -e "busctl-Abfrage: ${GREEN}OK${NC}"
    else
        BUSCTL_FAILED=1
        echo -e "busctl-Abfrage: ${RED}FEHLGESCHLAGEN${NC} -> ${BUSCTL_OUT}"
    fi
else
    echo -e "busctl-Abfrage: ${YELLOW}busctl nicht installiert (übersprungen)${NC}"
fi

JOURNAL_HIT=0
if command -v journalctl >/dev/null 2>&1; then
    RECENT_ERRS="$(journalctl -u dbus --since "24 hours ago" --no-pager 2>/dev/null | grep -i "maximum number of active connections" | tail -n 5 || true)"
    if [[ -n "$RECENT_ERRS" ]]; then
        JOURNAL_HIT=1
        echo -e "${RED}Warnung: Aktuelle Limit-Fehler im dbus-Journal (letzte 24 h):${NC}"
        echo "$RECENT_ERRS" | sed 's/^/  /'
    else
        echo -e "dbus-Journal (letzte 24 h): ${GREEN}keine max_connections_per_user-Fehler${NC}"
    fi
fi

# ==============================================================================
# 2. Verbindungen pro User (UID) & Top-Prozesse
# ==============================================================================
section "2. Verbindungen pro User (relevant für max_connections_per_user)"

awk '$1 == "PID" {print $2, $3}' <<< "$DBUS_STATS" | sort -k1,1nr > "$TMP_PARSED"

declare -A USER_COUNTS=()
declare -A USER_UIDS=()
MAX_USER_COUNT=0
FALLBACK_MODE=0

if [[ ! -s "$TMP_PARSED" ]]; then
    FALLBACK_MODE=1
    echo -e "${YELLOW}Keine exakte Peer-Inode-Zuordnung möglich – Fallback auf gesamte offene Unix-Sockets.${NC}"
else
    while read -r count pid; do
        [[ -z "$pid" || ! -d "/proc/$pid" ]] && continue
        u_info="$(ps -p "$pid" -o uid=,user= 2>/dev/null | head -n1)"
        uid="$(awk '{print $1}' <<< "$u_info")"
        uname="$(awk '{print $2}' <<< "$u_info")"
        [[ -z "$uid" && -z "$uname" ]] && continue
        [[ -z "$uname" ]] && uname="uid:${uid:-?}"
        USER_COUNTS["$uname"]=$(( ${USER_COUNTS["$uname"]:-0} + count ))
        USER_UIDS["$uname"]="${uid:-?}"
    done < "$TMP_PARSED"

    for uname in "${!USER_COUNTS[@]}"; do
        if (( USER_COUNTS[$uname] > MAX_USER_COUNT )); then
            MAX_USER_COUNT="${USER_COUNTS[$uname]}"
        fi
    done

    printf "  %-16s %-8s %-10s %-8s %s\n" "USER" "UID" "OFFEN" "LIMIT" "STATUS"
    for uname in "${!USER_COUNTS[@]}"; do
        c="${USER_COUNTS[$uname]}"
        u="${USER_UIDS[$uname]}"
        pct=$(( c * 100 / DBUS_LIMIT ))
        status="${GREEN}OK${NC}"
        if (( c >= DBUS_LIMIT )); then
            status="${RED}LIMIT ERREICHT (${pct}%)${NC}"
        elif (( pct >= LIMIT_WARN_PCT )); then
            status="${YELLOW}KRITISCH (${pct}%)${NC}"
        elif (( pct >= 50 )); then
            status="${YELLOW}ERHÖHT (${pct}%)${NC}"
        fi
        printf "  %-16s %-8s %-10d %-8d %b\n" "$uname" "$u" "$c" "$DBUS_LIMIT" "$status"
    done | sort -k3,3nr
fi

section "3. Top ${TOP_N} Prozesse nach offenen Verbindungen"

if (( FALLBACK_MODE == 1 )); then
    awk '
    {
        if ($0 !~ /"dbus-daemon"/ && match($0, /pid=[0-9]+/)) {
            pid = substr($0, RSTART + 4, RLENGTH - 4)
            cnt[pid]++
        }
    }
    END {
        for (p in cnt) print cnt[p], p
    }
    ' "$TMP_SS" | sort -k1,1nr > "$TMP_PARSED"
    echo -e "${YELLOW}(Gezählt: gesamte offene Unix-Sockets je PID, ohne dbus-daemon)${NC}"
else
    echo -e "(Gezählt: direkte Verbindungen zu /run/dbus/system_bus_socket je PID)"
fi

printf "  %-7s %-9s %-14s %-18s %s\n" "ANZAHL" "PID" "USER" "PROZESS" "BEFEHL"
head -n "$TOP_N" "$TMP_PARSED" | while read -r count pid; do
    if [[ -d "/proc/$pid" ]]; then
        uname="$(ps -p "$pid" -o user= 2>/dev/null | xargs)"
        comm="$(ps -p "$pid" -o comm= 2>/dev/null | xargs)"
        cmd="$(ps -p "$pid" -o args= 2>/dev/null | cut -c1-70)"
    else
        uname="?"; comm="beendet"; cmd="(Prozess nicht mehr aktiv)"
    fi
    printf "  %-7s %-9s %-14s %-18s %s\n" "$count" "$pid" "${uname:-?}" "${comm:-?}" "${cmd:-?}"
done

# Verdächtige PIDs sammeln
SUSPECT_PIDS=()
ALERT_ACTIVE=0
if (( BUSCTL_FAILED == 1 || JOURNAL_HIT == 1 || MAX_USER_COUNT * 100 / DBUS_LIMIT >= LIMIT_WARN_PCT || SHOW_ALL_TOP == 1 )); then
    ALERT_ACTIVE=1
fi

while read -r count pid; do
    [[ -z "$pid" || ! -d "/proc/$pid" ]] && continue
    if (( count >= PROC_THRESHOLD )); then
        SUSPECT_PIDS+=("${pid}:${count}")
    fi
done < "$TMP_PARSED"

if (( ${#SUSPECT_PIDS[@]} == 0 && ALERT_ACTIVE == 1 )); then
    read -r top_cnt top_pid < <(head -n1 "$TMP_PARSED")
    if [[ -n "${top_pid:-}" && -d "/proc/$top_pid" ]]; then
        SUSPECT_PIDS+=("${top_pid}:${top_cnt}")
    fi
fi

# ==============================================================================
# 4. Docker-Container-Erkennung & Home-Assistant-Plugin-Analyse
# ==============================================================================
get_container_id_for_pid() {
    local pid="$1"
    local cid=""
    if [[ -r "/proc/${pid}/cgroup" ]]; then
        cid="$(awk '/docker|containerd/ { if (match($0, /[0-9a-f]{64}/)) { print substr($0, RSTART, RLENGTH); exit } }' "/proc/${pid}/cgroup")"
    fi
    # Fallback über docker top, falls cgroup keine 64-stellige ID zeigt
    if [[ -z "$cid" ]] && command -v docker >/dev/null 2>&1; then
        local c
        for c in $(docker ps -q 2>/dev/null); do
            if docker top "$c" -eo pid 2>/dev/null | awk 'NR>1 {print $1}' | grep -qx "$pid"; then
                cid="$(docker inspect --format '{{.Id}}' "$c" 2>/dev/null)"
                break
            fi
        done
    fi
    echo "$cid"
}

get_systemd_unit_for_pid() {
    local pid="$1"
    local unit=""
    if command -v systemctl >/dev/null 2>&1; then
        unit="$(systemctl status "$pid" --no-pager 2>/dev/null | awk 'NR==1 && $2 ~ /\.service$/ {print $2}')"
    fi
    if [[ -z "$unit" && -r "/proc/${pid}/cgroup" ]]; then
        unit="$(awk '/\.service/ { if (match($0, /[^\/]+\.service/)) { print substr($0, RSTART, RLENGTH); exit } }' "/proc/${pid}/cgroup")"
    fi
    echo "$unit"
}

analyze_homeassistant() {
    local cid="$1"
    local cname="$2"
    local config_dir="$3"

    echo ""
    echo -e "${BOLD}  [Home-Assistant-Plugin-Analyse für Container '${cname}']${NC}"

    # Logs einsammeln (docker logs + optional home-assistant.log) und ANSI-Farbcodes entfernen
    {
        docker logs --tail "$LOG_LINES" "$cid" 2>&1 || true
        if [[ -n "$config_dir" && -f "${config_dir}/home-assistant.log" ]]; then
            echo ""
            tail -n "$LOG_LINES" "${config_dir}/home-assistant.log" 2>/dev/null || true
        fi
    } | sed -E 's/\x1b\[[0-9;]*m//g' > "$TMP_HA_LOG"

    local match_regex='dbus|dbus[-_]fast|bluetooth|bleak|habluetooth|bluez|no buffer space|max_connections|too many open|socket.*(error|fail|timeout|leak|limit)'
    local matched_lines
    matched_lines="$(grep -iE "$match_regex" "$TMP_HA_LOG" 2>/dev/null || true)"

    if [[ -n "$matched_lines" ]]; then
        local total_hits
        total_hits="$(wc -l <<< "$matched_lines" | tr -d ' ')"
        echo -e "  Relevante Logzeilen (D-Bus/Bluetooth/Socket): ${BOLD}${total_hits}${NC} (aus letzten ${LOG_LINES} Zeilen)"

        echo "  Häufigste betroffene Module/Logger im Log:"
        local loggers
        loggers="$(echo "$matched_lines" | grep -oE '\[(custom_components|homeassistant\.components|bleak|dbus|habluetooth)[^]]*\]' | sort | uniq -c | sort -rn | head -n 8 || true)"
        if [[ -n "$loggers" ]]; then
            echo "$loggers" | sed 's/^/    /'
        else
            echo "    (Keine eindeutigen Modul-Tags in den passenden Logzeilen gefunden)"
        fi

        local cc_hits
        cc_hits="$(echo "$matched_lines" | grep -oE 'custom_components[./][a-zA-Z0-9_]+' | sed -E 's|^custom_components[./]||' | sort | uniq -c | sort -rn | head -n 8 || true)"
        if [[ -n "$cc_hits" ]]; then
            echo -e "  ${YELLOW}Verdächtige Custom Components / HACS-Plugins im Log:${NC}"
            echo "$cc_hits" | sed 's/^/    /'
        fi

        echo "  Letzte 5 passende Log-Beispiele:"
        echo "$matched_lines" | tail -n 5 | cut -c1-140 | sed 's/^/    /'
    else
        echo "  Keine D-Bus-/Bluetooth-/Socket-Treffer in den letzten ${LOG_LINES} Logzeilen."
    fi

    # Installierte custom_components auf D-Bus/BLE-Referenzen prüfen
    if [[ -n "$config_dir" && -d "${config_dir}/custom_components" ]]; then
        echo "  Scan installierter custom_components in ${config_dir}/custom_components:"
        local found_cc=0
        local dir
        for dir in "${config_dir}/custom_components"/*; do
            [[ -d "$dir" ]] || continue
            local plugin_name
            plugin_name="$(basename "$dir")"
            local hits
            hits="$(grep -rIlE --include='*.py' --include='manifest.json' --exclude-dir='__pycache__' \
                'dbus[-_]?fast|dbus\.SystemBus|pydbus|dasbus|jeepney|\bbleak\b|habluetooth|bluetooth_adapters|bluez|bluetooth' \
                "$dir" 2>/dev/null | head -n 3 || true)"
            if [[ -n "$hits" ]]; then
                found_cc=1
                echo -e "    - ${YELLOW}${plugin_name}${NC} (referenziert D-Bus/Bluetooth)"
            fi
        done
        if (( found_cc == 0 )); then
            echo "    (Keine Custom Component mit offensichtlichen D-Bus-/BLE-Imports gefunden)"
        fi
    fi

    # Aktive relevante Integrationen aus .storage/core.config_entries (nur domain/title, keine Secrets)
    if [[ -n "$config_dir" && -f "${config_dir}/.storage/core.config_entries" ]] && command -v python3 >/dev/null 2>&1; then
        echo "  Aktive Bluetooth-/BLE-/System-Integrationen (aus core.config_entries):"
        python3 - "${config_dir}/.storage/core.config_entries" <<'PYEOF'
import json, sys
path = sys.argv[1]
keywords = ("bluetooth", "ble", "dbus", "bluez", "ibeacon", "switchbot", "bthome", "xiaomi_ble", "govee_ble", "ruuvitag", "oralb", "thermopro", "bermuda", "hassio", "supervisor")
try:
    with open(path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
    entries = data.get("data", {}).get("entries", [])
    found = []
    for e in entries:
        dom = (e.get("domain") or "").lower()
        if e.get("disabled_by"):
            continue
        if any(k in dom for k in keywords):
            title = e.get("title") or ""
            found.append((dom, title))
    if found:
        for dom, title in sorted(set(found)):
            print(f"    - {dom}" + (f" ({title})" if title else ""))
    else:
        print("    (Keine offensichtlichen Bluetooth-/BLE-Integrationen aktiv)")
except Exception as exc:
    print(f"    (Konnte core.config_entries nicht lesen: {exc})")
PYEOF
    elif [[ -n "$config_dir" ]]; then
        echo "  (Hinweis: ${config_dir}/.storage/core.config_entries nicht gefunden)"
    fi
}

REMEDIATION_CMDS=()

section "4. Detailanalyse verdächtiger Prozesse / Container"

if (( ${#SUSPECT_PIDS[@]} == 0 )); then
    echo -e "${GREEN}Kein Prozess überschreitet den Schwellenwert von ${PROC_THRESHOLD} Verbindungen und kein akutes Limit-Problem erkannt.${NC}"
    echo "Tipp: Mit 'sudo $0 --all' kannst du dennoch den Top-Prozess und ggf. Home-Assistant-Plugins prüfen."
else
    declare -A SEEN_CONTAINERS=()
    for entry in "${SUSPECT_PIDS[@]}"; do
        pid="${entry%%:*}"
        cnt="${entry##*:}"
        cmd="$(ps -p "$pid" -o args= 2>/dev/null || echo '?')"
        uname="$(ps -p "$pid" -o user= 2>/dev/null | xargs)"
        echo ""
        echo -e "${BOLD}${YELLOW}-> PID ${pid}${NC} (${cnt} Verbindungen, User: ${uname:-?})"
        echo "   Befehl: ${cmd}"

        cid="$(get_container_id_for_pid "$pid")"
        if [[ -n "$cid" ]] && command -v docker >/dev/null 2>&1; then
            if [[ -n "${SEEN_CONTAINERS[$cid]:-}" ]]; then
                echo "   (Gehört zum bereits oben analysierten Container ${cid:0:12})"
                continue
            fi
            SEEN_CONTAINERS["$cid"]=1

            c_info="$(docker inspect "$cid" 2>/dev/null | python3 -c '
import json, sys
data = json.load(sys.stdin)
if not data:
    sys.exit(0)
d = data[0]
name = d.get("Name", "").lstrip("/")
image = d.get("Config", {}).get("Image", "")
labels = d.get("Config", {}).get("Labels") or {}
proj = labels.get("com.docker.compose.project", "")
svc = labels.get("com.docker.compose.service", "")
wdir = labels.get("com.docker.compose.project.working_dir", "")
dbus_m = "nein"
cfg_src = ""
for m in d.get("Mounts") or []:
    dest = m.get("Destination", "")
    src = m.get("Source", "")
    if "dbus" in dest or "dbus" in src:
        dbus_m = f"ja ({src} -> {dest})"
    if dest == "/config":
        cfg_src = src
print(f"NAME={name}")
print(f"IMAGE={image}")
print(f"PROJ={proj}")
print(f"SVC={svc}")
print(f"WDIR={wdir}")
print(f"DBUS={dbus_m}")
print(f"CONFIG={cfg_src}")
' 2>/dev/null || true)"

            c_name=""; c_image=""; c_proj=""; c_svc=""; c_wdir=""; c_dbus="unbekannt"; c_cfg=""
            while IFS= read -r line; do
                case "$line" in
                    NAME=*)   c_name="${line#NAME=}" ;;
                    IMAGE=*)  c_image="${line#IMAGE=}" ;;
                    PROJ=*)   c_proj="${line#PROJ=}" ;;
                    SVC=*)    c_svc="${line#SVC=}" ;;
                    WDIR=*)   c_wdir="${line#WDIR=}" ;;
                    DBUS=*)   c_dbus="${line#DBUS=}" ;;
                    CONFIG=*) c_cfg="${line#CONFIG=}" ;;
                esac
            done <<< "$c_info"

            echo -e "   Typ: ${BOLD}Docker-Container${NC}"
            echo "   Container:   ${c_name:-?} (${cid:0:12})"
            echo "   Image:       ${c_image:-?}"
            echo "   D-Bus-Mount: ${c_dbus}"
            if [[ -n "$c_wdir" ]]; then
                echo "   Compose:     Projekt='${c_proj}', Service='${c_svc}', Pfad='${c_wdir}'"
            fi
            if [[ -n "$c_cfg" ]]; then
                echo "   /config:     ${c_cfg}"
            fi

            is_ha=0
            shopt -s nocasematch
            if [[ "$c_image" == *home-assistant* || "$c_image" == *homeassistant* || \
                  "$c_name" == *homeassistant* || "$c_name" == *home-assistant* || \
                  "$cmd" == *homeassistant* ]]; then
                is_ha=1
            fi
            shopt -u nocasematch

            if (( is_ha == 1 )); then
                analyze_homeassistant "$cid" "$c_name" "$c_cfg"
                if [[ -n "$c_wdir" && -n "$c_svc" ]]; then
                    REMEDIATION_CMDS+=("# 1) Home-Assistant-Logs gezielt prüfen:")
                    REMEDIATION_CMDS+=("cd '${c_wdir}' && docker compose logs --tail=300 '${c_svc}' | grep -iE 'dbus|bluetooth|bleak|socket'")
                    REMEDIATION_CMDS+=("# 2) Home Assistant sofort neu starten (gibt D-Bus-Verbindungen frei):")
                    REMEDIATION_CMDS+=("cd '${c_wdir}' && docker compose restart '${c_svc}'")
                else
                    REMEDIATION_CMDS+=("# 1) Home-Assistant-Logs gezielt prüfen:")
                    REMEDIATION_CMDS+=("docker logs --tail=300 '${c_name}' 2>&1 | grep -iE 'dbus|bluetooth|bleak|socket'")
                    REMEDIATION_CMDS+=("# 2) Home Assistant sofort neu starten (gibt D-Bus-Verbindungen frei):")
                    REMEDIATION_CMDS+=("docker restart '${c_name}'")
                fi
                REMEDIATION_CMDS+=("# 3) Dauerhaft: betroffenes Plugin/HACS-Component aktualisieren oder in HA unter 'Einstellungen -> Geräte & Dienste' testweise deaktivieren.")
            else
                if [[ -n "$c_wdir" && -n "$c_svc" ]]; then
                    REMEDIATION_CMDS+=("# Container '${c_name}' neu starten:")
                    REMEDIATION_CMDS+=("cd '${c_wdir}' && docker compose restart '${c_svc}'")
                    REMEDIATION_CMDS+=("# Logs prüfen:")
                    REMEDIATION_CMDS+=("cd '${c_wdir}' && docker compose logs --tail=200 '${c_svc}' | grep -iE 'dbus|bluetooth|socket'")
                else
                    REMEDIATION_CMDS+=("# Container '${c_name}' neu starten:")
                    REMEDIATION_CMDS+=("docker restart '${c_name}'")
                    REMEDIATION_CMDS+=("# Logs prüfen:")
                    REMEDIATION_CMDS+=("docker logs --tail=200 '${c_name}' 2>&1 | grep -iE 'dbus|bluetooth|socket'")
                fi
            fi
        else
            unit="$(get_systemd_unit_for_pid "$pid")"
            if [[ -n "$unit" ]]; then
                echo -e "   Typ: ${BOLD}Systemd-Dienst${NC} (${unit})"
                REMEDIATION_CMDS+=("# Systemd-Dienst '${unit}' neu starten:")
                REMEDIATION_CMDS+=("sudo systemctl restart '${unit}'")
                REMEDIATION_CMDS+=("# Logs prüfen:")
                REMEDIATION_CMDS+=("sudo journalctl -u '${unit}' -n 50 --no-pager")
            else
                echo -e "   Typ: ${BOLD}Eigenständiger Prozess${NC}"
                REMEDIATION_CMDS+=("# Prozess ${pid} regulär beenden (bei eigenem Skript: D-Bus-Objekt außerhalb von Schleifen erzeugen!):")
                REMEDIATION_CMDS+=("sudo kill ${pid}")
                REMEDIATION_CMDS+=("# Nur falls er nicht reagiert:")
                REMEDIATION_CMDS+=("sudo kill -9 ${pid}")
            fi
        fi
    done
fi

# ==============================================================================
# 5. Kommandos zur Behebung & Kontrolle ausgeben
# ==============================================================================
section "5. Kommandos zur Behebung & Kontrolle"

if (( ${#REMEDIATION_CMDS[@]} > 0 )); then
    for line in "${REMEDIATION_CMDS[@]}"; do
        echo "  $line"
    done
    echo ""
fi

echo "  # Danach prüfen, ob der System-D-Bus wieder frei ist:"
echo "  sudo busctl list --system"
echo "  sudo journalctl -u dbus -n 20 --no-pager"
echo "  sudo $0"
echo ""
echo "  # Optionaler Notfall-Workaround (löst das Leck NICHT, nur zum Überbrücken):"
echo "  # /etc/dbus-1/system-local.conf anlegen mit <limit name=\"max_connections_per_user\">1024</limit>"
echo "  # danach: sudo systemctl reload dbus   (NICHT restart!)"
