#!/usr/bin/env bash
# Creates the shared workshop cluster. Run this the week before, never live.
# Needs: gcloud (logged in), kubectl, a Google Cloud project with billing.
set -euo pipefail

export PROJECT_ID="${PROJECT_ID:-$(gcloud config get project)}"
export REGION="${REGION:-asia-south1}"          # Mumbai: closest region to Colombo
export CLUSTER_NAME="${CLUSTER_NAME:-devfest-sandbox}"
export ROUTER_REF="${ROUTER_REF:-main}"          # pin to a release tag before the event

echo "==> 1. Autopilot cluster with the managed Agent Sandbox add-on"
gcloud beta container clusters create-auto "${CLUSTER_NAME}" \
  --project="${PROJECT_ID}" \
  --location="${REGION}" \
  --enable-agent-sandbox

gcloud container clusters get-credentials "${CLUSTER_NAME}" --location="${REGION}"

echo "==> 2. Check which Agent Sandbox API versions the add-on serves"
kubectl api-resources | grep -i agents || true
echo "   If you only see v1alpha1, change apiVersion in the YAML files to v1alpha1."

echo "==> 3. Sandbox Router (sits between callers and sandbox pods)"
rm -rf /tmp/agent-sandbox
git clone --depth 1 --branch "${ROUTER_REF}" https://github.com/kubernetes-sigs/agent-sandbox.git /tmp/agent-sandbox
kubectl apply -k /tmp/agent-sandbox/sandbox-router/deploy/
kubectl -n agent-sandbox-system rollout status deploy/sandbox-router --timeout=180s

echo "==> 4. Namespace, template and warm pool for the workshop"
kubectl create namespace sandboxes --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f "$(dirname "$0")/sandbox-template.yaml"
kubectl apply -f "$(dirname "$0")/sandbox-warmpool.yaml"

echo "==> 5. Wait for warm sandboxes"
sleep 20
kubectl -n sandboxes get sandboxwarmpool,sandboxes

echo "Done. Next: deploy the gateway (see gateway/README section in the main README)."
