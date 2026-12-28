#!/usr/bin/env bash
#
# SSP TV Client – Installations-Script für den Raspberry Pi
# ---------------------------------------------------------
# Installiert: Chromium, Apache2, MariaDB (MySQL-kompatibel), PHP, Composer,
# Node.js + npm und Supervisor. Klont das Repository, installiert die Abhängigkeiten,
# richtet den Host "www.ssptvclient" ein, erstellt und migriert die Datenbank,
# fragt die Location ab (wird in die .env geschrieben) und startet Chromium
# im Kiosk-Modus mit der Startseite http://www.ssptvclient.
#
# Voraussetzung: Raspberry Pi OS (Debian Bookworm, 64-bit) mit Desktop/GUI.
#
# WICHTIG: Die Code-Korrekturen (Migrations-Fixes, env()-basierte Config) müssen
# zuvor in den Branch committet und gepusht worden sein, den dieses Script klont
# (Standard: main von github.com/ris-tech/ssptvclient).
#
# Aufruf:  sudo bash install.sh
#
set -euo pipefail

###############################################################################
# Konfiguration (bei Bedarf anpassen)
###############################################################################
REPO_URL="https://github.com/ris-tech/ssptvclient.git"
BRANCH="main"
APP_DIR="/var/www/ssptvclient"
DB_NAME="ssptvclient"
DB_USER="dbadm"
CENTRAL_SERVER="https://muptv.ris-tech.de"   # zentraler CMS-Server

# Verschlüsselte Tokens (CLIENT_REPORT_TOKEN + WEATHER_API_KEY), AES-256-CBC/PBKDF2.
# Werden bei der Installation mit dem abgefragten Passwort entschlüsselt.
TOKENS_ENC="U2FsdGVkX19+3EstI4On0jo9Ly4uPzfDk8azkFenLD1GRSjBLcxYzGHV0z0NC0tWSe1pXMcgHz5q7D0wupF8jk0JwiFEm7hQWlNCTnNNDL0NDcUZ0cWcGncqs3h4ZrBhCLdUim0ksXVwOKQ8mdr1wHF/W8njm89m56Swljlu8GhU37r5QUeaFdPq60wyD03Dpee7TdYTRdr+OQgUGfFaxw=="

# Farben für die Ausgabe
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

info()  { echo -e "${GREEN}[*]${NC} $*"; }
warn()  { echo -e "${YELLOW}[!]${NC} $*"; }
fail()  { echo -e "${RED}[FEHLER]${NC} $*" >&2; exit 1; }

###############################################################################
# 0. Root-Prüfung
###############################################################################
if [[ $EUID -ne 0 ]]; then
    fail "Bitte als root ausführen: sudo bash install.sh"
fi

###############################################################################
# 1. Location abfragen
###############################################################################
echo
echo "======================================================"
echo "  SSP TV Client – Installation"
echo "======================================================"
echo
while [[ -z "${SSP_URL:-}" ]]; do
    read -r -p "Standort/Slug dieses Clients (wie auf dem Server registriert, z.B. 'loznica'): " SSP_URL
    SSP_URL="$(echo "$SSP_URL" | xargs)"
    if [[ -z "$SSP_URL" ]]; then
        warn "Bitte einen Standort angeben."
    fi
done
info "Konfigurierter Standort: ${SSP_URL}"

###############################################################################
# 2. System-Updates & Pakete
###############################################################################
info "Aktualisiere Paketlisten ..."
apt-get update -y

info "Installiere Systempakete (Apache, MariaDB, Node, Supervisor, Git) ..."
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    git curl wget unzip ca-certificates gnupg lsb-release openssl \
    apache2 \
    mariadb-server mariadb-client \
    supervisor \
    nodejs npm \
    x11-xserver-utils \
    cron

info "Ermittle Betriebssystem und installiere PHP ..."
CODENAME="$(. /etc/os-release 2>/dev/null; printf '%s' "${VERSION_CODENAME:-}")"
info "OS-Codename: ${CODENAME} ($(uname -m))"

