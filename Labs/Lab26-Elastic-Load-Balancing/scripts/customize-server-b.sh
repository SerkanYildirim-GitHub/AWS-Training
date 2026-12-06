#!/bin/bash
# Observed substitutions; run only on the AMI-cloned Server B.
set -euo pipefail
sudo sed -i \
  -e 's/#FF9900/#00BFFF/g' \
  -e 's/Web Server A/Web Server B/g' \
  -e 's/us-east-1a/us-east-1b/g' \
  -e 's/EC2 User Data/Custom AMI Clone/g' \
  /var/www/html/index.html
hostname
grep -E 'Web Server|Availability Zone|Deployment|#00BFFF' /var/www/html/index.html
curl -I http://localhost
