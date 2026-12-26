#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
[[ "$PORT" =~ ^[0-9]+$ ]] && (( PORT > 0 && PORT < 65536 )) || { echo "Invalid PORT: $PORT" >&2; exit 1; }

run() { /usr/bin/time -p "$@"; }
STATIC_DIR="$PROJECT_DIR/dist"

if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    run npm ci --no-audit --no-fund
  else
    run npm install --no-audit --no-fund
  fi
  if run node -e 'const p=require(process.argv[1]); process.exit(p.scripts?.build ? 0 : 1)' "$PROJECT_DIR/package.json"; then
    run npm run build
  elif [[ ! -f "$STATIC_DIR/index.html" ]]; then
    echo 'package.json has no build script and dist/index.html is missing.' >&2
    exit 1
  fi
elif [[ -f "$PROJECT_DIR/public/index.html" ]]; then
  run mkdir -p "$STATIC_DIR"
  run cp -a "$PROJECT_DIR/public/." "$STATIC_DIR/"
elif [[ -f "$PROJECT_DIR/index.html" ]]; then
  run mkdir -p "$STATIC_DIR"
  # Treat dist as generated output; leave repository metadata and tooling out of it.
  run tar -C "$PROJECT_DIR" \
    --exclude='./.git' --exclude='./.agents' --exclude='./.omgithub' \
    --exclude='./.github' --exclude='./node_modules' --exclude='./dist' \
    --exclude='./start.sh' --exclude='./capture.sh' --exclude='./startup.sh' \
    -cf - . | run tar -C "$STATIC_DIR" -xf -
elif [[ ! -f "$STATIC_DIR/index.html" ]]; then
  echo 'No static app source or built dist/index.html was found; add a project build before starting.' >&2
  exit 1
fi

[[ -f "$STATIC_DIR/index.html" ]] || { echo "Static output is missing $STATIC_DIR/index.html" >&2; exit 1; }

# Publish the deployment contract in worker metadata, never in the source tree.
METADATA_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"
run mkdir -p "$METADATA_DIR"
run node - "$PROJECT_DIR" "$STATIC_DIR" "$METADATA_DIR/deployment-output.json" <<'NODE'
const fs = require('node:fs')
const path = require('node:path')
const [project, directory, output] = process.argv.slice(2)
fs.writeFileSync(output, JSON.stringify({ project: path.resolve(project), directory: path.resolve(directory) }))
NODE

export PROJECT_DIR STATIC_DIR PORT
# Keep the static server in the foreground so the controller owns its lifecycle.
run node <<'NODE'
const fs = require('node:fs')
const http = require('node:http')
const path = require('node:path')
const root = path.resolve(process.env.STATIC_DIR)
const types = { '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8', '.json': 'application/json; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp', '.ico': 'image/x-icon', '.woff2': 'font/woff2' }
http.createServer((req, res) => {
  let pathname
  try { pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname) } catch { res.writeHead(400).end('Bad request'); return }
  let file = path.resolve(root, `.${pathname}`)
  if (file !== root && !file.startsWith(root + path.sep)) { res.writeHead(403).end('Forbidden'); return }
  try {
    if (fs.statSync(file).isDirectory()) file = path.join(file, 'index.html')
    const data = fs.readFileSync(file)
    res.writeHead(200, { 'Content-Type': types[path.extname(file).toLowerCase()] || 'application/octet-stream', 'Content-Length': data.length, 'Cache-Control': 'no-cache' })
    if (req.method === 'HEAD') res.end(); else res.end(data)
  } catch { res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' }).end('Not found') }
}).listen(Number(process.env.PORT), '0.0.0.0', () => console.log(`Serving ${root} on 0.0.0.0:${process.env.PORT}`))
NODE