case "$CODENAME" in
    bullseye)
        # Debian 11 / Raspberry Pi OS Legacy liefert nur PHP 7.4 nativ.
        # Laravel 10 benötigt PHP >= 8.1 → PHP 8.2 aus dem Sury-Repository.
        warn "Debian 11 (Bullseye) erkannt: installiere PHP 8.2 aus dem Sury-Repository."
        curl -fsSL https://packages.sury.org/php/apt.gpg | gpg --dearmor -o /etc/apt/trusted.gpg.d/php.gpg
        echo "deb https://packages.sury.org/php/ ${CODENAME} main" > /etc/apt/sources.list.d/php.list
        apt-get update -y
        PHP_PKGS=(php8.2 php8.2-cli php8.2-common php8.2-mysql php8.2-mbstring php8.2-xml \
                  php8.2-curl php8.2-bcmath php8.2-zip php8.2-gd php8.2-intl libapache2-mod-php8.2)
        ;;
    *)
        # Debian 12 (bookworm) und neuer: native PHP-Version über unversionierte
        # Meta-Pakete installieren (php, php-cli, php-mysql, ... → php8.2 bzw. neuer).
        PHP_PKGS=(php php-cli php-common php-mysql php-mbstring php-xml \
                  php-curl php-bcmath php-zip php-gd php-intl libapache2-mod-php)
        ;;
esac

if ! DEBIAN_FRONTEND=noninteractive apt-get install -y "${PHP_PKGS[@]}"; then
    fail "PHP-Installation fehlgeschlagen. Empfohlen: Raspberry Pi OS Bookworm (64-bit) verwenden."
fi

# Sicherstellen, dass die PHP-Version für Laravel 10 ausreicht (>= 8.1)
if ! php -r 'exit(version_compare(PHP_VERSION, "8.1.0", ">=") ? 0 : 1);'; then
    PHPV="$(php -r 'echo PHP_VERSION;')"
    fail "PHP ${PHPV} ist zu alt (benötigt >= 8.1). Bitte Raspberry Pi OS Bookworm (64-bit) verwenden."
fi

info "Installiere Chromium (Kiosk-Browser) ..."
if ! DEBIAN_FRONTEND=noninteractive apt-get install -y chromium-browser 2>/dev/null; then
    if ! DEBIAN_FRONTEND=noninteractive apt-get install -y chromium 2>/dev/null; then
        warn "Chromium war weder als 'chromium-browser' noch als 'chromium' verfügbar."
        warn "Alternativ einen anderen Browser nutzen (z. B. 'apt-get install firefox-esr'),"
        warn "oder Chromium manuell nachinstallieren."
    fi
fi

info "Installiere unclutter (Mauszeiger ausblenden) ..."
DEBIAN_FRONTEND=noninteractive apt-get install -y unclutter \
    || warn "unclutter konnte nicht installiert werden – Mauszeiger bleibt ggf. sichtbar."

info "Installiere cec-utils (HDMI-CEC) ..."
DEBIAN_FRONTEND=noninteractive apt-get install -y cec-utils \
    || warn "cec-utils konnte nicht installiert werden – TV-Autostart per HDMI-CEC nicht möglich."

###############################################################################
# 3. Composer installieren (falls fehlend)
###############################################################################
if ! command -v composer >/dev/null 2>&1; then
    info "Installiere Composer ..."
    php -r "copy('https://getcomposer.org/installer', '/tmp/composer-setup.php');"
    EXPECTED_SIG="$(curl -fsSL https://composer.github.io/installer.sig)"
    ACTUAL_SIG="$(php -r "echo hash_file('sha384', '/tmp/composer-setup.php');")"
    if [[ "$EXPECTED_SIG" != "$ACTUAL_SIG" ]]; then
        rm -f /tmp/composer-setup.php
        fail "Composer-Installer Signaturprüfung fehlgeschlagen."
    fi
    php /tmp/composer-setup.php --install-dir=/usr/local/bin --filename=composer
    rm -f /tmp/composer-setup.php
fi

###############################################################################
# 4. Repository klonen / aktualisieren
###############################################################################
if [[ -d "$APP_DIR/.git" ]]; then
    info "Repository existiert bereits – führe git pull durch ..."
    git -C "$APP_DIR" checkout "$BRANCH"
    git -C "$APP_DIR" pull origin "$BRANCH"
