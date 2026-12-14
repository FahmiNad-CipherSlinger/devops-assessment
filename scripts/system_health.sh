#!/usr/bin/env bash
#
# system_health.sh - Collect host health metrics and optionally warn on thresholds.
# Suitable for production servers; intended to be run via cron or systemd timer.
#
# Exit codes:
#   0 = healthy
#   1 = warning (one or more thresholds exceeded)
#   2 = critical (script error or unrecoverable condition)
#

set -euo pipefail

# Defaults
DISK_THRESHOLD=80
CPU_THRESHOLD=90
MEM_THRESHOLD=85
JSON_OUTPUT=false
LOG_FILE="${LOG_FILE:-health_log.txt}"
MAX_LOG_LINES=1000
SCRIPT_NAME="$(basename "$0")"

usage() {
    cat <<EOF
Usage: $SCRIPT_NAME [OPTIONS]

Collect CPU, memory, disk, load average and top processes.
Append a timestamped entry to ${LOG_FILE}.

Options:
  --disk N     Disk usage warning threshold percent (default: ${DISK_THRESHOLD})
  --cpu N      CPU usage warning threshold percent (default: ${CPU_THRESHOLD})
  --mem N      Memory usage warning threshold percent (default: ${MEM_THRESHOLD})
  --json       Output the report as JSON instead of human-readable text
  --help       Show this help message and exit

Exit codes:
  0  Healthy
  1  Warning (threshold exceeded)
  2  Critical / script error

Example:
  $SCRIPT_NAME --disk 85 --cpu 95 --mem 90
  $SCRIPT_NAME --json
EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        --disk)
            DISK_THRESHOLD="${2:-}"
            shift 2
            ;;
        --cpu)
            CPU_THRESHOLD="${2:-}"
            shift 2
            ;;
        --mem)
            MEM_THRESHOLD="${2:-}"
            shift 2
            ;;
        --json)
            JSON_OUTPUT=true
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

# Validate thresholds are integers 1-100
for val in "$DISK_THRESHOLD" "$CPU_THRESHOLD" "$MEM_THRESHOLD"; do
    if ! [[ "$val" =~ ^[0-9]+$ ]] || (( val < 1 || val > 100 )); then
        echo "ERROR: thresholds must be integers between 1 and 100" >&2
        exit 2
    fi
done

# ---- Collect metrics ----

# CPU usage (average over all cores, 1s sample)
cpu_usage() {
    # Prefer top if available for a quick sample; fall back to /proc/stat
    if command -v top >/dev/null 2>&1; then
        # GNU top
        top -bn1 | awk -F'[, ]+' '/Cpu\(s\)/ {print 100 - $8}' 2>/dev/null || \
        # BusyBox / other
        top -bn1 | awk '/CPU:/ {for(i=1;i<=NF;i++) if($i ~ /%id/) {gsub(/%id/,"",$i); print 100-$i; exit}}'
    else
        # /proc/stat fallback (single snapshot approximation)
        awk '/^cpu / {u=$2+$4; t=$2+$3+$4+$5; if (t>0) print (u/t)*100; else print 0}' /proc/stat
    fi
}

# Memory usage percent
mem_usage() {
    awk '/MemTotal/ {total=$2} /MemAvailable/ {avail=$2} END {if(total>0) printf "%.1f", (1-avail/total)*100; else print 0}' /proc/meminfo
}

# Disk usage for all mounted filesystems (exclude special fs)
disk_usage() {
    df -P -x tmpfs -x devtmpfs -x overlay -x squashfs 2>/dev/null | \
        awk 'NR>1 {gsub(/%/,"",$5); printf "%s %s\n", $6, $5}'
}

# Load average
load_avg() {
    awk '{print $1, $2, $3}' /proc/loadavg
}

# Top 5 processes by memory
top_processes() {
    ps -eo pid,user,%mem,rss,comm --sort=-%mem 2>/dev/null | head -n 6 | tail -n 5 || \
    ps aux --sort=-%mem 2>/dev/null | head -n 6 | tail -n 5
}

TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
CPU=$(cpu_usage | head -1 | tr -d ' %' || echo "0")
MEM=$(mem_usage || echo "0")
LOAD=$(load_avg || echo "0 0 0")
DISK_INFO=$(disk_usage || echo "")
TOP_PROCS=$(top_processes || echo "")

# Determine worst status
STATUS=0
WARNINGS=()

# CPU check
CPU_INT=${CPU%.*}
if (( CPU_INT >= CPU_THRESHOLD )); then
    WARNINGS+=("[WARNING] CPU usage ${CPU}% exceeds threshold ${CPU_THRESHOLD}%")
    STATUS=1
fi

# Memory check
MEM_INT=${MEM%.*}
if (( MEM_INT >= MEM_THRESHOLD )); then
    WARNINGS+=("[WARNING] Memory usage ${MEM}% exceeds threshold ${MEM_THRESHOLD}%")
    STATUS=1
fi

# Disk checks
while read -r mountpoint usage; do
    [[ -z "$mountpoint" ]] && continue
    if (( usage >= DISK_THRESHOLD )); then
        WARNINGS+=("[WARNING] Disk usage on ${mountpoint} is ${usage}% (threshold ${DISK_THRESHOLD}%)")
        STATUS=1
    fi
done <<< "$DISK_INFO"

# Build human-readable report
report() {
    echo "=== System Health Report @ ${TIMESTAMP} ==="
    echo "CPU Usage      : ${CPU}%"
    echo "Memory Usage   : ${MEM}%"
    echo "Load Average   : ${LOAD}"
    echo "Disk Usage     :"
    while read -r mp usg; do
        [[ -z "$mp" ]] && continue
        printf "  %-20s %s%%\n" "$mp" "$usg"
    done <<< "$DISK_INFO"
    echo "Top 5 processes by memory:"
    echo "$TOP_PROCS"
    if (( ${#WARNINGS[@]} > 0 )); then
        echo "---"
        for w in "${WARNINGS[@]}"; do
            echo "$w"
        done
    fi
}

# JSON report
json_report() {
    # Build disk array
    local disk_json="["
    local first=true
    while read -r mp usg; do
        [[ -z "$mp" ]] && continue
        if $first; then first=false; else disk_json+=","; fi
        disk_json+=$(printf '{"mount":"%s","usage_percent":%s}' "$mp" "$usg")
    done <<< "$DISK_INFO"
    disk_json+="]"

    # Escape top processes for JSON (simple)
    local procs_escaped
    procs_escaped=$(echo "$TOP_PROCS" | sed 's/"/\\"/g' | awk '{printf "%s\\n", $0}' | sed 's/\\n$//')

    cat <<EOF
{
  "timestamp": "${TIMESTAMP}",
  "cpu_percent": ${CPU},
  "memory_percent": ${MEM},
  "load_average": "${LOAD}",
  "disks": ${disk_json},
  "top_processes": "${procs_escaped}",
  "warnings": $(printf '%s\n' "${WARNINGS[@]+"${WARNINGS[@]}"}" | jq -R . | jq -s . 2>/dev/null || echo '[]'),
  "status": $STATUS
}
EOF
}

# Output
if $JSON_OUTPUT; then
    if command -v jq >/dev/null 2>&1; then
        json_report
    else
        # Minimal JSON without jq for warnings array
        echo "{\"timestamp\":\"${TIMESTAMP}\",\"cpu_percent\":${CPU},\"memory_percent\":${MEM},\"status\":${STATUS}}"
    fi
else
    report
fi

# Append to log (always human-readable for the log file)
{
    report
    echo ""
} >> "$LOG_FILE"

# Basic log rotation
if [[ -f "$LOG_FILE" ]]; then
    LINE_COUNT=$(wc -l < "$LOG_FILE" || echo 0)
    if (( LINE_COUNT > MAX_LOG_LINES )); then
        tail -n "$MAX_LOG_LINES" "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE"
    fi
fi

exit $STATUS
