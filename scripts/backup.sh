#!/bin/bash
# backup.sh - salin data bersih ke akun backupuser lewat rsync + SSH (tanpa password)
# Dijalankan sebagai: pipeline (oleh run_pipeline.sh / cron)
export PATH=/usr/local/bin:/usr/bin:/bin

BASE_DIR="${BASE_DIR:-/opt/data-pipeline}"
SRC="$BASE_DIR/data/clean/"
LOG="$BASE_DIR/logs/pipeline.log"
DEST_USER="backupuser"
DEST_HOST="127.0.0.1"
DEST_DIR="/home/backupuser/backup_data/"
SSH_KEY="$HOME/.ssh/id_ed25519"

log() { echo "$(date '+%F %T') [$1] [backup] $2" >> "$LOG"; }

if [ ! -d "$SRC" ] || [ -z "$(ls -A "$SRC" 2>/dev/null)" ]; then
    log WARN "folder data/clean kosong, tidak ada yang di-backup - backup gagal"
    exit 1
fi

log INFO "backup dimulai ke $DEST_USER@$DEST_HOST:$DEST_DIR"

if rsync -az --delete-after \
     -e "ssh -i $SSH_KEY -o BatchMode=yes -o StrictHostKeyChecking=accept-new" \
     "$SRC" "$DEST_USER@$DEST_HOST:$DEST_DIR" 2>>"$LOG"; then
    log INFO "backup berhasil"
    exit 0
else
    RC=$?
    log ERROR "backup gagal (kode rsync $RC)"
    exit "$RC"
fi