else
    info "Klone Repository ($BRANCH) ..."
    mkdir -p "$(dirname "$APP_DIR")"
    git clone --branch "$BRANCH" "$REPO_URL" "$APP_DIR"
fi

###############################################################################
# 5. Abhängigkeiten (Composer + npm)
###############################################################################
cd "$APP_DIR"

info "Installiere Composer-Pakete ..."
# Composer läuft als root → Ausführung von Plugins erlauben
export COMPOSER_ALLOW_SUPERUSER=1
# Das Lockfile ist für PHP <= 8.2 erzeugt (einige Pakete wie nette/schema haben
# einen "< 8.3"-Bound). Auf neueren PHP-Versionen (8.3/8.4/…) nur den
# PHP-Versions-Check überspringen, damit das vorhandene, getestete Lockfile
# unverändert installiert wird (kein composer update nötig).
composer install --no-dev --optimize-autoloader --no-interaction --ignore-platform-req=php

info "Installiere npm-Pakete ..."
npm ci --no-audit --no-fund || npm install --no-audit --no-fund
# Hinweis: Die Frontend-Assets liegen bereits fertig gebaut in public/assets,
# ein Vite-Build ist für den Betrieb nicht erforderlich.

###############################################################################
# 6. .env anlegen & konfigurieren
###############################################################################
info "Konfiguriere .env ..."
if [[ ! -f .env ]]; then
    cp .env.example .env
fi

# Zufälliges DB-Passwort generieren (nur Hex-Zeichen, shell-sicher)
DB_PASS="$(openssl rand -hex 16)"

# Tokens per Passwort entschlüsseln (AES-256-CBC/PBKDF2)
TOKEN_PLAIN=""
REPORT_TOKEN=""
WEATHER_API_KEY=""
echo
read -r -s -p "Passwort zum Entschlüsseln der Tokens: " TOKEN_PASSWORD || true
echo
if [[ -n "${TOKEN_PASSWORD:-}" && -n "${TOKENS_ENC:-}" ]]; then
    TOKEN_PLAIN="$(printf '%s' "$TOKENS_ENC" | openssl enc -d -aes-256-cbc -pbkdf2 -iter 100000 -md sha256 -base64 -A -pass "pass:${TOKEN_PASSWORD}" 2>/dev/null || true)"
fi
if [[ "$TOKEN_PLAIN" == SSPTOKENS1* ]]; then
    REPORT_TOKEN="$(printf '%s' "$TOKEN_PLAIN" | tr '|' '\n' | sed -n 's/^CLIENT_REPORT_TOKEN=//p' | head -1)"
    WEATHER_API_KEY="$(printf '%s' "$TOKEN_PLAIN" | tr '|' '\n' | sed -n 's/^WEATHER_API_KEY=//p' | head -1)"
    info "Tokens erfolgreich entschlüsselt."
else
    TOKEN_PLAIN=""
    warn "Passwort falsch oder übersprungen – Tokens werden nicht gesetzt."
fi

sed -i \
    -e "s|^APP_URL=.*|APP_URL=http://localhost|" \
    -e "s|^APP_SSP_URL=.*|APP_SSP_URL=${SSP_URL}|" \
    -e "s|^APP_SERVER_URL=.*|APP_SERVER_URL=${CENTRAL_SERVER}|" \
    -e "s|^APP_ENV=.*|APP_ENV=production|" \
    -e "s|^APP_DEBUG=.*|APP_DEBUG=false|" \
    -e "s|^DB_DATABASE=.*|DB_DATABASE=${DB_NAME}|" \
    -e "s|^DB_USERNAME=.*|DB_USERNAME=${DB_USER}|" \
    -e "s|^DB_PASSWORD=.*|DB_PASSWORD=${DB_PASS}|" \
    .env

