#!/bin/bash
# monitor_report.sh - rangkuman monitoring harian
export PATH=/usr/local/bin:/usr/bin:/bin
export LC_ALL=C
B="/opt/data-pipeline"
TGL=$(date +%F)
OUT="$B/data/clean/monitoring"
F="$OUT/rangkuman_$TGL.txt"
mkdir -p "$OUT" || exit 1
{
    echo "Rangkuman monitoring $TGL (dibuat $(date +%T))"
    awk -v t="$TGL" '
        /^=====/ { hari = ($2 == t); if (hari) n++ }
        hari && /^Beban CPU/ { if ($5+0 > cpu) cpu = $5+0 }
        hari && /^Mem:/ { if ($3+0 > mem) mem = $3+0 }
        END { printf "Sampel monitor : %d\nBeban CPU maks : %.2f\nMemori maks    : %d MB\n", n, cpu, mem }
    ' "$B/logs/resource.log"
    df -h / | awk 'NR==2 {print "Disk /         : " $5}'
    echo "Jumlah ERROR   : $(grep "^$TGL" "$B/logs/pipeline.log" | grep -cF '[ERROR]')"
    echo "Jumlah WARN    : $(grep "^$TGL" "$B/logs/pipeline.log" | grep -cF '[WARN]')"
    echo "--- ERROR terakhir ---"
    grep "^$TGL" "$B/logs/pipeline.log" | grep -F '[ERROR]' | tail -n 5
} > "$F"
cp "$B/logs/pipeline.log" "$OUT/pipeline_$TGL.log"
cat "$F"
