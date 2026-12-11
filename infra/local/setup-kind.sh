#!/usr/bin/env bash
# Local rehearsal cluster on your laptop (kind + Docker Desktop). No cloud credits needed.
# Needs: Docker Desktop running (give it 4+ CPUs, 6+ GB RAM), kind, kubectl.
#   brew install kind kubectl
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
CLUSTER=devfest-local
# Pinned: "latest" drifts, and the router manifest on main points at an image tag that does not exist.
AGENT_SANDBOX_VERSION=v1.0.14

echo "==> 1. kind cluster"
kind get clusters | grep -qx "$CLUSTER" || kind create cluster --name "$CLUSTER"
kubectl config use-context "kind-$CLUSTER"

echo "==> 2. Agent Sandbox controller + extensions (open source release)"
kubectl apply -f https://github.com/kubernetes-sigs/agent-sandbox/releases/download/$AGENT_SANDBOX_VERSION/sandbox-with-extensions.yaml
kubectl -n agent-sandbox-system rollout status deploy --timeout=180s
kubectl api-resources | grep -i agents

echo "==> 3. Sandbox Router"
rm -rf /tmp/agent-sandbox
git clone --depth 1 --branch "$AGENT_SANDBOX_VERSION" https://github.com/kubernetes-sigs/agent-sandbox.git /tmp/agent-sandbox
kubectl apply -k /tmp/agent-sandbox/sandbox-router/deploy/
# deploy/ references sandbox-router-go:latest, which is not published; use the release tag.
kubectl -n agent-sandbox-system set image deploy/sandbox-router \
  sandbox-router="registry.k8s.io/agent-sandbox/sandbox-router-go:$AGENT_SANDBOX_VERSION"
kubectl -n agent-sandbox-system rollout status deploy/sandbox-router --timeout=180s

echo "==> 4. Workshop namespace, local template, small warm pool"
kubectl create namespace sandboxes --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f "$HERE/sandbox-template-local.yaml"
kubectl apply -f "$HERE/sandbox-warmpool-local.yaml"

echo "==> 5. Waiting for warm sandboxes (first image pull can take a few minutes)"
for i in $(seq 1 60); do
  ready=$(kubectl -n sandboxes get pods --no-headers 2>/dev/null | grep -c Running || true)
  echo "   running sandbox pods: $ready"; [ "$ready" -ge 2 ] && break; sleep 10
done
kubectl -n sandboxes get sandboxwarmpool,sandboxes,pods
echo "Done. Smoke test: python stage/smoke_test_local.py"
