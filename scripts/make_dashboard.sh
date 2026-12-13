#!/bin/bash
# make_dashboard.sh - buat public/index.html (status, kondisi server, grafik, data terbaru)
# Dijalankan sebagai: pipeline
export PATH=/usr/local/bin:/usr/bin:/bin
export LC_ALL=C

BASE_DIR="${BASE_DIR:-/opt/data-pipeline}"
LOG="$BASE_DIR/logs/pipeline.log"
CLEAN="$BASE_DIR/data/clean"
PUB="$BASE_DIR/public"
DL="$PUB/download"
OUT="$PUB/index.html"
TMP="$OUT.tmp"
JUDUL="Pantau Udara Surabaya Raya"   # ganti judul di sini

mkdir -p "$DL"
chmod 755 "$PUB" "$DL"

esc() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

kartu() {  # $1 = tag log, $2 = judul
    local line kelas=na isi="Belum ada catatan"
    line=$(grep -F "[$1]" "$LOG" 2>/dev/null | grep -E "berhasil|gagal|selesai|ERROR" | tail -n 1)
    if [ -n "$line" ]; then
        if echo "$line" | grep -qE "ERROR|gagal"; then kelas=err; isi="GAGAL"; else kelas=ok; isi="OK"; fi
        isi="$isi<small>$(echo "$line" | cut -d' ' -f1-2)</small>"
    fi
    echo "<div class=\"card $kelas\"><span>$2</span><b>$isi</b></div>"
}

meter() {  # $1 = judul, $2 = persen, $3 = keterangan
    echo "<div class=\"meter\"><span>$1: $3</span><div><i style=\"width:$2%\"></i></div></div>"
}

LATEST=$(ls -1d "$CLEAN"/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/ 2>/dev/null | sort | tail -n 1)
CSV="${LATEST}udara.csv"

