#!/bin/bash
# ============================================
#   🚑 RECOVER VPS — FIX NGINX, PHP, DATABASE
#   Bersihkan Lock • Reinstall Service
# ============================================

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; MAGENTA='\033[0;35m'; WHITE='\033[1;37m'; NC='\033[0m'

[[ $EUID -ne 0 ]] && { echo -e "${RED}❌ Harus root!${NC}"; exit 1; }

clear
echo -e "${CYAN}╔════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║  🚑 RECOVER VPS (FIX NGINX, PHP, MARIADB)  ║${NC}"
echo -e "${CYAN}║  Bersihin Lock & Reinstall Service         ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════╝${NC}"
echo ""

read -p "Ketik 'RECOVER' untuk melanjutkan: " CONFIRM
if [[ "$CONFIRM" != "RECOVER" ]]; then
    echo -e "${YELLOW}Dibatalkan.${NC}"
    exit 0
fi

# ============ 1. BERSIHIN LOCK & PROSES APT ============
echo -e "\n${CYAN}[1/6] Membersihkan Lock & Proses APT...${NC}"
killall -9 apt apt-get dpkg 2>/dev/null
rm -f /var/lib/dpkg/lock-frontend
rm -f /var/lib/dpkg/lock
rm -f /var/cache/apt/archives/lock
rm -f /var/lib/apt/lists/lock
sleep 2

# Fix broken packages
export DEBIAN_FRONTEND=noninteractive
dpkg --configure -a >/dev/null 2>&1
apt --fix-broken install -y -qq >/dev/null 2>&1
echo -e "${GREEN}  ✅ Sistem Bersih${NC}"

# ============ 2. UNINSTALL TOTAL SEMUA SERVICE ============
echo -e "\n${CYAN}[2/6] Uninstall Service Lama (Nginx, PHP, MariaDB)...${NC}"
systemctl stop nginx php8.3-fpm mariadb 2>/dev/null
apt purge -y nginx nginx-common nginx-full php* mariadb-server mariadb-client mysql-server mysql-client mysql-common >/dev/null 2>&1
apt autoremove -y >/dev/null 2>&1
apt autoclean -y >/dev/null 2>&1

# Hapus config yang nyangkut (BUKAN folder web & database)
rm -rf /etc/nginx/sites-enabled/*
rm -rf /etc/nginx/sites-available/*
rm -rf /etc/nginx/conf.d/*
rm -f /etc/nginx/nginx.conf
rm -rf /etc/php/8.3

echo -e "${GREEN}  ✅ Uninstall Bersih${NC}"

# ============ 3. BERSIHIN SISA REPO ============
echo -e "\n${CYAN}[3/6] Bersihkan Repo & Update...${NC}"
rm -f /etc/apt/sources.list.d/nodesource.list
rm -f /etc/apt/sources.list.d/ondrej-php.list
apt update -qq 2>/dev/null
echo -e "${GREEN}  ✅ Repo Bersih${NC}"

# ============ 4. INSTALL ULANG SEMUA SERVICE ============
echo -e "\n${CYAN}[4/6] Install Ulang Nginx, PHP 8.3, MariaDB...${NC}"
apt install -y software-properties-common curl wget git unzip >/dev/null 2>&1
add-apt-repository -y ppa:ondrej/php >/dev/null 2>&1
apt update -qq 2>/dev/null

apt install -y nginx php8.3-fpm php8.3-mysql php8.3-mbstring php8.3-curl php8.3-xml php8.3-zip php8.3-gd php8.3-intl php8.3-bcmath mariadb-server mariadb-client certbot python3-certbot-nginx >/dev/null 2>&1

# Fix MariaDB prompt otomatis (biar gak nanya Y/N)
export DEBIAN_FRONTEND=noninteractive
apt install -y -o Dpkg::Options::="--force-confnew" mariadb-server >/dev/null 2>&1

echo -e "${GREEN}  ✅ Install Ulang Selesai${NC}"

# ============ 5. START SERVICE & CEK STATUS ============
echo -e "\n${CYAN}[5/6] Start Service & Cek Status...${NC}"
systemctl enable --now nginx >/dev/null 2>&1
systemctl enable --now php8.3-fpm >/dev/null 2>&1
systemctl enable --now mariadb >/dev/null 2>&1
sleep 2

STATUS_NGINX=$(systemctl is-active nginx)
STATUS_PHP=$(systemctl is-active php8.3-fpm)
STATUS_DB=$(systemctl is-active mariadb)

echo -e "  Nginx       : $([ "$STATUS_NGINX" == "active" ] && echo -e "${GREEN}✅ Active${NC}" || echo -e "${RED}❌ Gagal${NC}")"
echo -e "  PHP-FPM     : $([ "$STATUS_PHP" == "active" ] && echo -e "${GREEN}✅ Active${NC}" || echo -e "${RED}❌ Gagal${NC}")"
echo -e "  MariaDB     : $([ "$STATUS_DB" == "active" ] && echo -e "${GREEN}✅ Active${NC}" || echo -e "${RED}❌ Gagal${NC}")"

# ============ 6. BIKIN NGINX DEFAULT (BIAR BISA DIAKSES) ============
echo -e "\n${CYAN}[6/6] Bikin Nginx Default Page...${NC}"
mkdir -p /var/www/html
cat > /var/www/html/index.html << 'HTML'
<!DOCTYPE html>
<html>
<head><title>VPS Recovered</title></head>
<body style="font-family:sans-serif;text-align:center;padding:50px">
    <h1>🚑 VPS Recovered!</h1>
    <p>Nginx, PHP 8.3, & MariaDB sudah jalan normal.</p>
</body>
</html>
HTML

cat > /etc/nginx/sites-available/default << 'NGINXEOF'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    root /var/www/html;
    index index.html index.php;
    location / { try_files $uri $uri/ =404; }
    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/var/run/php/php8.3-fpm.sock;
    }
}
NGINXEOF

ln -sf /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default
nginx -t >/dev/null 2>&1 && systemctl reload nginx

echo -e "${GREEN}  ✅ Nginx Default Page Siap${NC}"

# ============ HASIL AKHIR ============
clear
echo -e "${GREEN}╔════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║  ✅ RECOVER VPS SELESAI!                   ║${NC}"
echo -e "${GREEN}╚════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${CYAN}📊 Status Service:${NC}"
echo -e "  Nginx       : $(systemctl is-active nginx | sed 's/active/✅ Active/;s/inactive/❌ Inactive/')"
echo -e "  PHP-FPM 8.3 : $(systemctl is-active php8.3-fpm | sed 's/active/✅ Active/;s/inactive/❌ Inactive/')"
echo -e "  MariaDB     : $(systemctl is-active mariadb | sed 's/active/✅ Active/;s/inactive/❌ Inactive/')"
echo ""
echo -e "${CYAN}📦 Versi:${NC}"
echo -e "  PHP    : $(php -v 2>/dev/null | head -n 1 | cut -d ' ' -f 2)"
echo -e "  Nginx  : $(nginx -v 2>&1 | cut -d '/' -f 2)"
echo -e "  MariaDB: $(mariadb --version 2>/dev/null | cut -d ' ' -f 4 | cut -d ',' -f 1)"
echo ""
echo -e "${GREEN}🚀 VPS siap dipake buat install web baru!${NC}"
echo -e "   Test buka IP VPS di browser."
echo ""
