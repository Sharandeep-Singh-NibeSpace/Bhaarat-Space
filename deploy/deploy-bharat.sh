#!/usr/bin/env bash
# Deploy Bharat Space beside the apps already on this VPS.
#
# Public URLs:
#   http://bharatspace.co
#   http://www.bharatspace.co
# The old address http://200.97.168.12/Bharat forwards to http://bharatspace.co.
#
# The domain is a new nginx server file. The sites already on this VPS
# are not edited. The shared IP server only gains a redirect for /Bharat.
# This script does not stop nginx or any other site. It listens on
# 127.0.0.1:3010. If another program already owns 3010, this app moves to
# the next free port and that program is left running.
#
# Run on the server as root, after the project has been uploaded:
#   bash deploy/deploy-bharat.sh
#
# From Windows, pack first with deploy/pack-for-vps.ps1, upload the tar,
# then on the server:
#   mkdir -p /tmp/bharat-src
#   tar -xzf /root/bharat-space-deploy.tar.gz -C /tmp/bharat-src
#   bash /tmp/bharat-src/deploy/deploy-bharat.sh

set -euo pipefail

APP_DIR=/var/www/bharat-space
PORT=3010
# The domain serves the site at /. No path prefix.
BASE_PATH=
SNIPPET_DIR=/etc/nginx/snippets
SNIPPET_FILE="$SNIPPET_DIR/bharat-space.conf"
SERVICE_NAME=bharat-space
PUBLIC_IP=200.97.168.12
DOMAIN=bharatspace.co
WWW_DOMAIN=www.bharatspace.co
SITE_URL="https://${DOMAIN}"
VHOST_FILE=""
VHOST_LINK=""
VHOST_BACKUP=""
VHOST_LINK_BACKUP=""
VHOST_INSTALLED=0

if [ "$(id -u)" -ne 0 ]; then
  echo "Run this script as root: bash deploy/deploy-bharat.sh"
  exit 1
fi

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SOURCE_DIR=$(cd "$SCRIPT_DIR/.." && pwd)

echo "Source: $SOURCE_DIR"
echo "Install: $APP_DIR"

if [ ! -f "$SOURCE_DIR/package.json" ] || [ ! -f "$SOURCE_DIR/package-lock.json" ]; then
  echo "package.json or package-lock.json is missing in $SOURCE_DIR"
  exit 1
fi

mkdir -p "$APP_DIR"

# Keep contact-form records and server env files across redeploys.
PRESERVE_DIR=$(mktemp -d)
if [ -f "$APP_DIR/data/inquiries.json" ]; then
  cp "$APP_DIR/data/inquiries.json" "$PRESERVE_DIR/inquiries.json"
fi
if [ -f "$APP_DIR/.env.production.local" ]; then
  cp "$APP_DIR/.env.production.local" "$PRESERVE_DIR/env.production.local"
fi

if [ "$SOURCE_DIR" != "$APP_DIR" ]; then
  echo "Copying project into $APP_DIR"
  tar -C "$SOURCE_DIR" \
    --exclude=node_modules \
    --exclude=.next \
    --exclude=.git \
    --exclude=data/inquiries.json \
    -cf - . | tar -C "$APP_DIR" -xf -
fi

mkdir -p "$APP_DIR/data"
if [ -f "$PRESERVE_DIR/inquiries.json" ]; then
  cp "$PRESERVE_DIR/inquiries.json" "$APP_DIR/data/inquiries.json"
elif [ ! -f "$APP_DIR/data/inquiries.json" ]; then
  printf '[]\n' > "$APP_DIR/data/inquiries.json"
fi
if [ -f "$PRESERVE_DIR/env.production.local" ]; then
  cp "$PRESERVE_DIR/env.production.local" "$APP_DIR/.env.production.local"
fi
rm -rf "$PRESERVE_DIR"

ENV_FILE="$APP_DIR/.env.production.local"
touch "$ENV_FILE"
if grep -q '^NEXT_PUBLIC_BASE_PATH=' "$ENV_FILE"; then
  sed -i "s|^NEXT_PUBLIC_BASE_PATH=.*|NEXT_PUBLIC_BASE_PATH=${BASE_PATH}|" "$ENV_FILE"
else
  printf '\nNEXT_PUBLIC_BASE_PATH=%s\n' "$BASE_PATH" >> "$ENV_FILE"
fi
if grep -q '^NEXT_PUBLIC_SITE_URL=' "$ENV_FILE"; then
  sed -i "s|^NEXT_PUBLIC_SITE_URL=.*|NEXT_PUBLIC_SITE_URL=${SITE_URL}|" "$ENV_FILE"
