#!/usr/bin/env bash
# Evidence for §5.6: replication status, one denied action per limited role,
# weak password rejected by validate_password and by the app checker.
# Windows Git Bash: put the AWS CLI on PATH if it is installed but not found
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"  # Git Bash: keep /ci-anel-.../ SSM names as they are
command -v aws >/dev/null 2>&1 || for d in "/c/Program Files/Amazon/AWSCLIV2" "$HOME/AppData/Local/Programs/Amazon/AWSCLIV2" "/c/Users/$USERNAME/AppData/Local/Programs/Amazon/AWSCLIV2"; do [ -x "$d/aws.exe" ] && { export PATH="$PATH:$d"; break; }; done
set -euo pipefail
cd "$(dirname "$0")/.."
PREFIX=${PREFIX:-ci-anel-sultanbek-1245}
echo "=== replication status (replica) ==="
TARGET_ROLE=mysql-replica ./ssm-run.sh "mysql -e 'SHOW REPLICA STATUS\G' | egrep 'Source_Host|Replica_IO_Running|Replica_SQL_Running|Seconds_Behind_Source|Executed_Gtid_Set'"
echo "=== password policy in MySQL (weak password rejected) ==="
TARGET_ROLE=mysql-primary ./ssm-run.sh "mysql -e \"SHOW VARIABLES LIKE 'validate_password%'\"; mysql -e \"CREATE USER 'weak'@'localhost' IDENTIFIED BY 'Short1!'\" || echo '-> rejected as expected'; mysql -e \"CREATE USER 'weak2'@'localhost' IDENTIFIED BY 'NoSymbolPassword2026'\" || echo '-> rejected as expected (no symbol)'"
echo "=== app_ro: INSERT denied (from the replica host, password from SSM) ==="
TARGET_ROLE=mysql-replica ./ssm-run.sh "PW=\$(aws ssm get-parameter --with-decryption --name /$PREFIX/db/app_ro_password --query Parameter.Value --output text); MYSQL_PWD=\$PW mysql -h 10.39.20.10 -u app_ro --get-server-public-key campus -e 'SELECT COUNT(*) FROM items; INSERT INTO items(title,description,created_at) VALUES(\"x\",\"\",NOW())' || echo '-> denied as expected'"
echo "=== app_rw: DROP TABLE / CREATE USER denied (from an app pod) ==="
./ssm-run.sh "kubectl -n campus exec deploy/campus-jobs -- python -c \"
import pymysql,os
pw=open('/run/secrets/campus/db_password').read().strip()
host=os.environ['DB_URL'].split('@')[1].split(':')[0]
c=pymysql.connect(host=host,user='app_rw',password=pw,database='campus').cursor()
c.execute('SELECT COUNT(*) FROM items'); print('select ok', c.fetchone())
for q in ['DROP TABLE items', 'CREATE USER x IDENTIFIED BY \\\"Aa1!aaaaaaaaaaa\\\"', 'SELECT * FROM mysql.user']:
    try: c.execute(q); print('UNEXPECTED OK', q)
    except Exception as e: print('denied:', q, '->', e.args)
\""
echo "=== app checker ==="
ALB=$(aws ssm get-parameter --name /$PREFIX/platform/alb_dns --query Parameter.Value --output text)
curl -sk -X POST "https://$ALB/api/admin/check-password" -H 'content-type: application/json' -d '{"password":"Short1!"}'; echo
curl -sk -X POST "https://$ALB/api/admin/check-password" -H 'content-type: application/json' -d '{"password":"Campus-Jobs#2026x"}'; echo