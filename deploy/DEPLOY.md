# Deploy (Ubuntu 24.04 VPS, root login)

Pehle domain ka A record server ke IP par lagayein. api.example.com ko apne domain se badlein.

## 1. Packages aur user
    apt update && apt install -y python3-venv postgresql caddy git ufw
    ufw allow OpenSSH && ufw allow 80 && ufw allow 443 && ufw enable
    adduser --system --group --home /srv/videoapp videoapp
    chmod 755 /srv/videoapp

## 2. Code
videoapp folder ka content /srv/videoapp mein copy karein (git clone ya scp), phir:

    cd /srv/videoapp
    python3 -m venv venv
    venv/bin/pip install -r backend/requirements-prod.txt
    mkdir -p backend/media
    chown -R videoapp:videoapp backend

## 3. Database (psql ke andar password apna likhein)
    runuser -u postgres -- psql
    CREATE USER videoapp WITH PASSWORD 'YAHAN_PASSWORD';
    CREATE DATABASE videoapp OWNER videoapp;
    \q

## 4. Environment
    cp deploy/videoapp.env.example /etc/videoapp.env
    python3 -c "import secrets; print(secrets.token_urlsafe(50))"
    nano /etc/videoapp.env        # SECRET_KEY, password (sirf letters aur numbers), domain
    chmod 600 /etc/videoapp.env

## 5. Migrate aur admin
    cd /srv/videoapp/backend
    set -a; . /etc/videoapp.env; set +a
    runuser -u videoapp -- ../venv/bin/python manage.py migrate
    ../venv/bin/python manage.py collectstatic --noinput
    runuser -u videoapp -- ../venv/bin/python manage.py createsuperuser

## 6. Service aur HTTPS
    cp /srv/videoapp/deploy/videoapp.service /etc/systemd/system/
    cp /srv/videoapp/deploy/Caddyfile /etc/caddy/Caddyfile
    nano /etc/caddy/Caddyfile     # apna domain
    systemctl daemon-reload
    systemctl enable --now videoapp
    systemctl restart caddy

## 7. Backup (roz raat 2 baje)
    echo "0 2 * * * root sh /srv/videoapp/deploy/backup.sh" > /etc/cron.d/videoapp-backup
    sh /srv/videoapp/deploy/backup.sh && ls -lh /var/backups/videoapp
Backup ki ek copy server se bahar bhi rakhein.

## Check
    curl -i https://api.example.com/api/projects/     # 401 aana chahiye
    journalctl -u videoapp -n 50                      # error dekhne ke liye
