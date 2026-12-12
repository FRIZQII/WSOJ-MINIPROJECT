#!/bin/bash
# monitor.sh - catat kondisi server (CPU, memori, disk, proses teratas) ke resource.log
# Dijalankan sebagai: pipeline (cron tiap 5 menit)
export PATH=/usr/local/bin:/usr/bin:/bin

BASE_DIR="${BASE_DIR:-/opt/data-pipeline}"
RLOG="$BASE_DIR/logs/resource.log"

{
    echo "===== $(date '+%F %T') ====="
    echo "Beban CPU (1/5/15 menit): $(cut -d' ' -f1-3 /proc/loadavg)"
    echo "--- Memori (MB) ---"
    free -m
    echo "--- Disk ---"
    df -h / "$BASE_DIR"
    echo "--- 5 proses teratas (CPU) ---"
    ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu | head -n 6
    echo
} >> "$RLOG" 2>&1

exit 0