else
  printf '\nNEXT_PUBLIC_SITE_URL=%s\n' "$SITE_URL" >> "$ENV_FILE"
fi

if ! command -v node >/dev/null 2>&1; then
  if [ -s /root/.nvm/nvm.sh ]; then
    # shellcheck disable=SC1091
    . /root/.nvm/nvm.sh
  fi
fi

if ! command -v node >/dev/null 2>&1; then
  echo "Node.js is not installed. Installing Node.js 20."
  echo "The app already running on port 3000 is not restarted."
  apt-get update -y
  apt-get install -y ca-certificates curl gnupg
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
  apt-get install -y nodejs
fi

if ! node -e 'const [maj, min] = process.versions.node.split(".").map(Number); process.exit(maj > 18 || (maj === 18 && min >= 18) ? 0 : 1)'; then
  echo "Node.js $(node -v) is too old. This app needs Node.js 18.18 or newer."
  echo "The system Node.js was not replaced, so the other applications stay as they are."
  exit 1
fi

NODE_BIN=$(command -v node)
echo "Using Node $(node -v) at $NODE_BIN"

cd "$APP_DIR"
export NEXT_PUBLIC_BASE_PATH="$BASE_PATH"
export NEXT_PUBLIC_SITE_URL="$SITE_URL"
# Always install and build the copied/pulled source. Checking only the
# existing build's basePath can leave old application code running after a
# deploy, even when the source files have changed.
npm ci --no-audit --no-fund
npm run build

if [ ! -d "$APP_DIR/.next" ]; then
  echo "next build did not produce .next"
  exit 1
fi

# Ask Node, not curl. On this VPS curl could not open 127.0.0.1:3010 even
# while Next.js was listening, so the first run stopped before nginx changed.
# Optional second argument is the Host header. Checks of the public IP
# connect to 127.0.0.1 and send Host: 200.97.168.12, which is the same
# server a browser hits. Direct checks of this app omit it.
http_code() {
  "$NODE_BIN" -e '
    const http = require("http");
    const url = new URL(process.argv[1]);
    const headers = {};
    if (process.argv[2]) headers.Host = process.argv[2];
    const req = http.get({
      hostname: url.hostname,
      port: url.port || 80,
      path: url.pathname + url.search,
      headers
    }, (res) => {
      res.resume();
      process.stdout.write(String(res.statusCode));
    });
    req.on("error", () => process.stdout.write("err"));
    req.setTimeout(20000, () => { req.destroy(); process.stdout.write("err"); });
  ' "$1" "${2:-}"
}

http_body() {
  "$NODE_BIN" -e '
    const http = require("http");
    const url = new URL(process.argv[1]);
    const headers = {};
    if (process.argv[2]) headers.Host = process.argv[2];
    const req = http.get({
      hostname: url.hostname,
      port: url.port || 80,
      path: url.pathname + url.search,
      headers
    }, (res) => {
      let body = "";
      res.setEncoding("utf8");
      res.on("data", (chunk) => { if (body.length < 400000) body += chunk; });
      res.on("end", () => process.stdout.write(body));
    });
    req.on("error", () => process.exit(1));
    req.setTimeout(20000, () => { req.destroy(); process.exit(1); });
  ' "$1" "${2:-}"
}

http_location() {
  "$NODE_BIN" -e '
    const http = require("http");
    const url = new URL(process.argv[1]);
    const headers = {};
    if (process.argv[2]) headers.Host = process.argv[2];
    const req = http.get({
      hostname: url.hostname,
      port: url.port || 80,
      path: url.pathname + url.search,
      headers
    }, (res) => {
      res.resume();
      const value = res.headers.location || "";
      process.stdout.write(Array.isArray(value) ? value[0] : value);
    });
    req.on("error", () => process.stdout.write(""));
    req.setTimeout(20000, () => { req.destroy(); });
  ' "$1" "${2:-}"
}

# The domain lives in its own nginx file. On failure, put that file back
# and leave investor-cms, nibe-limited, and the default site untouched.
remove_domain_vhost() {
  if [ "$VHOST_INSTALLED" -ne 1 ]; then
    return 0
  fi
  if [ -n "$VHOST_BACKUP" ] && [ -f "$VHOST_BACKUP" ]; then
    cp -a "$VHOST_BACKUP" "$VHOST_FILE"
  else
    rm -f "$VHOST_FILE"
  fi
  if [ -n "$VHOST_LINK" ]; then
    if [ -n "$VHOST_LINK_BACKUP" ] && [ -e "$VHOST_LINK_BACKUP" ]; then
      rm -f "$VHOST_LINK"
      cp -a "$VHOST_LINK_BACKUP" "$VHOST_LINK"
    else
      rm -f "$VHOST_LINK"
    fi
  fi
  VHOST_INSTALLED=0
}

