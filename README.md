# End-to-End Automated Data Pipeline & Self-Hosted Data Portal

**Mini Project Workshop Sistem Operasi dan Jaringan — PENS**

Pipeline data otomatis berbasis Bash di server Debian yang setiap jam mengambil data kualitas udara (PM2.5 dan PM10) untuk 5 daerah di Surabaya Raya, membersihkannya menjadi CSV, mem-backup-nya, lalu menampilkannya di dashboard web (Apache) yang juga dipublikasikan ke GitHub Pages.

🌐 **Dashboard publik:** https://frizqii.github.io/WSOJ-MINIPROJECT/

---

## Daftar Isi
1. [Tim](#tim)
2. [Arsitektur](#arsitektur)
3. [Struktur Repository](#struktur-repository)
4. [Alur Pipeline](#alur-pipeline)
5. [Sumber dan Format Data](#sumber-dan-format-data)
6. [Penjadwalan (Cron)](#penjadwalan-cron)
7. [Web Server dan Dashboard](#web-server-dan-dashboard)
8. [Monitoring, Log, dan Backup](#monitoring-log-dan-backup)
9. [Alur Kerja Git](#alur-kerja-git)
10. [Instalasi di Server](#instalasi-di-server)
11. [Keamanan](#keamanan)

---

## Tim

| Peran | Nama | Tanggung jawab |
|---|---|---|
| Data Engineer | [Muhammad Arif Fauzi Maulana] | `ingest.sh`, `clean.sh`, `clean_log.sh`: pengambilan dan pembersihan data |
| SysAdmin | [Syafira Kurnia Anisah] | Akun dan izin, Apache, cron, logrotate, `backup.sh`, `monitor.sh` |
| DevOps | Ahmad Fadzlan Rizqi | Repository, branching, Git hook, `publish_pages.sh`, GitHub Pages |

---

## Arsitektur

```mermaid
flowchart LR
    API[Open-Meteo API] -->|curl| I[ingest.sh]
    AL[Access log Apache] --> I
    I -->|JSON mentah| C[clean.sh]
    I --> CL[clean_log.sh]
    C -->|udara.csv + ringkasan| B[backup.sh]
    B -->|rsync + SSH| BK[(backupuser)]
    C --> D[make_dashboard.sh]
    CL --> D
    D -->|public/index.html| W[Apache :80]
    D --> P[publish_pages.sh]
    P -->|git push| GH[GitHub Pages]
    CR((cron)) -.-> R[run_pipeline.sh]
    R -.-> I
```

`run_pipeline.sh` adalah orkestrator yang menjalankan seluruh tahap secara berurutan. Semua skrip berjalan sebagai akun sistem `pipeline` di `/opt/data-pipeline`.

---

## Struktur Repository

```
WSOJ-MINIPROJECT/
├── scripts/
│   ├── run_pipeline.sh     # orkestrator: ingest → clean → clean_log → backup → dashboard
│   ├── ingest.sh           # Tahap 1: cek jaringan, unduh data API, salin access log
│   ├── clean.sh            # Tahap 2: JSON → CSV bersih + ringkasan, arsip data > 7 hari
│   ├── clean_log.sh        # access log Apache → CSV
│   ├── backup.sh           # rsync data bersih ke akun backupuser
│   ├── make_dashboard.sh   # membuat public/index.html
│   ├── monitor.sh          # catat CPU, memori, disk tiap 5 menit
│   ├── monitor_report.sh   # rangkuman monitoring harian
│   └── publish_pages.sh    # salin dashboard ke docs/ lalu push ke GitHub
├── config/
│   ├── crontab-pipeline.txt        # jadwal cron akun pipeline
│   ├── data-portal.conf            # VirtualHost Apache
│   └── logrotate-data-pipeline     # rotasi log mingguan
├── hooks/
│   └── post-merge          # jalankan pipeline setelah merge ke main
├── docs/                   # salinan dashboard untuk GitHub Pages (dibuat otomatis)
│   ├── index.html
│   └── download/data_terbaru.csv
└── .gitignore              # data/, logs/, public/, *.log, *.tmp
```

Struktur di server (`/opt/data-pipeline`) memiliki folder tambahan yang **tidak** di-push ke GitHub:

```
data/raw/YYYY-MM-DD/      # JSON mentah dan salinan access log
data/clean/YYYY-MM-DD/    # udara.csv dan ringkasan.txt
data/clean/akses/         # akses_YYYY-MM-DD.csv
data/clean/monitoring/    # rangkuman monitoring harian
data/archive/             # data_YYYY-MM-DD.tar.gz (lebih dari 7 hari)
logs/                     # pipeline.log, resource.log, cron.log
public/                   # dashboard yang disajikan Apache
```

---

## Alur Pipeline

| Tahap | Skrip | Proses | Kode keluar |
|---|---|---|---|
| 0 | `run_pipeline.sh` | Mengunci dengan `flock` agar tidak ada dua pipeline berjalan bersamaan | — |
| 1 | `ingest.sh` | Cek jaringan (`ping`, cadangan `nc` port 443), unduh API dengan `curl` (maks. 3 percobaan, jeda 20 detik), validasi 5 titik data dengan `jq`, salin access log | 1 = jaringan, 2 = data/API, 3 = folder/izin |
| 2 | `clean.sh` | `jq` → CSV, buang baris kosong, spasi, baris tidak valid, dan duplikat (`grep`, `sed`, `awk`, `sort \| uniq`), buat ringkasan, arsipkan data lebih dari 7 hari | 1 = tidak ada data mentah, 2 = CSV kosong, 3 = folder |
| 3 | `clean_log.sh` | Ambil entri access log hari ini → CSV (tanggal, jam, ip, metode, halaman, status, user) | 3 = log tidak terbaca |
| 4 | `backup.sh` | `rsync -az` lewat SSH key tanpa password ke `backupuser` | kode rsync |
| 5 | `make_dashboard.sh` | Membuat `public/index.html` dan `download/data_terbaru.csv` | — |

Jika satu tahap gagal (kode keluar bukan 0), pipeline berhenti, mencatat `ERROR` di `logs/pipeline.log`, dan tetap memperbarui dashboard agar status gagal terlihat.

Format log:
```
2026-12-15 09:00:03 [INFO] [ingest] Data udara berhasil diunduh: ...
```

---

## Sumber dan Format Data

- **Sumber:** [Open-Meteo Air Quality API](https://open-meteo.com/) (model CAMS), tanpa API key.
- **Lokasi:** Surabaya, Gresik, Sidoarjo, Mojokerto, Bangkalan.
- **Parameter:** `pm2_5` dan `pm10` (µg/m³), nilai per jam.

Contoh `udara.csv`:
```csv
waktu,kota,pm2_5,pm10
2026-12-15T06:00,Bangkalan,49.7,50.1
2026-12-15T06:00,Gresik,49.7,50.1
2026-12-15T06:00,Mojokerto,135.0,136.0
```

> **Catatan:** model CAMS beresolusi sekitar 45 km, sehingga daerah yang berdekatan (misalnya Gresik dan Bangkalan) dapat bernilai sama. Ini sifat data sumber, bukan kesalahan pipeline.

Kategori warna pada dashboard mengikuti batas ISPU (PermenLHK 14/2020). Karena nilainya per jam, kategori ini hanya indikasi, bukan ISPU resmi 24 jam.

---

## Penjadwalan (Cron)

Dipasang untuk akun `pipeline` dari `config/crontab-pipeline.txt`:

| Jadwal | Skrip | Keterangan |
|---|---|---|
| `*/5 * * * *` | `monitor.sh` | Tiap 5 menit |
| `0 * * * *` | `run_pipeline.sh` | Tiap jam, menit ke-0 |
| `*/10 * * * *` | `publish_pages.sh` | Tiap 10 menit |
| `55 23 * * *` | `monitor_report.sh` | Tiap hari pukul 23:55 |
| `@reboot sleep 60 && ...` | `run_pipeline.sh` | 60 detik setelah server menyala |

Semua keluaran cron (stdout dan stderr, `2>&1`) dicatat ke `logs/cron.log`.

---

## Web Server dan Dashboard

Apache menyajikan `/opt/data-pipeline/public` di port 80 (`config/data-portal.conf`):
- `Options -Indexes` membuat isi folder tidak bisa ditampilkan sebagai daftar file.
- File `.csv` dikirim dengan header `Content-Disposition: attachment` agar langsung diunduh.
- Log terpisah: `data-portal_access.log` dan `data-portal_error.log`.

Isi dashboard:
- Kartu status tahap ingest, clean, dan backup (OK atau GAGAL).
- Persentase pengukuran PM2.5 kategori Tidak Sehat.
- Grafik batang per daerah dan grafik tren PM2.5 per jam.
- Grafik kunjungan portal per status HTTP.
- Kondisi server: memori, disk, beban CPU.
- Tabel data terbaru, tombol unduh CSV, dan 10 baris log terakhir.
- Halaman otomatis dimuat ulang setiap 5 menit.

**GitHub Pages:** `publish_pages.sh` menyalin dashboard ke `docs/`, mengubah tautan absolut menjadi relatif, lalu menambahkan banner *"Server sedang offline"* jika data lebih dari 2 jam tidak diperbarui. Commit hanya dibuat jika ada perubahan, dengan pesan `update dashboard <waktu>`.

---

## Monitoring, Log, dan Backup

| Komponen | Lokasi | Keterangan |
|---|---|---|
| Log pipeline | `logs/pipeline.log` | Semua tahap, level INFO/WARN/ERROR |
| Log sumber daya | `logs/resource.log` | Hasil `monitor.sh` tiap 5 menit |
| Rangkuman harian | `data/clean/monitoring/` | CPU dan memori maksimum, jumlah ERROR/WARN |
| Rotasi log | `/etc/logrotate.d/data-pipeline` | Mingguan, simpan 4 versi, dikompres |
| Backup | `backupuser@127.0.0.1:~/backup_data/` | `rsync` lewat SSH key, `--delete-after` |
| Arsip | `data/archive/` | Data lebih dari 7 hari dikemas `.tar.gz` |

---

## Alur Kerja Git

| Branch | Fungsi |
|---|---|
| `main` | Versi stabil yang berjalan di server |
| `dev` | Tempat penggabungan dan pengujian fitur |
| `feature/*` | Satu branch per fitur (integrasi, log, monitoring, dashboard, grafik, dokumentasi) |

Alur: `feature/*` → merge ke `dev` → rilis (merge) ke `main`.

**Hook `post-merge`:** setiap ada merge ke `main` di server, hook menjalankan `ingest`, `clean`, `clean_log`, dan `make_dashboard`, lalu push ke GitHub. Hook tidak aktif otomatis dari repo, sehingga perlu diaktifkan di server (lihat langkah instalasi).

---

## Instalasi di Server

Diuji pada Debian.

```bash
# 1. Paket yang dibutuhkan
sudo apt update
sudo apt install -y apache2 git curl jq rsync netcat-openbsd python3 logrotate

# 2. Akun dan folder
sudo useradd -r -m -s /bin/bash pipeline
sudo usermod -aG adm pipeline              # agar bisa membaca /var/log/apache2
sudo git clone https://github.com/FRIZQII/WSOJ-MINIPROJECT.git /opt/data-pipeline
sudo mkdir -p /opt/data-pipeline/{data,logs,public}
sudo chown -R pipeline:pipeline /opt/data-pipeline
sudo chmod +x /opt/data-pipeline/scripts/*.sh /opt/data-pipeline/hooks/post-merge

# 3. Web server
sudo cp /opt/data-pipeline/config/data-portal.conf /etc/apache2/sites-available/
sudo a2enmod headers
sudo a2ensite data-portal
sudo a2dissite 000-default
sudo systemctl reload apache2

# 4. Cron dan logrotate
sudo crontab -u pipeline /opt/data-pipeline/config/crontab-pipeline.txt
sudo cp /opt/data-pipeline/config/logrotate-data-pipeline /etc/logrotate.d/data-pipeline

# 5. Git hook
sudo -u pipeline git -C /opt/data-pipeline config core.hooksPath hooks

# 6. Backup (SSH key tanpa password ke backupuser)
sudo useradd -m backupuser
sudo -u pipeline ssh-keygen -t ed25519 -N "" -f /home/pipeline/.ssh/id_ed25519
# salin isi id_ed25519.pub ke /home/backupuser/.ssh/authorized_keys

# 7. Uji coba manual
sudo -u pipeline /opt/data-pipeline/scripts/run_pipeline.sh
tail /opt/data-pipeline/logs/pipeline.log
```

Agar `publish_pages.sh` bisa push tanpa login, akun `pipeline` membutuhkan kredensial GitHub (SSH key yang didaftarkan di GitHub, atau Personal Access Token yang disimpan di credential helper). Kredensial **tidak** disimpan di repository.

---

## Keamanan

- Pipeline berjalan sebagai akun sistem `pipeline`, bukan root.
- Token dan password tidak disimpan di repository. Data mentah dan log dikecualikan lewat `.gitignore`.
- Backup memakai SSH key dengan `BatchMode=yes`, tanpa password tersimpan.
- Apache tidak menampilkan daftar isi folder (`-Indexes`).
- Halaman dashboard di-escape (`&`, `<`, `>`) sebelum menampilkan isi log dan CSV.