# Entschlüsselte Tokens in die .env schreiben (nur bei gültigem Passwort)
if [[ -n "${TOKEN_PLAIN:-}" ]]; then
    sed -i \
        -e "s|^CLIENT_REPORT_TOKEN=.*|CLIENT_REPORT_TOKEN=${REPORT_TOKEN}|" \
        -e "s|^WEATHER_API_KEY=.*|WEATHER_API_KEY=${WEATHER_API_KEY}|" \
        .env
    grep -q '^CLIENT_REPORT_TOKEN=' .env || echo "CLIENT_REPORT_TOKEN=${REPORT_TOKEN}" >> .env
    grep -q '^WEATHER_API_KEY=' .env || echo "WEATHER_API_KEY=${WEATHER_API_KEY}" >> .env
fi

# Config ist env()-basiert (siehe unten): diese Datei zur Sicherheit neu schreiben,
# damit die Location zuverlässig aus der .env kommt (unabhängig vom Git-Stand).
cat > config/ssptvconfig.php <<'PHP'
<?php

return [
    'APP_SSP_URL' => env('APP_SSP_URL'),
    'APP_SERVER_URL' => env('APP_SERVER_URL'),
    'WEATHER_API_KEY' => env('WEATHER_API_KEY'),
    'REPORT_TOKEN' => env('CLIENT_REPORT_TOKEN'),
];
PHP

info "Generiere APP_KEY ..."
php artisan key:generate --force --no-interaction

###############################################################################
# 7. Datenbank anlegen & migrieren
###############################################################################
info "Lege Datenbank und Benutzer an ..."
mysql -u root <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';
ALTER USER '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
FLUSH PRIVILEGES;
SQL

info "Führe Migrationen aus ..."
php artisan migrate --force --no-interaction

###############################################################################
# 8. Berechtigungen & Caches
###############################################################################
info "Räume Caches auf und erstelle Storage-Link ..."
php artisan optimize:clear
php artisan storage:link || true

info "Setze Dateiberechtigungen ..."
chown -R www-data:www-data "$APP_DIR"
chmod -R ug+rwX "$APP_DIR/storage" "$APP_DIR/bootstrap/cache"
chmod -R ug+rwX "$APP_DIR/public/assets/img/uploads" 2>/dev/null || true

# Git soll dem www-data-Nutzer das Repo anvertrauen (verhindert "dubious ownership")
git config --system --get-all safe.directory 2>/dev/null | grep -qxF "$APP_DIR" \
    || git config --system --add safe.directory "$APP_DIR"

###############################################################################
# 9. Apache: Host "www.ssptvclient" → public/ Verzeichnis
###############################################################################
info "Richte Apache-VirtualHost 'www.ssptvclient' ein ..."
cat > /etc/apache2/sites-available/ssptvclient.conf <<APACHE
<VirtualHost *:80>
    ServerName www.ssptvclient
    ServerAlias ssptvclient localhost 127.0.0.1

    DocumentRoot ${APP_DIR}/public

    <Directory ${APP_DIR}/public>
        Options Indexes FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>

    ErrorLog  \${APACHE_LOG_DIR}/ssptvclient_error.log
    CustomLog \${APACHE_LOG_DIR}/ssptvclient_access.log combined
</VirtualHost>
APACHE

a2enmod rewrite >/dev/null
a2dissite 000-default.conf >/dev/null || true
a2ensite ssptvclient.conf >/dev/null

# Hostname-Auflösung lokal sicherstellen
# cloud-init (Ubuntu & Co.) verwaltet /etc/hosts standardmäßig und überschreibt
# manuelle Einträge beim Boot. Das deaktivieren, sonst verschwindet www.ssptvclient.
if [[ -f /etc/cloud/cloud.cfg ]]; then
    info "cloud-init erkannt: /etc/hosts-Verwaltung deaktivieren ..."
    # Modul "update_etc_hosts" aus der Modul-Liste nehmen (idempotent)
    sed -i -E 's/^[[:space:]]*-[[:space:]]*update_etc_hosts[[:space:]]*$/#&/' /etc/cloud/cloud.cfg
    # Explizit abschalten (hat Vorrang vor einer ggf. gesetzten Option)
    mkdir -p /etc/cloud/cloud.cfg.d
    if [[ ! -f /etc/cloud/cloud.cfg.d/99-ssptvclient.cfg ]]; then
        printf '#cloud-config\nmanage_etc_hosts: false\n' > /etc/cloud/cloud.cfg.d/99-ssptvclient.cfg
    fi
