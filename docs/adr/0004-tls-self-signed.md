# ADR-0004: HTTPS with a self-signed certificate imported into ACM

**Status:** accepted

## Context
HTTPS is required on the ALB. I have no domain, so ACM cannot issue a validated certificate.

## Decision
Terraform (`tls` provider) generates an RSA-2048 key and a self-signed certificate for the ALB
DNS name, imports it into ACM, and the ALB listens on 443 with
`ELBSecurityPolicy-TLS13-1-2-2021-06`; port 80 only redirects (301) to 443.

## Consequences
* (+) Traffic is encrypted in transit; no cost.
* (−) Browsers show "Your connection is not private" because no trusted CA signed the cert;
  `curl -k` / k6 `insecureSkipTLSVerify` are needed. With a real domain I would use a
  Route 53 zone + ACM DNS-validated certificate (free, auto-renewed) and remove the warning.
* (−) The private key is in Terraform state → state lives in the encrypted private S3 bucket.