install_domain_vhost() {
  if [ -d /etc/nginx/sites-available ] && [ -d /etc/nginx/sites-enabled ]; then
    VHOST_FILE=/etc/nginx/sites-available/${DOMAIN}
    VHOST_LINK=/etc/nginx/sites-enabled/${DOMAIN}
  elif [ -d /etc/nginx/conf.d ]; then
    VHOST_FILE=/etc/nginx/conf.d/${DOMAIN}.conf
    VHOST_LINK=""
  else
    echo "Could not find sites-enabled or conf.d. The domain was not added. Other sites were not changed."
    cp -a "$BACKUP" "$NGINX_TARGET"
    exit 1
  fi

  case "$VHOST_FILE" in
    *investor-cms*|*nibe-limited*|*sites-available/default*|*sites-enabled/default*)
      echo "Refusing to write ${DOMAIN} into an existing site file."
      cp -a "$BACKUP" "$NGINX_TARGET"
      exit 1
      ;;
  esac

  if [ -e "$VHOST_FILE" ]; then
    VHOST_BACKUP="${VHOST_FILE}.bak-bharat-$(date +%Y%m%d%H%M%S)"
    cp -a "$VHOST_FILE" "$VHOST_BACKUP"
  fi
  if [ -n "$VHOST_LINK" ] && [ -e "$VHOST_LINK" ]; then
    if [ ! -L "$VHOST_LINK" ]; then
      echo "Refusing to replace $VHOST_LINK because it is not a symlink. Other sites were not changed."
      cp -a "$BACKUP" "$NGINX_TARGET"
      exit 1
    fi
    VHOST_LINK_BACKUP="${VHOST_LINK}.bak-bharat-$(date +%Y%m%d%H%M%S)"
    cp -a "$VHOST_LINK" "$VHOST_LINK_BACKUP"
  fi

  sed "s|__PORT__|${PORT}|g" "$APP_DIR/deploy/nginx-bharatspace-vhost.conf" > "$VHOST_FILE"
  if [ -n "$VHOST_LINK" ]; then
    ln -sfn "$VHOST_FILE" "$VHOST_LINK"
  fi
  VHOST_INSTALLED=1
  echo "Domain server written to $VHOST_FILE. Existing site files were not edited."
}

restore_shared_and_domain() {
  remove_domain_vhost
  cp -a "$BACKUP" "$NGINX_TARGET"
}

