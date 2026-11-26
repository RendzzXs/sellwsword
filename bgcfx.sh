#!/bin/bash
# ============================================================
#   REN CLOUDS — ALL-IN-ONE INSTALLER v3.1
#   Fix syntax error + Landing Page keren + Panel Dashboard
#   Usage: sudo bash install.sh
# ============================================================

set -e
RED='\033[0;31m'
GRN='\033[0;32m'
YLW='\033[1;33m'
CYN='\033[0;36m'
NC='\033[0m'

clear
echo -e "${CYN}"
echo "==============================================="
echo "   REN CLOUDS — ALL-IN-ONE INSTALLER v3.1"
echo "   Landing Page + Panel + Public Chat Real-Time"
echo "==============================================="
echo -e "${NC}"

# ---------- CEK ROOT ----------
if [[ $EUID -ne 0 ]]; then
  echo -e "${RED}[X] Jalankan sebagai root: sudo bash install.sh${NC}"
  exit 1
fi

# ---------- INPUT ----------
read -p "$(echo -e ${YLW}Domain VPS kamu 'contoh: renclouds.com': ${NC})" DOMAIN
if [[ -z "$DOMAIN" ]]; then
  echo -e "${RED}[X] Domain kosong!${NC}"
  exit 1
fi
read -p "$(echo -e ${YLW}Email untuk SSL Let's Encrypt: ${NC})" EMAIL
if [[ -z "$EMAIL" ]]; then
  echo -e "${RED}[X] Email kosong!${NC}"
  exit 1
fi
read -p "$(echo -e ${YLW}Password user database 'renclouds': ${NC})" DB_PASS
if [[ -z "$DB_PASS" ]]; then
  echo -e "${RED}[X] Password DB kosong!${NC}"
  exit 1
fi

echo -e "${GRN}[OK] Domain  : $DOMAIN${NC}"
echo -e "${GRN}[OK] Email   : $EMAIL${NC}"

# ---------- INSTALL PAKET ----------
echo -e "\n${CYN}[*] Update repository...${NC}"
export DEBIAN_FRONTEND=noninteractive
apt update -y && apt upgrade -y

echo -e "${CYN}[*] Install Nginx, PHP, MariaDB, dll...${NC}"
apt install -y nginx php-fpm php-mysql php-curl php-mbstring php-xml \
  php-zip php-gd php-sqlite3 unzip curl wget git mariadb-server certbot \
  python3-certbot-nginx ufw fail2ban

PHP_VER=$(php -v | head -n1 | cut -d' ' -f2 | cut -d'.' -f1,2)
PHP_SOCK="unix:/run/php/php${PHP_VER}-fpm.sock"
echo -e "${GRN}[OK] PHP ${PHP_VER} (${PHP_SOCK})${NC}"

# ---------- DATABASE ----------
echo -e "${CYN}[*] Setup MariaDB...${NC}"
systemctl enable --now mariadb
mysql -uroot <<SQL
CREATE DATABASE IF NOT EXISTS renclouds CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'renclouds'@'localhost' IDENTIFIED BY '${DB_PASS}';
GRANT ALL PRIVILEGES ON renclouds.* TO 'renclouds'@'localhost';
FLUSH PRIVILEGES;
USE renclouds;

