#!/bin/bash
# Reusable variant of the observed setup. Run with a on A, b on B.
set -euo pipefail
case "${1:-}" in a|b) server="$1";; *) echo 'Usage: create-paths.sh a|b' >&2; exit 2;; esac
hostname
sudo mkdir -p "/var/www/html/server-${server}"
sudo cp /var/www/html/index.html "/var/www/html/server-${server}/index.html"
ls -l "/var/www/html/server-${server}/"
curl -fsSI "http://localhost/server-${server}/"