if id www-data >/dev/null 2>&1 && [[ "$NODE_BIN" != /root/* ]]; then
  SERVICE_USER=www-data
else
  # A Node binary under /root is not readable by www-data.
  SERVICE_USER=root
fi

chown -R "$SERVICE_USER:$SERVICE_USER" "$APP_DIR"
chmod 750 "$APP_DIR/data"
chmod 640 "$APP_DIR/data/inquiries.json" || true
chmod 600 "$APP_DIR"/.env.local "$APP_DIR"/.env.production.local 2>/dev/null || true

if [ "$SERVICE_NAME" != "bharat-space" ]; then
  echo "Refusing to control a service other than bharat-space."
  exit 1
fi

port_busy() {
  ss -ltn | awk '{print $4}' | grep -Eq "(^|:)$1$"
}

# Reuse the current Bharat Space port when healthy, then restart this unit
# after building so it loads the newly generated .next output.
ALREADY_UP=0
if systemctl is-active --quiet "$SERVICE_NAME"; then
  running_port=$(systemctl show -p ExecStart --value "$SERVICE_NAME" 2>/dev/null | grep -oE '\-p[[:space:]]*[0-9]+' | grep -oE '[0-9]+' | head -n 1 || true)
  if [ -n "${running_port:-}" ] && [ "$(http_code "http://127.0.0.1:${running_port}/")" = "200" ]; then
    PORT="$running_port"
    ALREADY_UP=1
    echo "Bharat Space is already running on 127.0.0.1:${PORT}. It will be restarted with the new build."
  fi
fi

if [ "$ALREADY_UP" -ne 1 ]; then
  echo "Stopping only ${SERVICE_NAME}. Other web applications keep running."
  systemctl stop "$SERVICE_NAME" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if ! port_busy "$PORT"; then
      break
    fi
    sleep 1
  done
  if port_busy "$PORT"; then
    echo "Port ${PORT} belongs to another program. That program is left running."
    ss -ltnp | grep ":${PORT}" || true
    PORT=""
    for candidate in 3011 3012 3013 3014 3015 3016 3017 3018 3019 3020; do
      if ! port_busy "$candidate"; then
        PORT=$candidate
        break
      fi
    done
    if [ -z "$PORT" ]; then
      echo "No free port between 3011 and 3020. No application was stopped."
      exit 1
    fi
    echo "Bharat Space will use 127.0.0.1:${PORT} instead."
  fi
fi

SERVICE_FILE=/etc/systemd/system/${SERVICE_NAME}.service
sed \
  -e "s|__USER__|${SERVICE_USER}|g" \
  -e "s|__APP_DIR__|${APP_DIR}|g" \
  -e "s|__NODE__|${NODE_BIN}|g" \
  -e "s|__PORT__|${PORT}|g" \
  "$APP_DIR/deploy/bharat-space.service" > "$SERVICE_FILE"

if [ "$ALREADY_UP" -eq 1 ]; then
  systemctl daemon-reload
  systemctl restart "$SERVICE_NAME"
  echo "Restarted Bharat Space with the new build. Other web applications were not stopped."
else
  systemctl daemon-reload
  systemctl enable "$SERVICE_NAME"
  systemctl restart "$SERVICE_NAME"
fi

# The app answers at /. A /Bharat build must not be published on the domain.
ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  if [ "$(http_code "http://127.0.0.1:${PORT}/")" = "200" ]; then
    ready=1
    break
  fi
  sleep 1
done

if [ "$ready" -ne 1 ]; then
  echo "Bharat Space did not answer on http://127.0.0.1:${PORT}/"
  ss -ltnp | grep ":${PORT}" || true
  systemctl status "$SERVICE_NAME" --no-pager || true
  journalctl -u "$SERVICE_NAME" -n 40 --no-pager || true
  exit 1
fi

home_html=$(http_body "http://127.0.0.1:${PORT}/")
if ! grep -q '/_next/' <<<"$home_html" || grep -q '/Bharat/_next/' <<<"$home_html"; then
  echo "The build is not served at /. nginx was not changed."
  exit 1
fi
if ! grep -q 'Multi-Mission EO' <<<"$home_html"; then
  echo "http://127.0.0.1:${PORT}/ did not serve the Bharat Space homepage. nginx was not changed."
  exit 1
fi

for path in /about /contact /image-analytics /test /images/EO.avif; do
  code=$(http_code "http://127.0.0.1:${PORT}${path}")
  if [ "$code" != "200" ]; then
    echo "Expected 200 from http://127.0.0.1:${PORT}${path} but got ${code}. nginx was not changed."
    exit 1
  fi
done

if ! command -v python3 >/dev/null 2>&1; then
  apt-get update -y
  apt-get install -y python3
fi

export BHARAT_PUBLIC_IP="$PUBLIC_IP"
if [ -n "${NGINX_FILE:-}" ]; then
  NGINX_TARGET=$(readlink -f "$NGINX_FILE")
else
  echo "The app is running on http://127.0.0.1:${PORT}/"
  echo "Choosing the nginx server that answers http://${PUBLIC_IP}/ ."
  echo "Other nginx files are not edited, and nginx is only reloaded."
  if ! NGINX_TARGET=$(python3 "$APP_DIR/deploy/insert_nginx_include.py" --find); then
    echo "Could not choose an nginx server. No application was stopped and nginx was not changed."
    exit 1
  fi
fi

echo "nginx file: $NGINX_TARGET"
mkdir -p "$SNIPPET_DIR"
sed "s|__PORT__|${PORT}|g" "$APP_DIR/deploy/nginx-bharat.conf" > "$SNIPPET_FILE"

BACKUP="${NGINX_TARGET}.bak-bharat-$(date +%Y%m%d%H%M%S)"
cp -a "$NGINX_TARGET" "$BACKUP"

LOCATION_BEFORE=$(grep -c "location " "$NGINX_TARGET" || true)
python3 "$APP_DIR/deploy/insert_nginx_include.py" "$NGINX_TARGET"
LOCATION_AFTER=$(grep -c "location " "$NGINX_TARGET" || true)
if [ "$LOCATION_BEFORE" != "$LOCATION_AFTER" ]; then
  echo "The nginx edit changed an existing location block. Restoring $BACKUP"
  cp -a "$BACKUP" "$NGINX_TARGET"
  exit 1
fi

DIFF_OUTPUT=$(diff -u "$BACKUP" "$NGINX_TARGET" || true)
# A blank line beside the include is not a change to another site.
EXTRA=$(printf '%s\n' "$DIFF_OUTPUT" | grep -E '^[+-]' | grep -vE '^[+-]{3} ' | grep -v 'include /etc/nginx/snippets/bharat-space.conf' | grep -vE '^[+-][[:space:]]*$' || true)
if [ -n "$EXTRA" ]; then
  echo "The nginx edit changed more than the Bharat include. Restoring $BACKUP"
  echo "$EXTRA"
  cp -a "$BACKUP" "$NGINX_TARGET"
  exit 1
fi

install_domain_vhost

# Status codes for the sites that were already deployed. /Bharat is new, so it
# is not part of this list.
EXISTING_PATHS=(
  /
  /api/
  /admin
  /data-analysis/
  /image-analysis/
  /server-monitor
  /solar-system
  /test
  /uploads/
)

snapshot_codes() {
  local path code
  for path in "${EXISTING_PATHS[@]}"; do
    code=$(http_code "http://127.0.0.1${path}" "$PUBLIC_IP")
    printf '%s %s\n' "$code" "$path"
  done
}

BEFORE_CODES=$(snapshot_codes)

if ! nginx -t; then
  echo "nginx -t failed. Restoring the shared site and removing the domain server."
  restore_shared_and_domain
  nginx -t
  exit 1
fi

echo "Reloading nginx. Other sites are not restarted."
systemctl reload nginx
sleep 1

AFTER_CODES=$(snapshot_codes)
if [ "$BEFORE_CODES" != "$AFTER_CODES" ]; then
  sleep 2
  AFTER_CODES=$(snapshot_codes)
fi
if [ "$BEFORE_CODES" != "$AFTER_CODES" ]; then
  echo "Another site answered differently after the nginx reload. Restoring $BACKUP"
  echo "Before:"
  echo "$BEFORE_CODES"
  echo "After:"
  echo "$AFTER_CODES"
  restore_shared_and_domain
  nginx -t
  systemctl reload nginx
  exit 1
fi

# Old /Bharat links on the shared IP forward to the domain. / itself stays
# with the site that already owns it.
old_home=$(http_location "http://127.0.0.1/Bharat" "$PUBLIC_IP" || true)
case "$old_home" in
  "http://${DOMAIN}/"|"http://${DOMAIN}"|"https://${DOMAIN}/"|"https://${DOMAIN}")
    ;;
  *)
    echo "http://${PUBLIC_IP}/Bharat redirected to '${old_home}' instead of http://${DOMAIN}/. Restoring $BACKUP"
    restore_shared_and_domain
    nginx -t
    systemctl reload nginx
    exit 1
    ;;
esac

domain_failed() {
  echo "$1"
  echo "Removing the ${DOMAIN} server and restoring the shared site."
  restore_shared_and_domain
  nginx -t
  systemctl reload nginx
  exit 1
}

for host in "$DOMAIN" "$WWW_DOMAIN"; do
  code=$(http_code "http://127.0.0.1/" "$host")
  html=$(http_body "http://127.0.0.1/" "$host" || true)
  if [ "$code" != "200" ]; then
    domain_failed "http://${host}/ returned ${code}."
  fi
  if ! grep -q '/_next/' <<<"$html" || grep -q '/Bharat/_next/' <<<"$html"; then
    domain_failed "http://${host}/ is not serving the site at /."
  fi
  if ! grep -q 'Multi-Mission EO' <<<"$html"; then
    domain_failed "http://${host}/ did not serve the Bharat Space homepage."
  fi
done

for path in /about /contact /image-analytics /test /images/EO.avif; do
  code=$(http_code "http://127.0.0.1${path}" "$DOMAIN")
  if [ "$code" != "200" ]; then
    domain_failed "http://${DOMAIN}${path} returned ${code}."
  fi
done

redirect=$(http_location "http://127.0.0.1/about/" "$DOMAIN" || true)
case "$redirect" in
  "/about"|"/about/"|\
  "http://${DOMAIN}/about"|"http://${DOMAIN}/about/"|\
  "https://${DOMAIN}/about"|"https://${DOMAIN}/about/")
    ;;
  *)
    domain_failed "Trailing-slash redirect went to '${redirect}' instead of /about."
    ;;
esac

echo
echo "Bharat Space is live at:"
echo "  http://${DOMAIN}"
echo "  http://${WWW_DOMAIN}"
echo "http://${PUBLIC_IP}/Bharat forwards to http://${DOMAIN}/"
echo "No other web application was stopped."
echo "Other nginx locations were checked and their status codes did not change."
echo "Logs: journalctl -u ${SERVICE_NAME} -n 50 --no-pager"
