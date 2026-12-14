#!/bin/bash
set -e
REPO=/opt/data-pipeline
CONF=/etc/apache2/sites-enabled/data-portal.conf
WEB=$(grep -i "^\s*DocumentRoot" "$CONF" 2>/dev/null | awk '{print $2}' | tr -d '"' | head -1)
[ -f "$WEB/index.html" ] || WEB=$REPO/public
cd "$REPO"
git pull --rebase --autostash -q || true
rm -rf docs
mkdir -p docs
cp -rL "$WEB"/. docs/
if [ -d "$REPO/public/download" ]; then
  mkdir -p docs/download
  cp -rL "$REPO/public/download"/. docs/download/
fi
touch docs/.nojekyll
TS=$(date -r "$WEB/index.html" -Iseconds)
python3 - docs/index.html "$TS" <<'PY'
import sys, re
path, ts = sys.argv[1], sys.argv[2]
html = open(path, encoding="utf-8").read()
html = re.sub(r'(href|src)="/(?!/)', r'\1="./', html)
banner = """<div id="stale" style="display:none;position:fixed;top:0;left:0;right:0;z-index:9999;background:#fde68a;color:#000;padding:10px;text-align:center;font-family:sans-serif"></div>
<script>
var upd = new Date("__TS__");
var jam = (Date.now() - upd) / 36e5;
if (jam > 2) {
  var el = document.getElementById("stale");
  el.style.display = "block";
  el.textContent = "Server sedang offline. Data terakhir diperbarui " + Math.floor(jam) + " jam lalu (" + upd.toLocaleString("id-ID") + ").";
}
</script>
""".replace("__TS__", ts)
html = html.replace("</body>", banner + "</body>", 1)
open(path, "w", encoding="utf-8").write(html)
PY
git add -A -f docs
if git diff --cached --quiet; then echo "Tidak ada perubahan"; exit 0; fi
git commit -q -m "update dashboard $TS"
git push -q
echo "Dashboard terkirim ke GitHub"