CREATE TABLE IF NOT EXISTS users (
  id INT AUTO_INCREMENT PRIMARY KEY,
  username VARCHAR(50) UNIQUE NOT NULL,
  email VARCHAR(120) UNIQUE NOT NULL,
  password VARCHAR(255) NOT NULL,
  role ENUM('user','admin') DEFAULT 'user',
  vps_quota INT DEFAULT 1,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS vps (
  id INT AUTO_INCREMENT PRIMARY KEY,
  user_id INT NOT NULL,
  hostname VARCHAR(100) NOT NULL,
  ip_address VARCHAR(45),
  os VARCHAR(50) DEFAULT 'Ubuntu 22.04',
  status ENUM('active','suspended','pending') DEFAULT 'pending',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS prompts (
  id INT AUTO_INCREMENT PRIMARY KEY,
  user_id INT NOT NULL,
  title VARCHAR(150),
  content TEXT,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS chat (
  id INT AUTO_INCREMENT PRIMARY KEY,
  user_id INT NOT NULL,
  message TEXT NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);
SQL

ADMIN_HASH='$2y$10$e0NRnQ0h9g0T8x7VbJcNq.7Zq9Gx9Yh7sJ8b9bHnQ9t0Y2k1L3p4W'
mysql -uroot renclouds <<SQL
INSERT IGNORE INTO users (username,email,password,role,vps_quota)
VALUES ('admin','admin@${DOMAIN}','${ADMIN_HASH}','admin',999);
SQL
echo -e "${GRN}[OK] Database siap + admin dibuat.${NC}"

# ---------- WEB ROOT ----------
WEBROOT="/var/www/renclouds"
mkdir -p "$WEBROOT/api"
cd "$WEBROOT"

# ==================================================
#  config.php
# ==================================================
cat > config.php <<PHP
<?php
session_start();
define('DB_HOST','localhost');
define('DB_NAME','renclouds');
define('DB_USER','renclouds');
define('DB_PASS','${DB_PASS}');

function db(){
  static \$pdo=null;
  if(!\$pdo){
    try{
      \$pdo=new PDO('mysql:host='.DB_HOST.';dbname='.DB_NAME.';charset=utf8mb4',
        DB_USER,DB_PASS,
        [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC]);
    }catch(PDOException \$e){ die('DB Error: '.\$e->getMessage()); }
  }
  return \$pdo;
}
function is_logged(){ return isset(\$_SESSION['user']); }
function is_admin(){ return is_logged() && \$_SESSION['user']['role']==='admin'; }
function require_login(){ if(!is_logged()){ header('Location: index.php'); exit; } }
function require_admin(){ if(!is_admin()){ header('Location: dashboard.php?err=forbidden'); exit; } }
function e(\$s){ return htmlspecialchars(\$s ?? '',ENT_QUOTES,'UTF-8'); }

function admin_badge(\$size=18){
  return '<svg class="verified-badge" width="'.\$size.'" height="'.\$size.'" viewBox="0 0 24 24" style="display:inline-block;vertical-align:middle;margin-left:4px;filter:drop-shadow(0 0 3px rgba(251,191,36,.8))">
    <path fill="url(#goldGrad)" stroke="#d97706" stroke-width="1.2"
      d="M12 1.5l2.6 2.1 3.3-.4 1.2 3.1 3.1 1.2-.4 3.3 2.1 2.6-2.1 2.6.4 3.3-3.1 1.2-1.2 3.1-3.3-.4L12 22.5l-2.6-2.1-3.3.4-1.2-3.1-3.1-1.2.4-3.3L-.9 12l2.1-2.6-.4-3.3 3.1-1.2 1.2-3.1 3.3.4L12 1.5z"/>
    <path fill="#fff" d="M10.6 16.2l-3.3-3.3 1.4-1.4 1.9 1.9 4.7-4.7 1.4 1.4-6.1 6.1z"/>
    <defs><linearGradient id="goldGrad" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#fde68a"/><stop offset="50%" stop-color="#fbbf24"/>
      <stop offset="100%" stop-color="#f59e0b"/></linearGradient></defs>
  </svg>';
}
PHP

# ==================================================
#  index.php  (LANDING PAGE + LOGIN/REGISTER)
# ==================================================
cat > index.php <<'PHP'
<?php
require 'config.php';
$tab = $_GET['tab'] ?? 'login';

// Redirect jika sudah login
if (is_logged()) {
  header('Location: '.($_SESSION['user']['role']==='admin'?'admin.php':'dashboard.php'));
  exit;
}

if ($_SERVER['REQUEST_METHOD']==='POST') {
  $a = $_POST['action'] ?? '';
  try {
    if ($a==='login') {
      $u = trim($_POST['username']); $p = $_POST['password'];
      $st = db()->prepare('SELECT * FROM users WHERE username=? OR email=? LIMIT 1');
      $st->execute([$u,$u]); $user=$st->fetch();
      if ($user && password_verify($p,$user['password'])) {
        $_SESSION['user']=$user;
        header('Location: '.($user['role']==='admin'?'admin.php':'dashboard.php')); exit;
      }
      header('Location: index.php?tab=login&err=bad'); exit;
    }
    if ($a==='register') {
      $u=trim($_POST['username']); $e=trim($_POST['email']); $p=$_POST['password'];
      if (strlen($u)<3||strlen($p)<6) { header('Location: index.php?tab=register&err=short'); exit; }
      $st=db()->prepare('SELECT id FROM users WHERE username=? OR email=?');
      $st->execute([$u,$e]);
      if ($st->fetch()) { header('Location: index.php?tab=register&err=exists'); exit; }
      db()->prepare('INSERT INTO users(username,email,password) VALUES(?,?,?)')
          ->execute([$u,$e,password_hash($p,PASSWORD_DEFAULT)]);
      header('Location: index.php?tab=login&ok=1'); exit;
    }
  } catch(Exception $ex){ header('Location: index.php?err=fail'); exit; }
}
?>
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>RenClouds · Free VPS Panel & AI Prompt</title>
<meta name="description" content="RenClouds - Free VPS Panel + AI Prompt + Public Chat Real-Time">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&display=swap" rel="stylesheet">
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<style>
*{margin:0;padding:0;box-sizing:border-box;font-family:'Inter',sans-serif}
body{background:#f5f7fb;color:#0f172a;line-height:1.6;overflow-x:hidden}
html{scroll-behavior:smooth}

/* ============ NAVBAR ============ */
.navbar{display:flex;align-items:center;justify-content:space-between;padding:.8rem 2rem;
  background:rgba(255,255,255,.85);backdrop-filter:blur(14px);-webkit-backdrop-filter:blur(14px);
  border-bottom:1px solid rgba(0,0,0,.05);position:sticky;top:0;z-index:100;box-shadow:0 4px 20px rgba(0,0,0,.02)}
.logo{display:flex;align-items:center;gap:.6rem;font-weight:800;font-size:1.4rem;
  text-decoration:none;letter-spacing:-.5px}
.logo i{font-size:1.7rem;background:linear-gradient(135deg,#6366f1,#a855f7);
  -webkit-background-clip:text;background-clip:text;color:transparent}
.logo span{background:linear-gradient(135deg,#6366f1,#a855f7,#ec4899);
  -webkit-background-clip:text;background-clip:text;color:transparent}
.nav-right{display:flex;align-items:center;gap:1rem}
.nav-btn{display:inline-flex;align-items:center;gap:.5rem;padding:.6rem 1.3rem;border-radius:12px;
  font-weight:600;font-size:.9rem;text-decoration:none;transition:.2s;border:none;cursor:pointer}
.nav-btn-login{background:transparent;color:#334155;border:1px solid #e2e8f0}
.nav-btn-login:hover{border-color:#6366f1;color:#6366f1;background:#f8fafc}
.nav-btn-primary{background:linear-gradient(135deg,#6366f1,#a855f7);color:#fff;
  box-shadow:0 8px 20px -6px rgba(99,102,241,.5)}
.nav-btn-primary:hover{transform:translateY(-2px);box-shadow:0 12px 25px -6px rgba(99,102,241,.6)}

/* ============ HERO ============ */
.hero{max-width:1200px;margin:0 auto;padding:4rem 2rem 3rem;text-align:center}
.badge{display:inline-flex;align-items:center;gap:.5rem;background:rgba(34,197,94,.1);
  color:#15803d;font-weight:600;font-size:.85rem;padding:.45rem 1.1rem;border-radius:100px;
  margin-bottom:1.5rem;border:1px solid rgba(34,197,94,.25)}
.badge i{color:#22c55e}
.hero h1{font-size:3.6rem;font-weight:800;line-height:1.15;letter-spacing:-1.8px;
  margin-bottom:1.2rem;color:#0f172a}
.hero h1 span{background:linear-gradient(135deg,#6366f1,#a855f7,#ec4899);
  -webkit-background-clip:text;background-clip:text;color:transparent}
.hero p{font-size:1.15rem;color:#64748b;max-width:740px;margin:0 auto 2.5rem}
.hero-buttons{display:flex;gap:1rem;justify-content:center;flex-wrap:wrap;margin-bottom:2rem}
.btn-hero{display:inline-flex;align-items:center;gap:.6rem;padding:.9rem 1.8rem;border-radius:14px;
  font-weight:600;font-size:1rem;text-decoration:none;transition:.2s;cursor:pointer;border:none}
.btn-primary{background:linear-gradient(135deg,#22c55e,#16a34a);color:#fff;
  box-shadow:0 10px 25px -5px rgba(34,197,94,.45)}
.btn-primary:hover{transform:translateY(-2px);box-shadow:0 15px 30px -5px rgba(34,197,94,.55)}
.btn-secondary{background:#fff;color:#0f172a;border:1px solid #e2e8f0}
.btn-secondary:hover{border-color:#6366f1;color:#6366f1;background:#f8fafc}

.hero-stats{display:flex;justify-content:center;gap:3rem;flex-wrap:wrap;margin-top:2rem}
.stat{text-align:center}
.stat .num{font-size:1.8rem;font-weight:800;
  background:linear-gradient(135deg,#6366f1,#a855f7);-webkit-background-clip:text;
  background-clip:text;color:transparent}
.stat .label{font-size:.85rem;color:#64748b;font-weight:500}

/* ============ FEATURES ============ */
.features{max-width:1200px;margin:0 auto;padding:2rem 2rem 4rem}
.section-title{text-align:center;margin-bottom:3rem}
.section-title h2{font-size:2.2rem;font-weight:800;letter-spacing:-.8px;color:#0f172a;margin-bottom:.6rem}
.section-title p{color:#64748b;font-size:1.05rem;max-width:600px;margin:0 auto}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(270px,1fr));gap:1.6rem}
.card{background:#fff;padding:2rem 1.7rem;border-radius:22px;border:1px solid rgba(0,0,0,.04);
  box-shadow:0 4px 20px rgba(0,0,0,.02);transition:.25s ease}
.card:hover{transform:translateY(-5px);box-shadow:0 22px 45px -14px rgba(0,0,0,.12);
  border-color:rgba(99,102,241,.25)}
.card-icon{width:60px;height:60px;display:flex;align-items:center;justify-content:center;
  border-radius:16px;margin-bottom:1.2rem;font-size:1.7rem;
  background:linear-gradient(135deg,rgba(99,102,241,.12),rgba(168,85,247,.12));color:#6366f1}
.card h3{font-size:1.15rem;font-weight:700;margin-bottom:.5rem;color:#0f172a}
.card p{color:#64748b;font-size:.92rem}

/* ============ MODAL LOGIN/REGISTER ============ */
.modal-overlay{position:fixed;inset:0;background:rgba(15,23,42,.55);backdrop-filter:blur(6px);
  display:none;align-items:center;justify-content:center;z-index:999;padding:20px}
.modal-overlay.active{display:flex}
.modal{background:#fff;width:100%;max-width:430px;border-radius:24px;padding:2.5rem;
  box-shadow:0 25px 60px rgba(0,0,0,.3);position:relative;animation:pop .3s ease}
@keyframes pop{from{transform:scale(.95);opacity:0}to{transform:scale(1);opacity:1}}
.modal-close{position:absolute;top:1rem;right:1rem;width:36px;height:36px;border-radius:10px;
  background:#f1f5f9;border:none;cursor:pointer;color:#64748b;font-size:1.1rem;transition:.2s}
.modal-close:hover{background:#e2e8f0;color:#0f172a}
.modal-logo{text-align:center;font-size:1.8rem;font-weight:800;margin-bottom:.3rem;
  background:linear-gradient(135deg,#6366f1,#a855f7);-webkit-background-clip:text;
  background-clip:text;color:transparent}
.modal-sub{text-align:center;color:#64748b;font-size:.9rem;margin-bottom:1.6rem}
.tabs{display:flex;background:#f1f5f9;border-radius:12px;padding:4px;margin-bottom:1.5rem}
.tabs a{flex:1;text-align:center;padding:.6rem;border-radius:9px;text-decoration:none;
  font-weight:600;font-size:.9rem;color:#64748b;transition:.2s}
.tabs a.active{background:#fff;color:#6366f1;box-shadow:0 2px 8px rgba(0,0,0,.06)}
.field{margin-bottom:1rem}
.field label{display:block;font-size:.85rem;font-weight:600;color:#334155;margin-bottom:.4rem}
.field input{width:100%;padding:.75rem 1rem;border:1px solid #e2e8f0;border-radius:12px;
  font-size:.95rem;transition:.2s}
.field input:focus{outline:none;border-color:#6366f1;box-shadow:0 0 0 3px rgba(99,102,241,.15)}
.btn-submit{width:100%;padding:.85rem;border:none;border-radius:12px;font-weight:700;
  font-size:1rem;color:#fff;cursor:pointer;background:linear-gradient(135deg,#6366f1,#a855f7);
  transition:.2s;box-shadow:0 8px 20px -6px rgba(99,102,241,.5)}
.btn-submit:hover{transform:translateY(-2px);box-shadow:0 12px 25px -6px rgba(99,102,241,.6)}
.msg{padding:.7rem 1rem;border-radius:10px;font-size:.85rem;margin-bottom:1rem;
  display:flex;gap:.5rem;align-items:center}
.err{background:#fef2f2;color:#dc2626;border:1px solid #fecaca}
.ok{background:#f0fdf4;color:#16a34a;border:1px solid #bbf7d0}

/* ============ FOOTER ============ */
footer{background:#fff;border-top:1px solid #e2e8f0;padding:2.5rem 2rem;text-align:center;
  color:#64748b;font-size:.88rem}
footer .socials{display:flex;justify-content:center;gap:1rem;margin-top:1rem}
footer .socials a{width:40px;height:40px;display:flex;align-items:center;justify-content:center;
  border-radius:10px;background:#f1f5f9;color:#64748b;font-size:1.1rem;transition:.2s}
footer .socials a:hover{background:#6366f1;color:#fff;transform:translateY(-3px)}

/* ============ RESPONSIVE ============ */
@media(max-width:768px){
  .hero h1{font-size:2.4rem}
  .hero p{font-size:1rem}
  .hero-stats{gap:1.8rem}
  .navbar{padding:.7rem 1.2rem}
  .logo{font-size:1.2rem}
  .nav-btn-login{display:none}
  .section-title h2{font-size:1.8rem}
}
@media(max-width:480px){
  .hero h1{font-size:2rem}
  .hero-buttons{flex-direction:column;align-items:stretch}
  .btn-hero{justify-content:center}
}
</style>
</head>
<body>

<!-- NAVBAR -->
<nav class="navbar">
  <a href="#" class="logo"><i class="fas fa-cloud-bolt"></i> <span>RenClouds</span></a>
  <div class="nav-right">
    <button class="nav-btn nav-btn-login" onclick="openModal('login')">
      <i class="fas fa-right-to-bracket"></i> Login
    </button>
    <button class="nav-btn nav-btn-primary" onclick="openModal('register')">
      <i class="fas fa-user-plus"></i> Register
    </button>
  </div>
</nav>

<!-- HERO -->
<section class="hero">
  <div class="badge"><i class="fas fa-circle"></i> Server Online · Gratis Sepenuhnya</div>
  <h1>Free VPS Panel <span>RenClouds</span><br>Deploy Instan, Selalu Online</h1>
  <p>Dapatkan VPS gratis dengan panel modern, performa tinggi, dan setup kilat. Kelola bot, website, atau project kamu langsung dari browser — plus AI Assistant 24/7 & Public Chat Real-Time.</p>
  <div class="hero-buttons">
    <button class="btn-hero btn-primary" onclick="openModal('register')">
      <i class="fas fa-gift"></i> Ambil VPS Gratis
    </button>
    <a href="#fitur" class="btn-hero btn-secondary">
      <i class="fas fa-circle-info"></i> Lihat Fitur
    </a>
  </div>
  <div class="hero-stats">
    <div class="stat"><div class="num">10K+</div><div class="label">Pengguna Aktif</div></div>
    <div class="stat"><div class="num">99.9%</div><div class="label">Uptime Server</div></div>
    <div class="stat"><div class="num">24/7</div><div class="label">Support Admin</div></div>
    <div class="stat"><div class="num">0 Rp</div><div class="label">Biaya Selamanya</div></div>
  </div>
</section>

<!-- FEATURES -->
<section class="features" id="fitur">
  <div class="section-title">
    <h2>Fitur Unggulan RenClouds</h2>
    <p>Semua yang kamu butuhkan untuk menjalankan project di cloud — cepat, aman, dan gratis.</p>
  </div>
  <div class="grid">
    <div class="card">
      <div class="card-icon"><i class="fas fa-bolt"></i></div>
      <h3>Deploy Instan</h3>
      <p>Buat server VPS hanya dalam hitungan detik. Tanpa antre, tanpa konfigurasi ribet.</p>
    </div>
    <div class="card">
      <div class="card-icon"><i class="fas fa-server"></i></div>
      <h3>Panel Modern</h3>
      <p>Panel kontrol intuitif untuk mengelola file, database, dan resource langsung dari browser.</p>
    </div>
    <div class="card">
      <div class="card-icon"><i class="fas fa-robot"></i></div>
      <h3>AI Assistant 24/7</h3>
      <p>Integrasi AI: catat, cari info, dan berpikir bersama AI kapan pun kamu butuh.</p>
    </div>
    <div class="card">
      <div class="card-icon"><i class="fas fa-comments"></i></div>
      <h3>Public Chat Real-Time</h3>
      <p>Ngobrol bareng member lain & admin. Admin punya badge emas bergerigi otomatis.</p>
    </div>
    <div class="card">
      <div class="card-icon"><i class="fas fa-lock"></i></div>
      <h3>Keamanan Ekstra</h3>
      <p>Proteksi DDoS dan isolasi container sehingga data project kamu tetap aman.</p>
    </div>
    <div class="card">
      <div class="card-icon"><i class="fas fa-infinity"></i></div>
      <h3>Gratis Selamanya</h3>
      <p>Tanpa biaya tersembunyi, tanpa masa aktif. Nikmati VPS gratis selama-lamanya.</p>
    </div>
  </div>
</section>

<!-- FOOTER -->
<footer>
  <p>&copy; <?= date('Y') ?> RenClouds. All rights reserved. Dibuat dengan <i class="fas fa-heart" style="color:#ec4899"></i> untuk komunitas.</p>
  <div class="socials">
    <a href="https://t.me/renclzaz" target="_blank" aria-label="Telegram Admin"><i class="fab fa-telegram"></i></a>
    <a href="https://t.me/rencloudspanelfree" target="_blank" aria-label="Channel Telegram"><i class="fab fa-telegram-plane"></i></a>
    <a href="https://youtube.com/@renmodz45?si=slqTL-hiHaz5WZAV" target="_blank" aria-label="YouTube Admin"><i class="fab fa-youtube"></i></a>
  </div>
</footer>

<!-- MODAL LOGIN/REGISTER -->
<div class="modal-overlay" id="authModal">
  <div class="modal">
    <button class="modal-close" onclick="closeModal()"><i class="fas fa-times"></i></button>
    <div class="modal-logo"><i class="fas fa-cloud-bolt"></i> RenClouds</div>
    <div class="modal-sub">Free VPS Panel &amp; AI Prompt</div>

    <?php if(isset($_GET['err'])): ?>
      <div class="msg err"><i class="fas fa-triangle-exclamation"></i>
      <?= e($_GET['err']==='bad'?'Username/password salah.':
            ($_GET['err']==='exists'?'Username/email sudah dipakai.':
            ($_GET['err']==='short'?'Username min 3, password min 6.':
            'Terjadi kesalahan.'))) ?>
      </div>
    <?php endif; ?>
    <?php if(isset($_GET['ok'])): ?>
      <div class="msg ok"><i class="fas fa-check"></i> Registrasi berhasil, silakan login.</div>
    <?php endif; ?>

    <div class="tabs">
      <a href="?tab=login" class="<?= $tab==='login'?'active':'' ?>">Login</a>
      <a href="?tab=register" class="<?= $tab==='register'?'active':'' ?>">Register</a>
    </div>

    <?php if($tab==='login'): ?>
    <form method="post">
      <input type="hidden" name="action" value="login">
      <div class="field"><label>Username / Email</label><input name="username" required></div>
      <div class="field"><label>Password</label><input type="password" name="password" required></div>
      <button class="btn-submit"><i class="fas fa-right-to-bracket"></i> Login</button>
    </form>
    <?php else: ?>
    <form method="post">
      <input type="hidden" name="action" value="register">
      <div class="field"><label>Username</label><input name="username" required minlength="3"></div>
      <div class="field"><label>Email</label><input type="email" name="email" required></div>
      <div class="field"><label>Password</label><input type="password" name="password" required minlength="6"></div>
      <button class="btn-submit"><i class="fas fa-user-plus"></i> Daftar</button>
    </form>
    <?php endif; ?>
  </div>
</div>

<script>
function openModal(tab){
  document.getElementById('authModal').classList.add('active');
  if(tab==='register') location.href='?tab=register';
  else location.href='?tab=login';
}
function closeModal(){
  document.getElementById('authModal').classList.remove('active');
  if(location.search) history.replaceState(null,'',location.pathname);
}
// Buka modal otomatis jika ada error/success dari PHP
<?php if(isset($_GET['err']) || isset($_GET['ok'])): ?>
document.getElementById('authModal').classList.add('active');
<?php endif; ?>
// Klik overlay untuk tutup
document.getElementById('authModal').addEventListener('click', function(e){
  if(e.target===this) closeModal();
});
</script>
</body>
</html>
PHP

# ==================================================
#  dashboard.php  (User Panel + Public Chat)
# ==================================================
cat > dashboard.php <<'PHP'
<?php
require 'config.php';
require_login();
$u = $_SESSION['user'];
$page = $_GET['page'] ?? 'home';

if ($_SERVER['REQUEST_METHOD']==='POST') {
  $act = $_POST['act'] ?? '';
  if ($act==='logout') { session_destroy(); header('Location: index.php'); exit; }
  if ($act==='add_vps') {
    $h = trim($_POST['hostname']);
    if ($h) db()->prepare('INSERT INTO vps(user_id,hostname) VALUES(?,?)')->execute([$u['id'],$h]);
    header('Location: dashboard.php?page=vps'); exit;
  }
  if ($act==='add_prompt') {
    $t = trim($_POST['title']); $c = trim($_POST['content']);
    if ($t && $c) db()->prepare('INSERT INTO prompts(user_id,title,content) VALUES(?,?,?)')->execute([$u['id'],$t,$c]);
    header('Location: dashboard.php?page=prompt'); exit;
  }
  if ($act==='send_chat') {
    $m = trim($_POST['message']);
    if ($m) db()->prepare('INSERT INTO chat(user_id,message) VALUES(?,?)')->execute([$u['id'],$m]);
    header('Location: dashboard.php?page=chat'); exit;
  }
}

$vps = db()->prepare('SELECT * FROM vps WHERE user_id=? ORDER BY created_at DESC');
$vps->execute([$u['id']]); $vps=$vps->fetchAll();

$prompts = db()->prepare('SELECT * FROM prompts WHERE user_id=? ORDER BY created_at DESC');
$prompts->execute([$u['id']]); $prompts=$prompts->fetchAll();

$chat = db()->query("SELECT c.*,u.username,u.role FROM chat c JOIN users u ON u.id=c.user_id ORDER BY c.id DESC LIMIT 100")->fetchAll();
$chat = array_reverse($chat);
?>
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Dashboard · RenClouds</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&display=swap" rel="stylesheet">
<style>
*{margin:0;padding:0;box-sizing:border-box;font-family:'Inter',sans-serif}
body{background:#f5f7fb;color:#0f172a;min-height:100vh}
.topbar{background:#fff;border-bottom:1px solid #e2e8f0;padding:.9rem 2rem;
  display:flex;align-items:center;justify-content:space-between;position:sticky;top:0;z-index:10}
.logo{font-weight:800;font-size:1.2rem;color:#6366f1;display:flex;align-items:center;gap:.5rem}
.userbox{display:flex;align-items:center;gap:1rem;font-size:.9rem}
.avatar{width:36px;height:36px;border-radius:50%;background:linear-gradient(135deg,#6366f1,#a855f7);
  color:#fff;display:flex;align-items:center;justify-content:center;font-weight:700}
.btn{display:inline-flex;align-items:center;gap:.5rem;padding:.55rem 1.1rem;border-radius:10px;
  font-weight:600;font-size:.88rem;text-decoration:none;border:none;cursor:pointer;transition:.2s}
.btn-primary{background:linear-gradient(135deg,#6366f1,#a855f7);color:#fff;
  box-shadow:0 6px 16px -6px rgba(99,102,241,.5)}
.btn-primary:hover{transform:translateY(-2px)}
.btn-danger{background:#fef2f2;color:#dc2626;border:1px solid #fecaca}
.btn-danger:hover{background:#fee2e2}
.layout{display:flex;min-height:calc(100vh - 62px)}
.sidebar{width:240px;background:#fff;border-right:1px solid #e2e8f0;padding:1.2rem .8rem}
.sidebar a{display:flex;align-items:center;gap:.8rem;padding:.8rem 1rem;border-radius:12px;
  color:#475569;text-decoration:none;font-weight:500;font-size:.9rem;margin-bottom:.3rem;transition:.2s}
.sidebar a:hover,.sidebar a.active{background:linear-gradient(135deg,rgba(99,102,241,.1),rgba(168,85,247,.1));color:#6366f1}
.sidebar a i{width:20px;text-align:center}
.content{flex:1;padding:2rem;max-width:1100px;margin:0 auto}
.card{background:#fff;border-radius:20px;padding:1.6rem;border:1px solid rgba(0,0,0,.05);
  box-shadow:0 4px 20px rgba(0,0,0,.03);margin-bottom:1.2rem}
.card h3{font-size:1.05rem;margin-bottom:1rem;display:flex;align-items:center;gap:.5rem}
.card h3 i{color:#6366f1}
.hero{background:linear-gradient(135deg,#6366f1,#a855f7);color:#fff;border-radius:20px;
  padding:2rem;margin-bottom:1.5rem}
.hero h2{font-size:1.6rem;margin-bottom:.4rem}
.hero p{opacity:.9;font-size:.95rem}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:1rem;margin-bottom:1.5rem}
.stat{background:#fff;border-radius:16px;padding:1.2rem;border:1px solid rgba(0,0,0,.05)}
.stat .num{font-size:1.8rem;font-weight:800;background:linear-gradient(135deg,#6366f1,#a855f7);
  -webkit-background-clip:text;background-clip:text;color:transparent}
.stat .lbl{font-size:.82rem;color:#64748b;font-weight:500}
table{width:100%;border-collapse:collapse;font-size:.88rem}
th,td{padding:.7rem .5rem;text-align:left;border-bottom:1px solid #f1f5f9}
th{color:#64748b;font-weight:600;font-size:.78rem;text-transform:uppercase}
.badge{display:inline-block;padding:.2rem .7rem;border-radius:100px;font-size:.75rem;font-weight:600}
.bg-active{background:#f0fdf4;color:#16a34a}
.bg-pending{background:#fffbeb;color:#d97706}
.bg-suspended{background:#fef2f2;color:#dc2626}
input,textarea{width:100%;padding:.7rem 1rem;border:1px solid #e2e8f0;border-radius:10px;
  font-size:.9rem;font-family:inherit;margin-bottom:.6rem}
input:focus,textarea:focus{outline:none;border-color:#6366f1;box-shadow:0 0 0 3px rgba(99,102,241,.15)}
.chat-box{height:420px;overflow-y:auto;background:#f8fafc;border-radius:14px;padding:1rem;
  border:1px solid #e2e8f0;margin-bottom:1rem}
.chat-msg{display:flex;gap:.6rem;margin-bottom:.8rem;align-items:flex-start}
.chat-msg .av{width:34px;height:34px;border-radius:50%;background:linear-gradient(135deg,#6366f1,#a855f7);
  color:#fff;display:flex;align-items:center;justify-content:center;font-weight:700;font-size:.8rem;flex-shrink:0}
.chat-msg.admin .av{background:linear-gradient(135deg,#fbbf24,#f59e0b)}
.chat-msg .body{background:#fff;padding:.55rem .9rem;border-radius:12px;font-size:.88rem;
  box-shadow:0 1px 3px rgba(0,0,0,.04);max-width:75%}
.chat-msg.admin .body{background:linear-gradient(135deg,#fffbeb,#fef3c7);border:1px solid #fde68a}
.chat-msg .name{font-weight:700;font-size:.82rem;margin-bottom:.15rem;display:flex;align-items:center;gap:.2rem}
.chat-msg.admin .name{color:#b45309}
.chat-msg .time{font-size:.7rem;color:#94a3b8;margin-top:.2rem}
.chat-form{display:flex;gap:.5rem}
.chat-form input{flex:1;margin:0}
.chat-form button{padding:.7rem 1.2rem;border:none;border-radius:10px;background:linear-gradient(135deg,#6366f1,#a855f7);
  color:#fff;font-weight:600;cursor:pointer;transition:.2s}
.chat-form button:hover{transform:translateY(-2px)}
.empty{text-align:center;color:#94a3b8;padding:2rem;font-size:.9rem}
@media(max-width:768px){
  .layout{flex-direction:column}
  .sidebar{width:100%;border-right:none;border-bottom:1px solid #e2e8f0;display:flex;overflow-x:auto;padding:.6rem}
  .sidebar a{white-space:nowrap;margin-bottom:0;margin-right:.3rem}
  .sidebar hr{display:none}
  .content{padding:1rem}
}
</style>
</head>
<body>

<div class="topbar">
  <div class="logo"><i class="fas fa-cloud-bolt"></i> RenClouds</div>
  <div class="userbox">
    <div class="avatar"><?= strtoupper(substr($u['username'],0,1)) ?></div>
    <span><strong><?= e($u['username']) ?></strong></span>
    <form method="post" style="display:inline">
      <input type="hidden" name="act" value="logout">
      <button class="btn btn-danger"><i class="fas fa-right-from-bracket"></i> Logout</button>
    </form>
  </div>
</div>

<div class="layout">
  <aside class="sidebar">
    <a href="?page=home" class="<?= $page==='home'?'active':'' ?>"><i class="fas fa-house"></i> Beranda</a>
    <a href="?page=vps" class="<?= $page==='vps'?'active':'' ?>"><i class="fas fa-server"></i> Get VPS</a>
    <a href="?page=prompt" class="<?= $page==='prompt'?'active':'' ?>"><i class="fas fa-terminal"></i> Prompt AI</a>
    <a href="?page=chat" class="<?= $page==='chat'?'active':'' ?>"><i class="fas fa-comments"></i> Public Chat</a>
    <hr style="border:none;border-top:1px solid #f1f5f9;margin:.8rem 0">
    <a href="index.php"><i class="fas fa-arrow-left"></i> Keluar</a>
  </aside>

  <main class="content">
  <?php if($page==='home'): ?>
    <div class="hero">
      <h2>Selamat datang, <?= e($u['username']) ?>! 👋</h2>
      <p>Kelola VPS gratis, simpan prompt AI, dan ngobrol di Public Chat.</p>
    </div>
    <div class="grid">
      <div class="stat"><div class="num"><?= count($vps) ?></div><div class="lbl">VPS Aktif</div></div>
      <div class="stat"><div class="num"><?= count($prompts) ?></div><div class="lbl">Prompt Tersimpan</div></div>
      <div class="stat"><div class="num"><?= $u['vps_quota'] ?></div><div class="lbl">Kuota VPS</div></div>
    </div>
    <div class="card">
      <h3><i class="fas fa-bolt"></i> Quick Action</h3>
      <a href="?page=vps" class="btn btn-primary"><i class="fas fa-plus"></i> Minta VPS Baru</a>
      <a href="?page=chat" class="btn btn-primary"><i class="fas fa-comments"></i> Public Chat</a>
    </div>

  <?php elseif($page==='vps'): ?>
    <div class="card">
      <h3><i class="fas fa-server"></i> Request VPS Gratis</h3>
      <form method="post">
        <input type="hidden" name="act" value="add_vps">
        <input name="hostname" placeholder="Hostname (contoh: mybot.renclouds.com)" required>
        <button class="btn btn-primary"><i class="fas fa-paper-plane"></i> Kirim Request</button>
      </form>
    </div>
    <div class="card">
      <h3><i class="fas fa-list"></i> Daftar VPS Kamu</h3>
      <?php if(!$vps): ?>
        <div class="empty"><i class="fas fa-inbox" style="font-size:2rem;display:block;margin-bottom:.5rem"></i>Belum ada VPS.</div>
      <?php else: ?>
      <table>
        <thead><tr><th>Hostname</th><th>IP</th><th>OS</th><th>Status</th></tr></thead>
        <tbody>
        <?php foreach($vps as $v): ?>
          <tr>
            <td><strong><?= e($v['hostname']) ?></strong></td>
            <td><?= e($v['ip_address'] ?: '-') ?></td>
            <td><?= e($v['os']) ?></td>
            <td><span class="badge bg-<?= $v['status'] ?>"><?= e($v['status']) ?></span></td>
          </tr>
        <?php endforeach; ?>
        </tbody>
      </table>
      <?php endif; ?>
    </div>

  <?php elseif($page==='prompt'): ?>
    <div class="card">
      <h3><i class="fas fa-plus-circle"></i> Simpan Prompt AI</h3>
      <form method="post">
        <input type="hidden" name="act" value="add_prompt">
        <input name="title" placeholder="Judul prompt" required>
        <textarea name="content" rows="4" placeholder="Isi prompt..." required></textarea>
        <button class="btn btn-primary"><i class="fas fa-save"></i> Simpan</button>
      </form>
    </div>
    <div class="card">
      <h3><i class="fas fa-bookmark"></i> Prompt Tersimpan</h3>
      <?php if(!$prompts): ?>
        <div class="empty">Belum ada prompt.</div>
      <?php else: foreach($prompts as $p): ?>
        <div style="background:#f8fafc;border:1px solid #e2e8f0;border-radius:12px;padding:1rem;margin-bottom:.8rem">
          <strong style="color:#6366f1"><?= e($p['title']) ?></strong>
          <p style="font-size:.85rem;color:#475569;margin-top:.3rem;white-space:pre-wrap"><?= e($p['content']) ?></p>
        </div>
      <?php endforeach; endif; ?>
    </div>

  <?php elseif($page==='chat'): ?>
    <div class="card">
      <h3><i class="fas fa-comments"></i> Public Chat <span style="background:#ef4444;color:#fff;font-size:.7rem;padding:.15rem .55rem;border-radius:100px;margin-left:.4rem">LIVE</span></h3>
      <div class="chat-box" id="chatBox">
        <?php if(!$chat): ?>
          <div class="empty">Belum ada pesan. Jadilah yang pertama!</div>
        <?php else: foreach($chat as $c): $isAdmin = $c['role']==='admin'; ?>
          <div class="chat-msg <?= $isAdmin?'admin':'' ?>">
            <div class="av"><?= strtoupper(substr($c['username'],0,1)) ?></div>
            <div class="body">
              <div class="name"><?= e($c['username']) ?><?= $isAdmin ? admin_badge(16) : '' ?></div>
              <div><?= nl2br(e($c['message'])) ?></div>
              <div class="time"><?= date('H:i', strtotime($c['created_at'])) ?></div>
            </div>
          </div>
        <?php endforeach; endif; ?>
      </div>
      <form method="post" class="chat-form">
        <input type="hidden" name="act" value="send_chat">
        <input name="message" placeholder="Tulis pesan..." required autocomplete="off">
        <button><i class="fas fa-paper-plane"></i> Kirim</button>
      </form>
    </div>
    <script>
      const box = document.getElementById('chatBox');
      if (box) box.scrollTop = box.scrollHeight;
      setInterval(() => {
        fetch('api/chat_feed.php').then(r=>r.text()).then(html=>{
          if (box && html.trim()) { box.innerHTML = html; box.scrollTop = box.scrollHeight; }
        }).catch(()=>{});
      }, 3000);
    </script>

  <?php endif; ?>
  </main>
</div>
</body>
</html>
PHP

# ==================================================
#  api/chat_feed.php
# ==================================================
cat > api/chat_feed.php <<'PHP'
<?php
require '../config.php';
require_login();

$chat = db()->query("SELECT c.*,u.username,u.role FROM chat c JOIN users u ON u.id=c.user_id ORDER BY c.id DESC LIMIT 100")->fetchAll();
$chat = array_reverse($chat);
if(!$chat){ echo '<div class="empty">Belum ada pesan. Jadilah yang pertama!</div>'; exit; }

foreach($chat as $c){
  $isAdmin = $c['role']==='admin';
  echo '<div class="chat-msg '.($isAdmin?'admin':'').'">';
  echo '<div class="av">'.strtoupper(substr($c['username'],0,1)).'</div>';
  echo '<div class="body">';
  echo '<div class="name">'.e($c['username']).($isAdmin?admin_badge(16):'').'</div>';
  echo '<div>'.nl2br(e($c['message'])).'</div>';
  echo '<div class="time">'.date('H:i', strtotime($c['created_at'])).'</div>';
  echo '</div></div>';
}
PHP

# ==================================================
#  admin.php
# ==================================================
cat > admin.php <<'PHP'
<?php
require 'config.php';
require_admin();
$u = $_SESSION['user'];

if ($_SERVER['REQUEST_METHOD']==='POST') {
  $act = $_POST['act'] ?? '';
  if ($act==='logout') { session_destroy(); header('Location: index.php'); exit; }
  if ($act==='del_user' && isset($_POST['id'])) {
    db()->prepare('DELETE FROM users WHERE id=? AND role!="admin"')->execute([(int)$_POST['id']]);
    header('Location: admin.php?page=users'); exit;
  }
  if ($act==='vps_status' && isset($_POST['id'], $_POST['status'])) {
    db()->prepare('UPDATE vps SET status=? WHERE id=?')->execute([$_POST['status'], (int)$_POST['id']]);
    header('Location: admin.php?page=vps'); exit;
  }
  if ($act==='send_chat') {
    $m = trim($_POST['message']);
    if ($m) db()->prepare('INSERT INTO chat(user_id,message) VALUES(?,?)')->execute([$u['id'],$m]);
    header('Location: admin.php?page=chat'); exit;
  }
  if ($act==='del_chat' && isset($_POST['id'])) {
    db()->prepare('DELETE FROM chat WHERE id=?')->execute([(int)$_POST['id']]);
    header('Location: admin.php?page=chat'); exit;
  }
}

$page = $_GET['page'] ?? 'home';
$stats = [
  'users'   => db()->query('SELECT COUNT(*) c FROM users')->fetch()['c'],
  'vps'     => db()->query('SELECT COUNT(*) c FROM vps')->fetch()['c'],
  'prompts' => db()->query('SELECT COUNT(*) c FROM prompts')->fetch()['c'],
  'chat'    => db()->query('SELECT COUNT(*) c FROM chat')->fetch()['c'],
];

$users   = db()->query('SELECT * FROM users ORDER BY id DESC')->fetchAll();
$vpsAll  = db()->query('SELECT v.*,u.username FROM vps v JOIN users u ON u.id=v.user_id ORDER BY v.id DESC')->fetchAll();
$chatAll = db()->query('SELECT c.*,u.username,u.role FROM chat c JOIN users u ON u.id=c.user_id ORDER BY c.id DESC LIMIT 100')->fetchAll();
$chatAll = array_reverse($chatAll);
?>
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Admin · RenClouds</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&display=swap" rel="stylesheet">
<style>
*{margin:0;padding:0;box-sizing:border-box;font-family:'Inter',sans-serif}
body{background:#f5f7fb;color:#0f172a;min-height:100vh}
.topbar{background:#fff;border-bottom:1px solid #e2e8f0;padding:.9rem 2rem;
  display:flex;align-items:center;justify-content:space-between;position:sticky;top:0;z-index:10}
.logo{font-weight:800;font-size:1.2rem;background:linear-gradient(135deg,#f59e0b,#fbbf24);
  -webkit-background-clip:text;background-clip:text;color:transparent;display:flex;align-items:center;gap:.5rem}
.userbox{display:flex;align-items:center;gap:1rem;font-size:.9rem}
.avatar{width:36px;height:36px;border-radius:50%;background:linear-gradient(135deg,#f59e0b,#fbbf24);
  color:#fff;display:flex;align-items:center;justify-content:center;font-weight:700}
.btn{display:inline-flex;align-items:center;gap:.5rem;padding:.55rem 1.1rem;border-radius:10px;
  font-weight:600;font-size:.88rem;text-decoration:none;border:none;cursor:pointer;transition:.2s}
.btn-primary{background:linear-gradient(135deg,#f59e0b,#fbbf24);color:#fff;
  box-shadow:0 6px 16px -6px rgba(245,158,11,.5)}
.btn-primary:hover{transform:translateY(-2px)}
.btn-danger{background:#fef2f2;color:#dc2626;border:1px solid #fecaca}
.btn-danger:hover{background:#fee2e2}
.btn-sm{padding:.35rem .7rem;font-size:.78rem;border-radius:8px}
.layout{display:flex;min-height:calc(100vh - 62px)}
.sidebar{width:240px;background:#fff;border-right:1px solid #e2e8f0;padding:1.2rem .8rem}
.sidebar a{display:flex;align-items:center;gap:.8rem;padding:.8rem 1rem;border-radius:12px;
  color:#475569;text-decoration:none;font-weight:500;font-size:.9rem;margin-bottom:.3rem;transition:.2s}
.sidebar a:hover,.sidebar a.active{background:linear-gradient(135deg,rgba(245,158,11,.1),rgba(251,191,36,.1));color:#b45309}
.sidebar a i{width:20px;text-align:center}
.content{flex:1;padding:2rem;max-width:1200px;margin:0 auto}
.card{background:#fff;border-radius:20px;padding:1.6rem;border:1px solid rgba(0,0,0,.05);
  box-shadow:0 4px 20px rgba(0,0,0,.03);margin-bottom:1.2rem}
.card h3{font-size:1.05rem;margin-bottom:1rem;display:flex;align-items:center;gap:.5rem}
.card h3 i{color:#f59e0b}
.hero{background:linear-gradient(135deg,#f59e0b,#fbbf24);color:#fff;border-radius:20px;
  padding:2rem;margin-bottom:1.5rem;display:flex;align-items:center;gap:1rem}
.hero h2{font-size:1.5rem;margin-bottom:.4rem}
.hero p{opacity:.92;font-size:.92rem}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:1rem;margin-bottom:1.5rem}
.stat{background:#fff;border-radius:16px;padding:1.2rem;border:1px solid rgba(0,0,0,.05)}
.stat .num{font-size:1.8rem;font-weight:800;background:linear-gradient(135deg,#f59e0b,#fbbf24);
  -webkit-background-clip:text;background-clip:text;color:transparent}
.stat .lbl{font-size:.82rem;color:#64748b;font-weight:500}
table{width:100%;border-collapse:collapse;font-size:.88rem}
th,td{padding:.7rem .5rem;text-align:left;border-bottom:1px solid #f1f5f9}
th{color:#64748b;font-weight:600;font-size:.78rem;text-transform:uppercase}
.badge{display:inline-block;padding:.2rem .7rem;border-radius:100px;font-size:.75rem;font-weight:600}
.bg-active{background:#f0fdf4;color:#16a34a}
.bg-pending{background:#fffbeb;color:#d97706}
.bg-suspended{background:#fef2f2;color:#dc2626}
.bg-admin{background:linear-gradient(135deg,#fef3c7,#fde68a);color:#b45309}
input,textarea,select{width:100%;padding:.7rem 1rem;border:1px solid #e2e8f0;border-radius:10px;
  font-size:.9rem;font-family:inherit;margin-bottom:.6rem}
input:focus,textarea:focus,select:focus{outline:none;border-color:#f59e0b;box-shadow:0 0 0 3px rgba(245,158,11,.15)}
.chat-box{height:440px;overflow-y:auto;background:#f8fafc;border-radius:14px;padding:1rem;
  border:1px solid #e2e8f0;margin-bottom:1rem}
.chat-msg{display:flex;gap:.6rem;margin-bottom:.8rem;align-items:flex-start}
.chat-msg .av{width:34px;height:34px;border-radius:50%;background:linear-gradient(135deg,#6366f1,#a855f7);
  color:#fff;display:flex;align-items:center;justify-content:center;font-weight:700;font-size:.8rem;flex-shrink:0}
.chat-msg.admin .av{background:linear-gradient(135deg,#fbbf24,#f59e0b)}
.chat-msg .body{background:#fff;padding:.55rem .9rem;border-radius:12px;font-size:.88rem;
  box-shadow:0 1px 3px rgba(0,0,0,.04);max-width:75%}
.chat-msg.admin .body{background:linear-gradient(135deg,#fffbeb,#fef3c7);border:1px solid #fde68a}
.chat-msg .name{font-weight:700;font-size:.82rem;margin-bottom:.15rem;display:flex;align-items:center;gap:.2rem}
.chat-msg.admin .name{color:#b45309}
.chat-msg .time{font-size:.7rem;color:#94a3b8;margin-top:.2rem}
.chat-form{display:flex;gap:.5rem}
.chat-form input{flex:1;margin:0}
.chat-form button{padding:.7rem 1.2rem;border:none;border-radius:10px;background:linear-gradient(135deg,#f59e0b,#fbbf24);
  color:#fff;font-weight:600;cursor:pointer;transition:.2s}
.chat-form button:hover{transform:translateY(-2px)}
.empty{text-align:center;color:#94a3b8;padding:2rem;font-size:.9rem}
@media(max-width:768px){
  .layout{flex-direction:column}
  .sidebar{width:100%;border-right:none;border-bottom:1px solid #e2e8f0;display:flex;overflow-x:auto;padding:.6rem}
  .sidebar a{white-space:nowrap;margin-bottom:0;margin-right:.3rem}
  .sidebar hr{display:none}
  .content{padding:1rem}
}
</style>
</head>
<body>

<div class="topbar">
  <div class="logo"><i class="fas fa-crown"></i> RenClouds Admin</div>
  <div class="userbox">
    <div class="avatar"><i class="fas fa-crown"></i></div>
    <span><strong><?= e($u['username']) ?></strong> <?= admin_badge(18) ?></span>
    <form method="post" style="display:inline">
      <input type="hidden" name="act" value="logout">
      <button class="btn btn-danger"><i class="fas fa-right-from-bracket"></i> Logout</button>
    </form>
  </div>
</div>

<div class="layout">
  <aside class="sidebar">
    <a href="?page=home" class="<?= $page==='home'?'active':'' ?>"><i class="fas fa-house"></i> Dashboard</a>
    <a href="?page=users" class="<?= $page==='users'?'active':'' ?>"><i class="fas fa-users"></i> Users</a>
    <a href="?page=vps" class="<?= $page==='vps'?'active':'' ?>"><i class="fas fa-server"></i> VPS</a>
    <a href="?page=chat" class="<?= $page==='chat'?'active':'' ?>"><i class="fas fa-comments"></i> Chat</a>
    <hr style="border:none;border-top:1px solid #f1f5f9;margin:.8rem 0">
    <a href="dashboard.php"><i class="fas fa-user"></i> Mode User</a>
    <a href="index.php"><i class="fas fa-arrow-left"></i> Keluar</a>
  </aside>

  <main class="content">
  <?php if($page==='home'): ?>
    <div class="hero">
      <i class="fas fa-crown" style="font-size:2.5rem;opacity:.8"></i>
      <div>
        <h2>Selamat datang, Admin <?= e($u['username']) ?>! 👑</h2>
        <p>Kendali penuh RenClouds. Kelola user, VPS, dan pantau Public Chat.</p>
      </div>
    </div>
    <div class="grid">
      <div class="stat"><div class="num"><?= $stats['users'] ?></div><div class="lbl">Total Users</div></div>
      <div class="stat"><div class="num"><?= $stats['vps'] ?></div><div class="lbl">Total VPS</div></div>
      <div class="stat"><div class="num"><?= $stats['prompts'] ?></div><div class="lbl">Total Prompt</div></div>
      <div class="stat"><div class="num"><?= $stats['chat'] ?></div><div class="lbl">Pesan Chat</div></div>
    </div>
    <div class="card">
      <h3><i class="fas fa-bolt"></i> Quick Action</h3>
      <a href="?page=chat" class="btn btn-primary"><i class="fas fa-comments"></i> Public Chat</a>
      <a href="?page=users" class="btn btn-primary"><i class="fas fa-users"></i> Kelola Users</a>
      <a href="?page=vps" class="btn btn-primary"><i class="fas fa-server"></i> Approve VPS</a>
    </div>

  <?php elseif($page==='users'): ?>
    <div class="card">
      <h3><i class="fas fa-users"></i> Daftar Users</h3>
      <table>
        <thead><tr><th>ID</th><th>Username</th><th>Email</th><th>Role</th><th>Aksi</th></tr></thead>
        <tbody>
        <?php foreach($users as $usr): ?>
          <tr>
            <td><?= $usr['id'] ?></td>
            <td><strong><?= e($usr['username']) ?></strong><?= $usr['role']==='admin'?admin_badge(16):'' ?></td>
            <td><?= e($usr['email']) ?></td>
            <td><span class="badge <?= $usr['role']==='admin'?'bg-admin':'bg-active' ?>"><?= e($usr['role']) ?></span></td>
            <td>
              <?php if($usr['role']!=='admin'): ?>
              <form method="post" style="display:inline" onsubmit="return confirm('Hapus?')">
                <input type="hidden" name="act" value="del_user">
                <input type="hidden" name="id" value="<?= $usr['id'] ?>">
                <button class="btn btn-danger btn-sm"><i class="fas fa-trash"></i></button>
              </form>
              <?php else: ?>—<?php endif; ?>
            </td>
          </tr>
        <?php endforeach; ?>
        </tbody>
      </table>
    </div>

  <?php elseif($page==='vps'): ?>
    <div class="card">
      <h3><i class="fas fa-server"></i> Semua VPS Request</h3>
      <table>
        <thead><tr><th>ID</th><th>User</th><th>Hostname</th><th>Status</th><th>Ubah</th></tr></thead>
        <tbody>
        <?php foreach($vpsAll as $v): ?>
          <tr>
            <td><?= $v['id'] ?></td>
            <td><?= e($v['username']) ?></td>
            <td><?= e($v['hostname']) ?></td>
            <td><span class="badge bg-<?= $v['status'] ?>"><?= $v['status'] ?></span></td>
            <td>
              <form method="post" style="display:flex;gap:.3rem">
                <input type="hidden" name="act" value="vps_status">
                <input type="hidden" name="id" value="<?= $v['id'] ?>">
                <select name="status" style="width:auto;padding:.3rem;font-size:.78rem;margin:0">
                  <option value="pending" <?= $v['status']==='pending'?'selected':'' ?>>pending</option>
                  <option value="active" <?= $v['status']==='active'?'selected':'' ?>>active</option>
                  <option value="suspended" <?= $v['status']==='suspended'?'selected':'' ?>>suspended</option>
                </select>
                <button class="btn btn-primary btn-sm"><i class="fas fa-check"></i></button>
              </form>
            </td>
          </tr>
        <?php endforeach; ?>
        </tbody>
      </table>
    </div>

  <?php elseif($page==='chat'): ?>
    <div class="card">
      <h3><i class="fas fa-comments"></i> Public Chat (Admin) <span style="background:#fbbf24;color:#fff;font-size:.7rem;padding:.15rem .55rem;border-radius:100px;margin-left:.4rem">GOLD</span></h3>
      <div class="chat-box" id="adminChat">
        <?php if(!$chatAll): ?>
          <div class="empty">Belum ada pesan.</div>
        <?php else: foreach($chatAll as $c): $isAdmin = $c['role']==='admin'; ?>
          <div class="chat-msg <?= $isAdmin?'admin':'' ?>">
            <div class="av"><?= strtoupper(substr($c['username'],0,1)) ?></div>
            <div class="body">
              <div class="name"><?= e($c['username']) ?><?= $isAdmin ? admin_badge(16) : '' ?></div>
              <div><?= nl2br(e($c['message'])) ?></div>
              <div class="time"><?= date('d M H:i', strtotime($c['created_at'])) ?></div>
            </div>
            <form method="post" style="margin-left:auto" onsubmit="return confirm('Hapus pesan?')">
              <input type="hidden" name="act" value="del_chat">
              <input type="hidden" name="id" value="<?= $c['id'] ?>">
              <button class="btn btn-danger btn-sm" style="opacity:.5"><i class="fas fa-trash"></i></button>
            </form>
          </div>
        <?php endforeach; endif; ?>
      </div>
      <form method="post" class="chat-form">
        <input type="hidden" name="act" value="send_chat">
        <input name="message" placeholder="Balas sebagai Admin..." required autocomplete="off">
        <button><i class="fas fa-paper-plane"></i> Kirim</button>
      </form>
    </div>
    <script>
      const box = document.getElementById('adminChat');
      if (box) box.scrollTop = box.scrollHeight;
      setInterval(() => {
        fetch('api/chat_feed.php').then(r=>r.text()).then(html=>{
          if (box && html.trim()) { box.innerHTML = html; box.scrollTop = box.scrollHeight; }
        }).catch(()=>{});
      }, 3000);
    </script>

  <?php endif; ?>
  </main>
</div>
</body>
</html>
PHP

# ---------- NGINX ----------
NGINX_CONF="/etc/nginx/sites-available/renclouds"
cat > "$NGINX_CONF" <<NGX
server {
  listen 80;
  server_name ${DOMAIN} www.${DOMAIN};
  root ${WEBROOT};
  index index.php;
  client_max_body_size 50M;

  location / { try_files \$uri \$uri/ /index.php?\$query_string; }
  location ~ \.php\$ {
    include snippets/fastcgi-php.conf;
    fastcgi_pass ${PHP_SOCK};
    fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
  }
  location ~ /\.ht { deny all; }
}
NGX

ln -sf "$NGINX_CONF" /etc/nginx/sites-enabled/renclouds
rm -f /etc/nginx/sites-enabled/default
nginx -t && systemctl reload nginx
echo -e "${GRN}[OK] Nginx aktif.${NC}"

# ---------- SSL ----------
echo -e "${CYN}[*] Minta SSL...${NC}"
certbot --nginx -d "$DOMAIN" -d "www.$DOMAIN" --non-interactive --agree-tos -m "$EMAIL" --redirect || \
  echo -e "${YLW}[!] SSL gagal, lanjut tanpa SSL.${NC}"

# ---------- FIREWALL ----------
ufw allow OpenSSH
ufw allow 'Nginx Full'
ufw --force enable
systemctl enable --now fail2ban
echo -e "${GRN}[OK] Firewall & Fail2Ban aktif.${NC}"

chown -R www-data:www-data "$WEBROOT"
chmod -R 755 "$WEBROOT"

cat > /root/renclouds-info.txt <<INFO
==========================================
 REN CLOUDS — INFORMASI
==========================================
URL         : https://${DOMAIN}
Admin URL   : https://${DOMAIN}/admin.php
Username    : admin
Password    : Ren12#
DB Pass     : ${DB_PASS}
==========================================
JANGAN SEBAR AKUN ADMIN!
INFO

echo -e "\n${GRN}==============================================="
echo -e "   INSTALASI SELESAI!"
echo -e "===============================================${NC}"
echo -e "  Web      : ${CYN}https://${DOMAIN}${NC}"
echo -e "  Admin    : ${CYN}https://${DOMAIN}/admin.php${NC}"
echo -e "  Username : ${YLW}admin${NC}"
echo -e "  Password : ${YLW}Ren12#${NC}"
echo -e "  Info     : ${CYN}/root/renclouds-info.txt${NC}"
echo -e "\n${RED}JANGAN SEBAR AKUN ADMIN!${NC}\n"
