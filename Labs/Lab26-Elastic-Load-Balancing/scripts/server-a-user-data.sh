#!/bin/bash
# Reconstructed equivalent for Amazon Linux 2023; not the original captured user-data text.
set -euo pipefail
dnf install -y httpd
cat > /var/www/html/index.html <<'HTML'
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>SY-AWS-Training | Elastic Load Balancing</title>
<style>body{font-family:Arial,sans-serif;background:#232F3E;color:white;text-align:center;padding:60px 20px}h1{color:#FF9900}section{max-width:640px;margin:24px auto;padding:30px;border:2px solid #FF9900;border-radius:14px}p{margin:12px}</style></head>
<body><h1>SY-AWS-Training by SRKN</h1><h2>AWS Elastic Load Balancing</h2><section>
<h2>Web Server A</h2>
<p>Region: US East (N. Virginia)</p>
<p>Availability Zone: us-east-1a</p>
<p>Deployment: EC2 User Data</p>
<p>Status: Online</p>
</section></body></html>
HTML
systemctl enable --now httpd
curl -fsSI http://localhost/index.html
