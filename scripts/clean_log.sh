#!/bin/bash
# clean_log.sh - ubah access log Apache menjadi CSV bersih
export PATH=/usr/local/bin:/usr/bin:/bin
export LC_ALL=C

BASE_DIR="/opt/data-pipeline"
OUT_DIR="$BASE_DIR/data/clean/akses"
CSV="$OUT_DIR/akses_$(date +%F).csv"

log() { echo "$(date '+%F %T') [$1] [clean_log] $2" >> "$BASE_DIR/logs/pipeline.log"; }

mkdir -p "$OUT_DIR" || { log ERROR "Tidak bisa membuat $OUT_DIR"; exit 3; }

FILES=()
for f in /var/log/apache2/access.log /var/log/apache2/data-portal_access.log; do
    [ -r "$f" ] && FILES+=("$f")
done
[ ${#FILES[@]} -gt 0 ] || { log ERROR "Access log tidak bisa dibaca"; exit 3; }

{
    echo "tanggal,jam,ip,metode,halaman,status,user"
    cat "${FILES[@]}" | grep -F "[$(date +%d/%b/%Y):" \
        | awk -v tgl="$(date +%F)" '$9 ~ /^[0-9][0-9][0-9]$/ {
            halaman = $7
            gsub(/,/, "%2C", halaman)
            print tgl "," substr($4, 14, 8) "," $1 "," substr($6, 2) "," halaman "," $9 "," $3
        }' | sort
} > "$CSV"

log INFO "Pembersihan log selesai: $CSV ($(( $(wc -l < "$CSV") - 1 )) baris)"
exit 0
