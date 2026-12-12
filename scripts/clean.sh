#!/bin/bash
# clean.sh - Tahap 2: ubah JSON mentah menjadi CSV bersih dan ringkasan

export PATH=/usr/local/bin:/usr/bin:/bin
export LC_ALL=C

BASE_DIR="/opt/data-pipeline"
TODAY=$(date +%F)
RAW_DIR="$BASE_DIR/data/raw/$TODAY"
CLEAN_DIR="$BASE_DIR/data/clean/$TODAY"
ARCH_DIR="$BASE_DIR/data/archive"
LOG_FILE="$BASE_DIR/logs/pipeline.log"
CSV="$CLEAN_DIR/udara.csv"
RINGKAS="$CLEAN_DIR/ringkasan.txt"
KEEP_DAYS=7

JQ_FILTER='["Surabaya","Gresik","Sidoarjo","Mojokerto","Bangkalan"] as $k | to_entries[] | "\(.value.current.time),\($k[.key]),\(.value.current.pm2_5),\(.value.current.pm10)"'

log() {
    echo "$(date '+%F %T') [$1] [clean] $2" >> "$LOG_FILE"
}

arsipkan_lama() {
    local batas tgl dir bahan
    batas=$(date -d "$KEEP_DAYS days ago" +%F)
    for dir in "$BASE_DIR"/data/raw/*/; do
        [ -d "$dir" ] || continue
        tgl=$(basename "$dir")
        [[ "$tgl" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue
        [[ "$tgl" < "$batas" ]] || continue
        bahan=("raw/$tgl")
        [ -d "$BASE_DIR/data/clean/$tgl" ] && bahan+=("clean/$tgl")
        if tar -czf "$ARCH_DIR/data_${tgl}.tar.gz" -C "$BASE_DIR/data" "${bahan[@]}"; then
            rm -r "$BASE_DIR/data/raw/$tgl"
            [ -d "$BASE_DIR/data/clean/$tgl" ] && rm -r "$BASE_DIR/data/clean/$tgl"
            log INFO "Arsip dibuat: data_${tgl}.tar.gz"
        else
            log ERROR "Gagal mengarsipkan data tanggal $tgl"
        fi
    done
}

log INFO "Pembersihan dimulai"

if ! ls "$RAW_DIR"/udara_*.json > /dev/null 2>&1; then
    log ERROR "Tidak ada data mentah di $RAW_DIR"
    exit 1
fi

mkdir -p "$CLEAN_DIR" || { log ERROR "Tidak bisa membuat folder $CLEAN_DIR"; exit 3; }

TMP=$(mktemp)
for f in "$RAW_DIR"/udara_*.json; do
    jq -r "$JQ_FILTER" "$f" >> "$TMP" 2>/dev/null || log WARN "Gagal membaca $f"
done

{
    echo "waktu,kota,pm2_5,pm10"
    grep -v '^$' "$TMP" \
        | sed 's/[[:space:]]*$//' \
        | awk -F, 'NF==4 && $3 ~ /^[0-9.]+$/ && $4 ~ /^[0-9.]+$/' \
        | sort | uniq
} > "$CSV"
rm -f "$TMP"

JML=$(( $(wc -l < "$CSV") - 1 ))
if [ "$JML" -lt 1 ]; then
    log ERROR "CSV bersih kosong, data mentah tidak valid"
    exit 2
fi

awk -F, -v tgl="$TODAY" '
NR > 1 {
    n[$2]++; s25[$2] += $3; s10[$2] += $4
    if (!($2 in mx) || $3 > mx[$2]) mx[$2] = $3
    tn++; t25 += $3; t10 += $4
}
END {
    printf "Ringkasan data kualitas udara tanggal %s\n", tgl
    printf "Jumlah baris data : %d\n", tn
    printf "Rata-rata PM2.5   : %.1f ug/m3 (semua daerah)\n", t25 / tn
    printf "Rata-rata PM10    : %.1f ug/m3 (semua daerah)\n", t10 / tn
    printf "\nPer daerah (pengukuran, rata-rata PM2.5, rata-rata PM10, PM2.5 tertinggi):\n"
    split("Surabaya,Gresik,Sidoarjo,Mojokerto,Bangkalan", urut, ",")
    for (i = 1; i <= 5; i++)
        if (urut[i] in n)
            printf "- %-10s %d, %.1f, %.1f, %.1f\n", urut[i], n[urut[i]], s25[urut[i]]/n[urut[i]], s10[urut[i]]/n[urut[i]], mx[urut[i]]
    printf "\nCatatan: data berasal dari model CAMS beresolusi sekitar 45 km, sehingga daerah yang berdekatan dapat bernilai sama.\n"
}' "$CSV" > "$RINGKAS"

log INFO "CSV bersih dibuat: $CSV ($JML baris)"

arsipkan_lama

log INFO "Pembersihan selesai"
exit 0
