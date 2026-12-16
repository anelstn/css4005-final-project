"""CI checks tied to the personal variant (CSS4005, prefix ci-anel-sultanbek-1245).

* the variant values in terraform/terraform.tfvars are the ones the platform must use;
* passwords generated with the same rules as terraform/modules/secrets satisfy the
  variant password policy (min length 13, symbol required) in the app checker;
* weak passwords are rejected;
* attachments on S3 are served through short-lived presigned URLs.
"""

import re
import secrets
import string
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import pytest

from app.security import check_password
from app.storage import S3Storage

ROOT = Path(__file__).resolve().parents[1]
TFVARS = (ROOT / "terraform" / "terraform.tfvars").read_text(encoding="utf-8")
SECRETS_TF = (ROOT / "terraform" / "modules" / "secrets" / "main.tf").read_text(encoding="utf-8")


def tfvar(name: str) -> str:
    m = re.search(rf'^\s*{name}\s*=\s*"?([^"\n#]+)"?', TFVARS, re.MULTILINE)
    assert m, f"{name} missing in terraform.tfvars"
    return m.group(1).strip()


MIN_LEN = int(tfvar("password_min_length"))
REQUIRE_SYMBOL = tfvar("password_require_symbol") == "true"


def test_variant_values_present():
    assert tfvar("prefix") == "ci-anel-sultanbek-1245"
    assert tfvar("vpc_cidr") == "10.39.0.0/16"
    assert tfvar("db_engine") == "mysql"
    assert tfvar("cluster_type") == "k3s-on-autoscaled-vms"
    assert tfvar("traffic_pattern") == "steady"
    assert int(tfvar("hpa_cpu_target")) == 70
    assert int(tfvar("alert_cpu_pct")) == 70
    assert int(tfvar("alert_5xx_per_min")) == 10
    assert int(tfvar("backup_retention_days")) == 14
    assert int(tfvar("monthly_budget_usd")) == 25
    assert int(tfvar("rpo_minutes")) == 15
    assert MIN_LEN == 13
    assert REQUIRE_SYMBOL is True


def test_hpa_manifest_uses_variant_target():
    hpa = (ROOT / "k8s" / "app" / "hpa.yaml").read_text(encoding="utf-8")
    assert re.search(r"averageUtilization:\s*70\b", hpa)
    assert re.search(r"minReplicas:\s*2\b", hpa)


# Same rules as random_password in terraform/modules/secrets/main.tf
OVERRIDE_SPECIAL = re.search(r'override_special\s*=\s*"([^"]+)"', SECRETS_TF).group(1)
GEN_LENGTH = int(re.search(r"db_password_length\s*=\s*(\d+)", TFVARS).group(1))


def generate_like_terraform() -> str:
    pools = [string.ascii_uppercase, string.ascii_lowercase, string.digits, OVERRIDE_SPECIAL]
    chars = [secrets.choice(p) for p in pools for _ in range(2)]  # min_upper/lower/numeric/special = 2
    alphabet = "".join(pools)
    chars += [secrets.choice(alphabet) for _ in range(GEN_LENGTH - len(chars))]
    secrets.SystemRandom().shuffle(chars)
    return "".join(chars)


def test_terraform_password_settings_meet_policy():
    assert GEN_LENGTH >= MIN_LEN
    assert re.search(r"min_special\s*=\s*2", SECRETS_TF)
    # quotes, backslash and $ would break shell/SQL quoting in the startup scripts
    assert not set(OVERRIDE_SPECIAL) & set("'\"\\$`")


@pytest.mark.parametrize("_", range(200))
def test_generated_passwords_pass_app_checker(_):
    result = check_password(generate_like_terraform(), MIN_LEN, REQUIRE_SYMBOL)
    assert result["ok"], result


@pytest.mark.parametrize(
    "weak,rule",
    [
        ("Sh0rt!Pass", "min_length"),  # 10 chars < 13
        ("NoSymbolsHere2026", "has_symbol"),
        ("alllowercase!2026", "has_upper"),
        ("ALLUPPERCASE!2026", "has_lower"),
        ("NoDigitsAtAll!!", "has_digit"),
        ("password", "not_common"),
    ],
)
def test_weak_passwords_rejected(weak, rule):
    result = check_password(weak, MIN_LEN, REQUIRE_SYMBOL)
    assert result["ok"] is False
    assert result["rules"][rule] is False


def test_presigned_url_is_short_lived(monkeypatch):
    monkeypatch.setenv("AWS_ACCESS_KEY_ID", "testing")
    monkeypatch.setenv("AWS_SECRET_ACCESS_KEY", "testing")
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-1")
    url = S3Storage("ci-anel-sultanbek-1245-files").presign("items/1/abc", "cv.pdf", 300)
    q = parse_qs(urlparse(url).query)
    assert "ci-anel-sultanbek-1245-files" in url
    assert q["X-Amz-Expires"] == ["300"]  # 5 minutes
    assert q["X-Amz-Algorithm"] == ["AWS4-HMAC-SHA256"]
