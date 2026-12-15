#!/usr/bin/env bash
set -euo pipefail

METALLB_VERSION="0.16.2"
KIND_NETWORK="kind"

# Detect the IPv4 subnet of the existing kind Docker network.
KIND_ADDRESS_RANGE=$(
  docker network inspect "$KIND_NETWORK" |
    jq -r '.[0].IPAM.Config[] | select(.Subnet | contains(".")) | .Subnet'
)

if [[ -z "$KIND_ADDRESS_RANGE" ]]; then
  echo "ERROR: Could not find an IPv4 subnet for Docker network '$KIND_NETWORK'."
  exit 1
fi

echo "kind IPv4 subnet: $KIND_ADDRESS_RANGE"

# This script currently supports /16 networks with x.y.0.0/16 format.
if [[ "$KIND_ADDRESS_RANGE" =~ ^([0-9]+\.[0-9]+)\.0\.0/16$ ]]; then
  PREFIX="${BASH_REMATCH[1]}"
  LB_ADDRESS_RANGE="${PREFIX}.255.200-${PREFIX}.255.250"
else
  echo "ERROR: Unsupported kind subnet: $KIND_ADDRESS_RANGE"
  exit 1
fi

echo "MetalLB address pool: $LB_ADDRESS_RANGE"

# Install MetalLB (native mode; sufficient for Layer 2).
kubectl apply -f \
  "https://raw.githubusercontent.com/metallb/metallb/v${METALLB_VERSION}/config/manifests/metallb-native.yaml"

# Wait for MetalLB components.
kubectl rollout status deployment/controller \
  -n metallb-system --timeout=180s

kubectl rollout status daemonset/speaker \
  -n metallb-system --timeout=180s

# Configure the address pool.
kubectl apply -f - <<EOF
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata:
  name: default
  namespace: metallb-system
spec:
  addresses:
    - ${LB_ADDRESS_RANGE}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata:
  name: default
  namespace: metallb-system
spec:
  ipAddressPools:
    - default
EOF

echo "MetalLB installation and configuration completed."
