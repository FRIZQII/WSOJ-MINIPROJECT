#!/bin/bash
# ingest.sh - Tahap 1: cek jaringan, lalu ambil data mentah

export PATH=/usr/local/bin:/usr/bin:/bin

BASE_DIR="/opt/data-pipeline"
TODAY=$(date +%F)
JAM=$(date +%H%M%S)
RAW_DIR="$BASE_DIR/data/raw/$TODAY"
LOG_FILE="$BASE_DIR/logs/pipeline.log"
API_HOST="air-quality-api.open-meteo.com"
API_URL="https://${API_HOST}/v1/air-quality?latitude=-7.25,-7.16,-7.45,-7.47,-7.05&longitude=112.75,112.65,112.72,112.43,112.74&current=pm2_5,pm10&timezone=Asia/Jakarta"
APACHE_LOG="/var/log/apache2/access.log"

log() {
    echo "$(date '+%F %T') [$1] [ingest] $2" >> "$LOG_FILE"
}

cek_jaringan() {
    if ping -c 2 -W 3 "$API_HOST" > /dev/null 2>&1; then
        log INFO "Ping ke $API_HOST dibalas"
        return 0
    fi
    log WARN "Ping tidak dibalas, mencoba nc ke port 443"
    if nc -z -w 5 "$API_HOST" 443 > /dev/null 2>&1; then
        log INFO "Port 443 di $API_HOST terbuka"
        return 0
    fi
    return 1
}

log INFO "Ingest dimulai"

mkdir -p "$RAW_DIR" || { log ERROR "Tidak bisa membuat folder $RAW_DIR"; exit 3; }

# Jaringan kadang putus-sambung, jadi cek jaringan dan unduh dicoba ulang
PERCOBAAN=3   # jumlah percobaan
JEDA=20       # detik antar percobaan

coba=1
until cek_jaringan; do
    if [ "$coba" -ge "$PERCOBAAN" ]; then
        log ERROR "Jaringan tidak tersedia setelah $PERCOBAAN percobaan, pengambilan data dibatalkan"
        exit 1
    fi
    log WARN "Jaringan belum tersedia (percobaan $coba/$PERCOBAAN), coba lagi dalam ${JEDA} detik"
    coba=$((coba + 1))
    sleep "$JEDA"
done

OUT="$RAW_DIR/udara_${JAM}.json"
coba=1
while :; do
    KODE=$(curl -sS -m 30 -o "$OUT" -w "%{http_code}" "$API_URL" 2>/dev/null)
    [ "$KODE" = "200" ] && break
    if [ "$coba" -ge "$PERCOBAAN" ]; then
        log ERROR "Unduh API tidak berhasil setelah $PERCOBAAN percobaan, kode HTTP $KODE"
        rm -f "$OUT"
        exit 2
    fi
    log WARN "Unduh API gagal, kode HTTP $KODE (percobaan $coba/$PERCOBAAN), coba lagi dalam ${JEDA} detik"
    coba=$((coba + 1))
    sleep "$JEDA"
done

if ! jq -e 'type=="array" and length==5' "$OUT" > /dev/null 2>&1; then
    log ERROR "Isi data tidak sesuai, bukan 5 titik"
    rm -f "$OUT"
    exit 2
fi
log INFO "Data udara berhasil diunduh: $OUT"

ALOG="$RAW_DIR/access_${JAM}.log"
if [ -r "$APACHE_LOG" ]; then
    cp "$APACHE_LOG" "$ALOG"
    log INFO "Access log Apache disalin: $ALOG ($(wc -l < "$ALOG") baris)"
else
    log ERROR "Access log tidak bisa dibaca: $APACHE_LOG"
    exit 3
fi

log INFO "Ingest selesai"
exit 0