GRAFIK='<p class="na">Belum ada data bersih</p>'
TREN="$GRAFIK"
TABEL=""
RINGKASAN="(tidak ada ringkasan)"
if [ -n "$LATEST" ] && [ -f "$CSV" ]; then
    cp "$CSV" "$DL/data_terbaru.csv"; chmod 644 "$DL/data_terbaru.csv"
    [ -f "${LATEST}ringkasan.txt" ] && RINGKASAN=$(esc < "${LATEST}ringkasan.txt")

    # Grafik batang: pengukuran terbaru per kota
    GRAFIK=$(awk -F, 'function kl(v,a,b){ return v<=a?"baik":(v<=b?"sedang":"bad") }
      NR>1 { if (!($2 in p)) k[++n]=$2; p[$2]=$3; q[$2]=$4; if ($3>m) m=$3; if ($4>m) m=$4 }
      END { if (m<=0) m=1
        for (i=1;i<=n;i++) { c=k[i]
          printf "<div class=\"row\"><span>%s</span><div><div class=\"bar\"><i class=\"%s\" style=\"width:%.1f%%\"></i><em>PM2.5: %s</em></div><div class=\"bar\"><i class=\"%s\" style=\"width:%.1f%%\"></i><em>PM10: %s</em></div></div></div>\n", c, kl(p[c],15.5,55.4), p[c]*80/m, p[c], kl(q[c],50,150), q[c]*80/m, q[c] } }' "$CSV")
    BURUK=$(awk -F, 'NR>1 { n++; if ($3>55.4) b++ } END { if (n) printf "%d", b*100/n + 0.5; else print 0 }' "$CSV")

    # Grafik garis: rata-rata PM2.5 semua kota per jam
    TREN=$(awk -F, 'NR>1 { if (!($1 in s)) t[++n]=$1; s[$1]+=$3; c[$1]++ }
      END { for (i=1;i<=n;i++) { v[i]=s[t[i]]/c[t[i]]; if (v[i]>m) m=v[i] }
        if (m<=0) m=1
        print "<svg viewBox=\"0 0 600 220\" role=\"img\" aria-label=\"Tren PM2.5\">"
        for (i=1;i<=n;i++) { x[i]=(n==1)?300:40+(i-1)*520/(n-1); y[i]=180-v[i]*140/m; p=p x[i] "," y[i] " " }
        printf "<polyline points=\"%s\" fill=\"none\" stroke=\"#2563eb\" stroke-width=\"3\"/>\n", p
        step=int(n/8)+1
        for (i=1;i<=n;i++) { printf "<circle cx=\"%.1f\" cy=\"%.1f\" r=\"4\" fill=\"#2563eb\"/>\n", x[i], y[i]
          if ((i-1)%step==0) printf "<text x=\"%.1f\" y=\"%.1f\">%.1f</text><text x=\"%.1f\" y=\"205\">%s</text>\n", x[i], y[i]-10, v[i], x[i], substr(t[i],12,5) }
        print "</svg>" }' "$CSV")

    TABEL=$( { head -n 1 "$CSV"; tail -n +2 "$CSV" | tail -n 10; } | esc | awk -F, '
      { tag=(NR==1)?"th":"td"; printf "<tr>"
        for(i=1;i<=NF;i++) { c=""; if (NR>1 && ((i==3 && $i>55.4) || (i==4 && $i>150))) c=" class=\"merah\""
          printf "<%s%s>%s</%s>", tag, c, $i, tag }
        print "</tr>" }')
fi

# Grafik status HTTP dari access log yang sudah dibersihkan
AKSES=$(ls -1 "$CLEAN"/akses/akses_*.csv 2>/dev/null | sort | tail -n 1)
HTTP='<p class="na">Belum ada kunjungan hari ini</p>'
if [ -n "$AKSES" ] && [ "$(wc -l < "$AKSES")" -gt 1 ]; then
    HTTP=$(awk -F, 'NR>1 && $6 ~ /^[0-9]+$/ { n[$6]++ }
      END { for (s in n) if (n[s]>m) m=n[s]
        for (s in n) printf "<div class=\"row\"><span>HTTP %s</span><div><div class=\"bar\"><i class=\"%s\" style=\"width:%.1f%%\"></i><em>%d</em></div></div></div>\n", s, (s<400?"p25":"bad"), n[s]*80/m, n[s] }' "$AKSES" | sort)
fi

LOAD=$(cut -d' ' -f1-3 /proc/loadavg)
MEMP=$(free -m | awk '/^Mem:/ {printf "%d", $3*100/$2}')
MEMT=$(free -m | awk '/^Mem:/ {printf "%s / %s MB", $3, $2}')
DISKP=$(df -P / | awk 'NR==2 {sub("%","",$5); print $5}')
LOGTAIL=$(tail -n 10 "$LOG" 2>/dev/null | esc)

cat > "$TMP" << EOF
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="300">
<title>$JUDUL</title>
<style>
 body{font-family:system-ui,sans-serif;margin:0;color:#1f2937;background:#dbeafe url("data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 1200 260' preserveAspectRatio='none'><path fill='%2393b4c8' d='M0 200L200 60L340 170L520 20L720 180L900 80L1200 190V260H0Z'/><path fill='%23496a81' d='M0 260V210H60V170H100V210H150V150H175V130H190V150H215V210H300V185H360V220H470V160H520V200H560V140H600V220H720V180H790V215H880V150H905V120H915V150H940V215H1040V175H1100V205H1200V260Z'/></svg>") no-repeat fixed bottom/100% 45vh}
 header{background:linear-gradient(120deg,#1e3a8a,#0d9488);color:#fff;padding:24px}
 header h1{margin:0} header p{margin:6px 0 0;opacity:.85}
 main{max-width:1000px;margin:auto;padding:16px}
 section,.card{background:#fff;border-radius:12px;box-shadow:0 2px 8px #0001}
 section{padding:18px;margin:16px 0} h2{margin-top:0;font-size:1.1em}
 .cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:12px}
 .card{padding:14px;border-top:5px solid #9ca3af} .card b{display:block;font-size:1.6em}
 .card small{display:block;font-size:.45em;font-weight:400;color:#6b7280}
 .card.ok{border-color:#16a34a} .ok b{color:#16a34a} .card.err{border-color:#dc2626} .err b{color:#dc2626}
 .row{display:flex;gap:10px;margin:8px 0;align-items:center} .row span{width:90px} .row>div{flex:1}
 .row i,.meter i{display:block;font-style:normal;border-radius:4px}
 .bar{display:flex;align-items:center;gap:8px;margin:3px 0} .bar i{flex:none;height:18px;min-width:3px}
 .bar em{font-style:normal;font-size:.8em;white-space:nowrap;color:#374151}
 .baik{background:#16a34a} .sedang{background:#2563eb}
 td.merah{color:#dc2626;font-weight:700} .buruk{display:flex;gap:16px;align-items:center;border-left:8px solid #dc2626} .buruk b{font-size:2.6em;color:#dc2626}
 .ket i{display:inline-block;width:14px;height:14px;border-radius:3px;margin:0 4px 0 12px;vertical-align:middle}
 .p25{background:#2563eb} .p10{background:#0d9488} .bad{background:#dc2626}
 .meter{margin:10px 0} .meter>div{background:#e5e7eb;border-radius:4px} .meter i{height:10px;background:#0d9488}
 svg{width:100%;height:auto} svg text{font-size:12px;text-anchor:middle;fill:#374151}
 table{border-collapse:collapse;width:100%;font-size:.9em} th,td{border-bottom:1px solid #e5e7eb;padding:6px;text-align:left}
 .scroll{overflow-x:auto} pre{background:#111827;color:#d1d5db;padding:12px;border-radius:8px;overflow-x:auto;font-size:.8em}
 .btn{display:inline-block;background:#1e3a8a;color:#fff;padding:9px 16px;border-radius:8px;text-decoration:none}
 .na{color:#9ca3af}
</style>
</head>
<body>
<header><h1>$JUDUL</h1><p>Kualitas udara 5 daerah &middot; diperbarui $(date '+%F %T') &middot; host: $(hostname)</p></header>
<main>
<div class="cards">
$(kartu ingest "Pengambilan data")
$(kartu clean "Pembersihan data")
$(kartu backup "Backup")
</div>
<section class="buruk"><b>${BURUK:-0}%</b><span>pengukuran PM2.5 hari ini berada di kategori Tidak Sehat atau lebih buruk</span></section>
<section><h2>Pengukuran terbaru per daerah, &micro;g/m&sup3;</h2>$GRAFIK
<p class="ket"><i class="baik"></i>Baik <i class="sedang"></i>Sedang <i class="bad"></i>Tidak Sehat atau lebih buruk</p>
<p class="na">Batas kategori mengikuti ISPU (PermenLHK 14/2020). Nilai per jam, jadi hanya indikasi, bukan ISPU resmi 24 jam.</p></section>
<section><h2>Tren rata-rata PM2.5 per jam hari ini</h2>$TREN</section>
<section><h2>Kunjungan portal menurut status HTTP</h2>$HTTP</section>
<section><h2>Kondisi server</h2>
$(meter Memori "$MEMP" "$MEMT")
$(meter "Disk /" "$DISKP" "$DISKP%")
<p>Beban CPU (1/5/15 menit): $LOAD</p></section>
<section><h2>Data terbaru</h2><pre>$RINGKASAN</pre><div class="scroll"><table>$TABEL</table></div>
<p><a class="btn" href="download/data_terbaru.csv" download>Unduh CSV terbaru</a></p>
<p class="na">Sumber data: Open-Meteo.com (model CAMS)</p></section>
<section><h2>Log pipeline (10 baris terakhir)</h2><pre>$LOGTAIL</pre></section>
</main>
</body>
</html>
EOF

chmod 644 "$TMP"
mv -f "$TMP" "$OUT"
exit 0
