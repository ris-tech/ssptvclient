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
PHP_VER="8.2"              # Raspberry Pi OS Bookworm liefert PHP 8.2
DB_NAME="ssptvclient"
DB_USER="dbadm"
CENTRAL_SERVER="https://muptv.ris-tech.de"   # zentraler CMS-Server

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

info "Installiere Systempakete (Apache, MariaDB, PHP, Node, Supervisor, Git) ..."
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    git curl wget unzip ca-certificates \
    apache2 \
    mariadb-server mariadb-client \
    supervisor \
    nodejs npm \
    x11-xserver-utils \
    libapache2-mod-"php${PHP_VER}" \
    "php${PHP_VER}" "php${PHP_VER}-cli" "php${PHP_VER}-common" \
    "php${PHP_VER}-mysql" "php${PHP_VER}-mbstring" "php${PHP_VER}-xml" \
    "php${PHP_VER}-curl" "php${PHP_VER}-bcmath" "php${PHP_VER}-zip" \
    "php${PHP_VER}-gd" "php${PHP_VER}-intl"

info "Installiere Chromium (Kiosk-Browser) ..."
if ! DEBIAN_FRONTEND=noninteractive apt-get install -y chromium-browser; then
    DEBIAN_FRONTEND=noninteractive apt-get install -y chromium || \
        warn "Chromium konnte nicht installiert werden – bitte Chromium manuell nachinstallieren."
fi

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
composer install --no-dev --optimize-autoloader --no-interaction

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

sed -i \
    -e "s|^APP_URL=.*|APP_URL=http://www.ssptvclient|" \
    -e "s|^APP_SSP_URL=.*|APP_SSP_URL=${SSP_URL}|" \
    -e "s|^APP_SERVER_URL=.*|APP_SERVER_URL=${CENTRAL_SERVER}|" \
    -e "s|^APP_ENV=.*|APP_ENV=production|" \
    -e "s|^APP_DEBUG=.*|APP_DEBUG=false|" \
    -e "s|^DB_DATABASE=.*|DB_DATABASE=${DB_NAME}|" \
    -e "s|^DB_USERNAME=.*|DB_USERNAME=${DB_USER}|" \
    -e "s|^DB_PASSWORD=.*|DB_PASSWORD=${DB_PASS}|" \
    .env

# Config ist env()-basiert (siehe unten): diese Datei zur Sicherheit neu schreiben,
# damit die Location zuverlässig aus der .env kommt (unabhängig vom Git-Stand).
cat > config/ssptvconfig.php <<'PHP'
<?php

return [
    'APP_SSP_URL' => env('APP_SSP_URL'),
    'APP_SERVER_URL' => env('APP_SERVER_URL'),
    'WEATHER_API_KEY' => env('WEATHER_API_KEY'),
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

###############################################################################
# 9. Apache: Host "www.ssptvclient" → public/ Verzeichnis
###############################################################################
info "Richte Apache-VirtualHost 'www.ssptvclient' ein ..."
cat > /etc/apache2/sites-available/ssptvclient.conf <<APACHE
<VirtualHost *:80>
    ServerName www.ssptvclient
    ServerAlias ssptvclient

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
if ! grep -q "www.ssptvclient" /etc/hosts; then
    echo "127.0.0.1 www.ssptvclient ssptvclient" >> /etc/hosts
fi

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

# Chromium im Kiosk-Modus starten; bei Crash wird er ggf. manuell neu gestartet
exec chromium-browser \
    --kiosk \
    --noerrdialogs \
    --disable-infobars \
    --disable-session-crashed-bubble \
    --disable-pinch \
    --overscroll-history-navigation=0 \
    --incognito \
    http://www.ssptvclient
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
# Fertig
###############################################################################
systemctl enable supervisor >/dev/null 2>&1 || true

echo
echo "======================================================"
echo "  Installation abgeschlossen!"
echo "======================================================"
echo "  Location  : ${SSP_URL}"
echo "  URL       : http://www.ssptvclient  (→ /${SSP_URL})"
echo "  Datenbank : ${DB_NAME} (Benutzer ${DB_USER})"
echo
warn "Chromium/Kiosk startet automatisch beim nächsten GUI-Login."
warn "Für den sofortigen Test:  /opt/ssptvclient/kiosk.sh"
echo