fi

# Optionaler Comfort-Hostname (der Kiosk nutzt unten http://localhost und braucht ihn nicht)
if ! grep -q "www.ssptvclient" /etc/hosts; then
    echo "127.0.0.1 www.ssptvclient ssptvclient" >> /etc/hosts || true
fi
getent hosts www.ssptvclient >/dev/null 2>&1 || \
    warn "www.ssptvclient nicht auflösbar – der Kiosk verwendet deshalb http://localhost."

systemctl enable apache2 >/dev/null
systemctl restart apache2

###############################################################################
# 10. Supervisor: Queue-Worker + Scheduler
###############################################################################
info "Konfiguriere Supervisor (Queue-Worker + Scheduler) ..."
cat > /etc/supervisor/conf.d/ssptvclient.conf <<SUPERVISOR
[program:ssptvclient-queue]
process_name=%(program_name)s
command=php ${APP_DIR}/artisan queue:work --sleep=3 --tries=3 --timeout=600
directory=${APP_DIR}
autostart=true
autorestart=true
startretries=10
user=www-data
redirect_stderr=true
stdout_logfile=${APP_DIR}/storage/logs/queue-worker.log

[program:ssptvclient-schedule]
process_name=%(program_name)s
command=php ${APP_DIR}/artisan schedule:work
directory=${APP_DIR}
autostart=true
autorestart=true
startretries=10
user=www-data
redirect_stderr=true
stdout_logfile=${APP_DIR}/storage/logs/scheduler.log
SUPERVISOR

supervisorctl reread >/dev/null
supervisorctl update >/dev/null

###############################################################################
# 10b. X11 erzwingen (Wayland deaktivieren – nötig für unclutter/xset im Kiosk)
###############################################################################
info "Erzwinge X11-Session (Wayland deaktivieren) ..."
X11_HANDLED=0

# GDM / GDM3 (Ubuntu, Debian/GNOME)
for GDM_CONF in /etc/gdm3/custom.conf /etc/gdm/custom.conf; do
    [[ -f "$GDM_CONF" ]] || continue
    if grep -q 'WaylandEnable' "$GDM_CONF"; then
        # bestehende Zeile (auch auskommentiert) auf false setzen
        sed -i -E 's|^[[:space:]]*#?[[:space:]]*WaylandEnable.*|WaylandEnable=false|' "$GDM_CONF"
    elif grep -q '^\[daemon\]' "$GDM_CONF"; then
        # direkt nach [daemon] einfügen
        awk 'BEGIN{done=0} {print} /^\[daemon\]/ && !done {print "WaylandEnable=false"; done=1}' "$GDM_CONF" > "${GDM_CONF}.tmp" \
            && mv "${GDM_CONF}.tmp" "$GDM_CONF"
    else
        printf '\n[daemon]\nWaylandEnable=false\n' >> "$GDM_CONF"
    fi
    info "GDM: Wayland deaktiviert ($GDM_CONF)."
    X11_HANDLED=1
done

# Raspberry Pi OS (Bookworm+): X11 über raspi-config setzen
if command -v raspi-config >/dev/null 2>&1; then
    if raspi-config nonint do_wayland W2 >/dev/null 2>&1; then
        info "Raspberry Pi OS: X11 als Standard-Session gesetzt (raspi-config)."
        X11_HANDLED=1
    fi
fi

if [[ "$X11_HANDLED" -eq 0 ]]; then
    warn "Keine automatische X11-Umstellung gefunden – ggf. Wayland manuell deaktivieren."
else
    warn "X11-Umstellung wird erst nach einem Neustart aktiv."
fi

###############################################################################
# 11. Chromium: Autostart im Kiosk-Modus
###############################################################################
info "Richte Chromium-Kiosk-Autostart ein ..."
mkdir -p /opt/ssptvclient
cat > /opt/ssptvclient/kiosk.sh <<'KIOSK'
#!/bin/bash
# Bildschirmschoner / Energiesparen deaktivieren
xset s off 2>/dev/null || true
xset -dpms 2>/dev/null || true
xset s noblank 2>/dev/null || true

