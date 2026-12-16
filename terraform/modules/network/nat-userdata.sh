#!/bin/bash
# NAT instance (Amazon Linux 2023, t3.micro): IP forwarding + masquerade. No secrets here.
# (t3.nano was OOM-killed by dnf here, which left the private subnets offline.)
set -euo pipefail
echo "net.ipv4.ip_forward = 1" > /etc/sysctl.d/90-nat.conf
sysctl --system
for i in 1 2 3; do dnf install -y --setopt=install_weak_deps=False nftables && break; sleep 10; done
IFACE=$(ip route show default | awk '{print $5; exit}')
cat > /etc/sysconfig/nftables.conf <<NFT
flush ruleset
table ip nat {
  chain postrouting {
    type nat hook postrouting priority 100; policy accept;
    oifname "$IFACE" masquerade
  }
}
NFT
systemctl enable --now nftables
systemctl restart nftables
nft list ruleset
# security patches once the NAT is already working
(dnf install -y dnf-automatic \
  && sed -i 's/^apply_updates.*/apply_updates = yes/; s/^upgrade_type.*/upgrade_type = security/' /etc/dnf/automatic.conf \
  && systemctl enable --now dnf-automatic.timer) >/var/log/nat-patching.log 2>&1 &
