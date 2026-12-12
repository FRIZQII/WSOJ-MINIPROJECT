#!/bin/bash
# run_pipeline.sh - orkestrator: ingest -> clean -> backup -> dashboard
# Dijalankan sebagai: pipeline (cron). flock mencegah dua run bersamaan.
export PATH=/usr/local/bin:/usr/bin:/bin

BASE_DIR="${BASE_DIR:-/opt/data-pipeline}"
SC="$BASE_DIR/scripts"
LOG="$BASE_DIR/logs/pipeline.log"

log() { echo "$(date '+%F %T') [$1] [run] $2" >> "$LOG"; }

exec 9>"$BASE_DIR/logs/.pipeline.lock"
flock -n 9 || { log WARN "run sebelumnya masih berjalan, dilewati"; exit 0; }

log INFO "pipeline dimulai"

# ingest.sh dan clean.sh = skrip Data Engineer
for s in ingest.sh clean.sh clean_log.sh backup.sh; do
    if [ ! -x "$SC/$s" ]; then
        log ERROR "skrip $s tidak ada / tidak executable, pipeline gagal"
        "$SC/make_dashboard.sh"
        exit 1
    fi
    "$SC/$s"
    RC=$?
    if [ "$RC" -ne 0 ]; then
        log ERROR "tahap $s gagal (kode $RC), pipeline dihentikan"
        "$SC/make_dashboard.sh"
        exit 1
    fi
done

"$SC/make_dashboard.sh"
log INFO "pipeline selesai"
exit 0
