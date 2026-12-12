#!/bin/bash
# make_dashboard.sh - buat halaman public/index.html (status ingest & backup,
# kondisi server, ringkasan data terbaru, cuplikan CSV, tombol unduh)
# Dijalankan sebagai: pipeline (dipanggil run_pipeline.sh)
export PATH=/usr/local/bin:/usr/bin:/bin

BASE_DIR="${BASE_DIR:-/opt/data-pipeline}"
LOG="$BASE_DIR/logs/pipeline.log"
CLEAN="$BASE_DIR/data/clean"
PUB="$BASE_DIR/public"
DL="$PUB/download"
OUT="$PUB/index.html"
TMP="$OUT.tmp"

mkdir -p "$DL"
chmod 755 "$PUB" "$DL"

esc() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

# Status tahap dari baris terakhir log yang memuat [tag] dan kata berhasil/gagal
status_tahap() {
    local tag="$1" line ts
    line=$(grep -F "[$tag]" "$LOG" 2>/dev/null | grep -E "berhasil|gagal|selesai|ERROR" | tail -n 1)
    if [ -z "$line" ]; then
        echo '<span class="na">Belum ada catatan</span>'
        return
    fi
    ts=$(echo "$line" | cut -d' ' -f1-2)
    if ! echo "$line" | grep -qE "ERROR|gagal"; then
        echo "<span class=\"ok\">OK pada $ts</span>"
    else
        echo "<span class=\"err\">GAGAL pada $ts</span>"
    fi
}

ST_INGEST=$(status_tahap ingest)
ST_CLEAN=$(status_tahap clean)
ST_BACKUP=$(status_tahap backup)

# Folder tanggal terbaru di data/clean (format YYYY-MM-DD)
LATEST=$(ls -1d "$CLEAN"/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/ 2>/dev/null | sort | tail -n 1)
LATEST=${LATEST%/}

DATA_HTML='<p class="na">Belum ada data bersih</p>'
if [ -n "$LATEST" ]; then
    TGL=$(basename "$LATEST")
    CSV=$(ls -1 "$LATEST"/*.csv 2>/dev/null | head -n 1)
    RINGKASAN="(tidak ada ringkasan.txt)"
    [ -f "$LATEST/ringkasan.txt" ] && RINGKASAN=$(esc < "$LATEST/ringkasan.txt")
    DATA_HTML="<p>Folder tanggal: <b>$TGL</b></p><pre>$RINGKASAN</pre>"
    if [ -n "$CSV" ]; then
        cp "$CSV" "$DL/data_terbaru.csv"
        chmod 644 "$DL/data_terbaru.csv"
        TABEL=$(head -n 11 "$CSV" | esc | awk -F',' '
            NR==1 { printf "<tr>"; for(i=1;i<=NF;i++) printf "<th>%s</th>", $i; print "</tr>"; next }
                  { printf "<tr>"; for(i=1;i<=NF;i++) printf "<td>%s</td>", $i; print "</tr>" }')
        BARIS=$(( $(wc -l < "$CSV") - 1 ))
        DATA_HTML="$DATA_HTML<p>File: $(basename "$CSV" | esc) ($BARIS baris data). Cuplikan 10 baris:</p>
<div class=\"scroll\"><table>$TABEL</table></div>
<p><a class=\"btn\" href=\"download/data_terbaru.csv\" download>Unduh CSV terbaru</a></p>"
    fi
fi

LOAD=$(cut -d' ' -f1-3 /proc/loadavg)
MEM=$(free -m | awk '/^Mem:/ {printf "%s MB terpakai dari %s MB", $3, $2}')
DISK=$(df -h / | awk 'NR==2 {printf "%s terpakai dari %s (%s)", $3, $2, $5}')
LOGTAIL=$(tail -n 10 "$LOG" 2>/dev/null | esc)

cat > "$TMP" << EOF
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="300">
<title>Data Portal - Dashboard Pipeline</title>
<style>
 body{font-family:system-ui,sans-serif;max-width:960px;margin:2em auto;padding:0 1em;color:#222}
 h1{margin-bottom:.2em} .sub{color:#666;margin-top:0}
 section{border:1px solid #ddd;border-radius:8px;padding:1em;margin:1em 0}
 .ok{color:#137333;font-weight:600} .err{color:#b3261e;font-weight:600} .na{color:#888}
 table{border-collapse:collapse;font-size:.9em} th,td{border:1px solid #ccc;padding:4px 8px}
 th{background:#f3f3f3} .scroll{overflow-x:auto}
 pre{background:#f7f7f7;padding:.8em;overflow-x:auto;font-size:.85em}
 .btn{display:inline-block;background:#1a5fb4;color:#fff;padding:.5em 1em;border-radius:6px;text-decoration:none}
</style>
</head>
<body>
<h1>Dashboard Data Pipeline</h1>
<p class="sub">Diperbarui: $(date '+%F %T') &middot; host: $(hostname)</p>

<section>
<h2>Status tahap</h2>
<table>
<tr><th>Tahap</th><th>Status terakhir</th></tr>
<tr><td>Pengambilan data (ingest)</td><td>$ST_INGEST</td></tr>
<tr><td>Pembersihan data (clean)</td><td>$ST_CLEAN</td></tr>
<tr><td>Backup ke backupuser</td><td>$ST_BACKUP</td></tr>
</table>
</section>

<section>
<h2>Kondisi server</h2>
<p>Beban CPU (1/5/15 menit): $LOAD<br>Memori: $MEM<br>Disk /: $DISK</p>
</section>

<section>
<h2>Data terbaru</h2>
$DATA_HTML
</section>

<section>
<h2>Log pipeline (10 baris terakhir)</h2>
<pre>$LOGTAIL</pre>
</section>
</body>
</html>
EOF

chmod 644 "$TMP"
mv -f "$TMP" "$OUT"
exit 0
