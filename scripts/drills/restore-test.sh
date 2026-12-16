#!/usr/bin/env bash
# Restore test: newest logical backup from S3 -> fresh database campus_restore_test
# on the primary, row count compared with production, duration measured vs RTO (4 h).
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -euo pipefail
cd "$(dirname "$0")/.."
PREFIX=${PREFIX:-ci-anel-sultanbek-1245}
TARGET_ROLE=mysql-primary ./ssm-run.sh "set -e; . /etc/campus/db.env; T0=\$(date +%s)
KEY=\$(aws s3 ls s3://\$BUCKET/backups/mysql/dump/ --recursive | sort | tail -1 | awk '{print \$4}')
echo restoring \$KEY
aws s3 cp s3://\$BUCKET/\$KEY - | gunzip | sed -e 's/\`campus\`/\`campus_restore_test\`/g' | mysql
echo production rows: \$(mysql -NBe 'SELECT COUNT(*) FROM campus.items')
echo restored rows:   \$(mysql -NBe 'SELECT COUNT(*) FROM campus_restore_test.items')
mysql -e 'SELECT id,title,created_at FROM campus_restore_test.items ORDER BY id DESC LIMIT 3'
echo RESTORE DURATION: \$(( \$(date +%s)-T0 ))s  '(RTO 4 h = 14400 s)'
mysql -e 'DROP DATABASE campus_restore_test'"