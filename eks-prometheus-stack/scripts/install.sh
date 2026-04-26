#!/usr/bin/env bash
# install.sh — Provisions EKS cluster + full Prometheus observability stack
# Usage: ./scripts/install.sh

set -euo pipefail

CLUSTER_NAME="sai-devops-prod"
REGION="ap-south-1"
NAMESPACE="monitoring"
GRAFANA_PASSWORD="${GRAFANA_ADMIN_PASSWORD:-Admin@1234}"

echo "╔══════════════════════════════════════════════════════╗"
echo "║   EKS + Prometheus Stack — Full Install              ║"
echo "╚══════════════════════════════════════════════════════╝"
echo ""

# ── Step 1: Create EKS Cluster ───────────────────────────────────────────────
echo "[1/7] Creating EKS cluster: ${CLUSTER_NAME}..."
eksctl create cluster -f eksctl/cluster.yaml
echo "      ✅ Cluster created."

# ── Step 2: Update kubeconfig ────────────────────────────────────────────────
echo "[2/7] Updating kubeconfig..."
aws eks update-kubeconfig --region "${REGION}" --name "${CLUSTER_NAME}"
kubectl cluster-info
echo "      ✅ kubeconfig updated."

# ── Step 3: Apply namespaces & RBAC ─────────────────────────────────────────
echo "[3/7] Applying namespaces and RBAC..."
kubectl apply -f manifests/namespace.yaml
kubectl apply -f manifests/servicemonitor.yaml
echo "      ✅ Namespaces and RBAC applied."

# ── Step 4: Install AWS Load Balancer Controller ─────────────────────────────
echo "[4/7] Installing AWS Load Balancer Controller..."
helm repo add eks https://aws.github.io/eks-charts && helm repo update
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
    -n kube-system \
    --set clusterName="${CLUSTER_NAME}" \
    --set serviceAccount.create=false \
    --set serviceAccount.name=aws-load-balancer-controller
echo "      ✅ Load Balancer Controller installed."

# ── Step 5: Add Prometheus Helm repo ─────────────────────────────────────────
echo "[5/7] Adding Prometheus Community Helm repo..."
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
echo "      ✅ Repo added."

# ── Step 6: Deploy kube-prometheus-stack ─────────────────────────────────────
echo "[6/7] Deploying kube-prometheus-stack..."
kubectl apply -f manifests/alertmanager-config.yaml

helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
    --namespace "${NAMESPACE}" \
    --create-namespace \
    --values helm/prometheus-values.yaml \
    --set grafana.adminPassword="${GRAFANA_PASSWORD}" \
    --wait --timeout 10m
echo "      ✅ Prometheus stack deployed."

# ── Step 7: Print access info ────────────────────────────────────────────────
echo "[7/7] Fetching access info..."
echo ""
echo "╔══════════════════════════════════════════════════════╗"
echo "║   Stack Ready! Access Details:                       ║"
echo "╠══════════════════════════════════════════════════════╣"

GRAFANA_POD=$(kubectl get pods -n "${NAMESPACE}" \
    -l "app.kubernetes.io/name=grafana" -o jsonpath="{.items[0].metadata.name}")
echo "║  Grafana port-forward:"
echo "║    kubectl port-forward -n ${NAMESPACE} ${GRAFANA_POD} 3000:3000"
echo "║    URL: http://localhost:3000"
echo "║    User: admin  |  Pass: ${GRAFANA_PASSWORD}"
echo "║"

PROM_POD=$(kubectl get pods -n "${NAMESPACE}" \
    -l "app.kubernetes.io/name=prometheus" -o jsonpath="{.items[0].metadata.name}")
echo "║  Prometheus port-forward:"
echo "║    kubectl port-forward -n ${NAMESPACE} ${PROM_POD} 9090:9090"
echo "║    URL: http://localhost:9090"
echo "╚══════════════════════════════════════════════════════╝"
