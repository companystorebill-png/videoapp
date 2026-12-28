#!/bin/sh
# root se chalayein: database + uploaded files, 7 din tak
set -eu
umask 077
DIR=/var/backups/videoapp
DAY=$(date +%F)
mkdir -p "$DIR"
runuser -u postgres -- pg_dump -Fc videoapp > "$DIR/db-$DAY.dump"
mkdir -p /srv/videoapp/backend/media
tar -czf "$DIR/media-$DAY.tar.gz" -C /srv/videoapp/backend media
find "$DIR" -type f -mtime +7 -delete
