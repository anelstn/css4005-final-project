#!/usr/bin/env bash
# Zero-downtime rotation of the app_rw password with MySQL dual passwords:
# 1) new value into SSM  2) MySQL accepts old AND new  3) pods restart with the new one
# 4) old password discarded. The new password is never printed or put on a command line.
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -euo pipefail
cd "$(dirname "$0")"
PREFIX=${PREFIX:-ci-anel-sultanbek-1245}
NET="10.39.10.0/255.255.254.0"
# rotate on the VM the app really writes to (after a failover that is the old replica)
DB_HOST=$(aws ssm get-parameter --name "/$PREFIX/app/db_host" --query Parameter.Value --output text)
case "$DB_HOST" in 10.39.21.*) DB_ROLE=mysql-replica ;; *) DB_ROLE=mysql-primary ;; esac
echo "app writes to $DB_HOST ($DB_ROLE)"
NEW=$(python -c "import secrets,string;s='!#%*()-_=+:?.,';a=string.ascii_letters+string.digits+s
while True:
  p=''.join(secrets.choice(a) for _ in range(24))
  if sum(c in s for c in p)>=2 and any(c.isupper() for c in p) and any(c.islower() for c in p) and sum(c.isdigit() for c in p)>=2: print(p); break")
aws ssm put-parameter --name "/$PREFIX/db/app_rw_password" --type SecureString --value "$NEW" --overwrite >/dev/null
unset NEW
echo "1/4 new password stored in SSM"
TARGET_ROLE=$DB_ROLE ./ssm-run.sh "PW=\$(aws ssm get-parameter --with-decryption --name /$PREFIX/db/app_rw_password --query Parameter.Value --output text); mysql -e \"ALTER USER 'app_rw'@'$NET' IDENTIFIED BY '\$PW' RETAIN CURRENT PASSWORD\"; unset PW; echo 2/4 dual password active"
./ssm-run.sh "campus-sync-secrets && kubectl -n campus rollout restart deploy/campus-jobs && kubectl -n campus rollout status deploy/campus-jobs --timeout=300s && echo 3/4 pods use the new password"
TARGET_ROLE=$DB_ROLE ./ssm-run.sh "mysql -e \"ALTER USER 'app_rw'@'$NET' DISCARD OLD PASSWORD\"; echo 4/4 old password discarded"