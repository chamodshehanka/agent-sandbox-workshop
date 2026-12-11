#!/usr/bin/env bash
# Run right before going on stage:  ./preflight.sh
# Checks the kind cluster, warm pool, sandbox smoke test and the Gemini key,
# then prints GO (live demos), USE REPLAY (cluster fine, Gemini not) or NO GO.
# Costs 1 Gemini request.
set -uo pipefail
cd "$(dirname "$0")"
CLUSTER=devfest-local
PY=.venv/bin/python; [ -x "$PY" ] || PY=python3
[ -f ../.env ] && { set -a; source ../.env; set +a; }
export MODEL="${MODEL:-gemini-3.6-flash}"

ok()   { printf '  \033[32mOK\033[0m    %s\n' "$1"; }
bad()  { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; }
CLUSTER_OK=1; SMOKE_OK=1; GEMINI_OK=1

echo "==> 1. kind cluster"
state=$(docker inspect -f '{{.State.Status}}' "$CLUSTER-control-plane" 2>/dev/null || echo missing)
if [ "$state" != running ]; then
  bad "node container is '$state'. Fix: docker start $CLUSTER-control-plane (or ../infra/local/setup-kind.sh)"
  CLUSTER_OK=0
else
  kubectl config use-context "kind-$CLUSTER" >/dev/null 2>&1
  ready=$(kubectl get nodes -o jsonpath='{.items[0].status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
  if [ "$ready" = True ]; then ok "node Ready"; else bad "node not Ready (got '${ready:-no answer}')"; CLUSTER_OK=0; fi
fi

echo "==> 2. warm pool"
if [ $CLUSTER_OK = 1 ]; then
  warm=$(kubectl -n sandboxes get sandboxwarmpool python-box-pool -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
  if [ "${warm:-0}" -ge 1 ]; then ok "$warm ready sandboxes in python-box-pool"
  else bad "no ready sandboxes (kubectl -n sandboxes get pods)"; CLUSTER_OK=0; fi
else
  bad "skipped (cluster down)"
fi

echo "==> 3. sandbox smoke test"
if [ $CLUSTER_OK = 1 ]; then
  "$PY" setup_demo.py >/dev/null
  if "$PY" smoke_test_local.py 2>&1 | sed 's/^/        /'; then ok "smoke test passed"
  else bad "smoke test failed (see above)"; SMOKE_OK=0; fi
else
  bad "skipped (cluster down)"; SMOKE_OK=0
fi

echo "==> 4. Gemini key ($MODEL)"
if [ -z "${GOOGLE_API_KEY:-}" ]; then
  bad "GOOGLE_API_KEY not set (put it in ../.env)"; GEMINI_OK=0
else
  msg=$("$PY" - <<'EOF' 2>&1
import os
from google import genai
from google.genai import types
c = genai.Client(http_options=types.HttpOptions(
    api_version="v1beta", timeout=20000, retry_options=types.HttpRetryOptions(attempts=1)))
try:
    r = c.models.generate_content(model=os.environ["MODEL"], contents="Reply with the word ok.")
    print("OK", (r.text or "").strip()[:20])
except Exception as e:
    print("ERR", str(e).split(".")[0][:160])
EOF
)
  msg=$(echo "$msg" | tail -1)
  case "$msg" in
    OK*) ok "Gemini responded" ;;
    *)   bad "Gemini: ${msg#ERR }"; GEMINI_OK=0 ;;
  esac
fi

echo
if [ $CLUSTER_OK = 1 ] && [ $SMOKE_OK = 1 ] && [ $GEMINI_OK = 1 ]; then
  printf '\033[1;32mVERDICT: GO\033[0m  run the demos live\n'
elif [ $CLUSTER_OK = 1 ] && [ $SMOKE_OK = 1 ]; then
  printf '\033[1;33mVERDICT: USE REPLAY\033[0m  sandbox is fine, Gemini is not. Add --replay to every demo command.\n'
else
  printf '\033[1;31mVERDICT: NO GO\033[0m  fix the cluster first. Unsafe demos still work with --replay; safe demos need the cluster.\n'
  exit 1
fi
