#!/usr/bin/env bash
# Hits the site through the ALB every 0.5 s and prints one line per failure plus a
# summary on Ctrl-C. Run it in a second terminal during every drill/rollout.
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -uo pipefail
PREFIX=${PREFIX:-ci-anel-sultanbek-1245}
ALB=${ALB:-$(aws ssm get-parameter --name /$PREFIX/platform/alb_dns --query Parameter.Value --output text)}
ok=0; fail=0; start=$(date +%s)
trap 'echo; echo "probe: ok=$ok fail=$fail duration=$(( $(date +%s)-start ))s"; exit 0' INT
while :; do
  code=$(curl -sk -o /tmp/probe.out -w '%{http_code}' --max-time 3 "https://$ALB/api/items?limit=1")
  if [ "$code" = "200" ]; then ok=$((ok+1)); else fail=$((fail+1)); echo "$(date +%T) FAIL $code"; fi
  [ $(( (ok+fail) % 20 )) -eq 0 ] && echo "$(date +%T) ok=$ok fail=$fail served-by=$(curl -sk --max-time 3 https://$ALB/info | grep -o '"hostname":"[^"]*"')"
  sleep 0.5
done