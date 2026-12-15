#!/usr/bin/env bash
# Pulls StevenBlack's adult-content hosts list and turns it into one domain per line.
set -euo pipefail
cd "$(dirname "$0")/.."
curl -fsSL https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/porn-only/hosts \
  | awk '$1=="0.0.0.0" && $2!="0.0.0.0" {print tolower($2)}' | sort -u > Resources/adult-domains.txt
wc -l Resources/adult-domains.txt