# Mauszeiger nach kurzer Inaktivität ausblenden
if command -v unclutter >/dev/null 2>&1; then
    pkill -x unclutter 2>/dev/null || true
    unclutter -idle 0.5 -root &
fi

# Verfügbaren Browser ermitteln (per Name oder absolutem Pfad)
BROWSER=""
for B in chromium-browser chromium google-chrome; do
    if command -v "$B" >/dev/null 2>&1; then
        BROWSER="$(command -v "$B")"
        break
    fi
done
if [[ -z "$BROWSER" ]]; then
    for P in /usr/bin/chromium-browser /usr/bin/chromium /usr/bin/google-chrome \
             /usr/lib/chromium/chromium /snap/bin/chromium; do
        if [[ -x "$P" ]]; then
            BROWSER="$P"
            break
        fi
    done
fi

if [[ -z "$BROWSER" ]]; then
    echo "Kein Browser gefunden (chromium-browser/chromium)." >&2
    echo "Installieren mit: sudo apt-get install -y chromium-browser   (oder: chromium)" >&2
    exit 1
fi

URL="http://localhost"

ARGS=( --kiosk --noerrdialogs --disable-infobars --disable-session-crashed-bubble \
       --disable-pinch --overscroll-history-navigation=0 --incognito )

# Chromium verweigert als root ohne --no-sandbox den Start
if [[ $EUID -eq 0 ]]; then
    ARGS+=( --no-sandbox )
fi

# Nach einem Neustart braucht Apache evtl. ein paar Sekunden, um hochzufahren.
# Bis zu ~2 Minuten warten, bis die Seite erreichbar ist.
for _ in $(seq 1 60); do
    if curl -fsS --max-time 2 "$URL" >/dev/null 2>&1; then
        break
    fi
    sleep 2
done

# Browser starten und bei einem Absturz automatisch neu starten.
while true; do
    "$BROWSER" "${ARGS[@]}" "$URL"
    sleep 3
done
KIOSK
chmod +x /opt/ssptvclient/kiosk.sh

cat > /etc/xdg/autostart/ssptv-kiosk.desktop <<DESKTOP
[Desktop Entry]
Type=Application
Name=SSP TV Kiosk
Comment=SSP TV Client im Kiosk-Modus
Exec=/opt/ssptvclient/kiosk.sh
X-GNOME-Autostart-enabled=true
DESKTOP

###############################################################################
# 12. HDMI-CEC: TV jede Minute einschalten
###############################################################################
if command -v cec-client >/dev/null 2>&1; then
    info "Richte HDMI-CEC-Autostart ein (TV an, jede Minute) ..."
    cat > /etc/systemd/system/ssptv-cec.service <<'CECSERVICE'
[Unit]
Description=SSP TV Client - TV per HDMI-CEC einschalten

[Service]
Type=oneshot
ExecStart=/bin/sh -c "echo 'on 0' | cec-client -s -d 1"
CECSERVICE

    cat > /etc/systemd/system/ssptv-cec.timer <<'CECTIMER'
[Unit]
Description=SSP TV Client - HDMI-CEC jede Minute

[Timer]
OnCalendar=*-*-* *:*:00
AccuracySec=1s
Persistent=true

[Install]
WantedBy=timers.target
CECTIMER

    systemctl daemon-reload
    systemctl enable --now ssptv-cec.timer
else
    warn "cec-client nicht gefunden – HDMI-CEC-Autostart wird übersprungen."
fi

###############################################################################
# Fertig
###############################################################################
systemctl enable supervisor >/dev/null 2>&1 || true

echo
echo "======================================================"
echo "  Installation abgeschlossen!"
echo "======================================================"
echo "  Location  : ${SSP_URL}"
echo "  URL       : http://localhost  (→ /${SSP_URL})"
echo "  Datenbank : ${DB_NAME} (Benutzer ${DB_USER})"
echo
warn "Chromium/Kiosk startet automatisch beim nächsten GUI-Login."
warn "Für den sofortigen Test:  /opt/ssptvclient/kiosk.sh"
echo
