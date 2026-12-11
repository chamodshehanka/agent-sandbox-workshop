# What Could Possibly Go Wrong? Sandboxing AI Agents on Google Cloud

Demo kit for the Google DevFest workshop by Chamod Perera.

Attendees chat with an ADK + Gemini agent in Colab, break it on purpose, then move its code execution into **Agent Sandbox on GKE**. They never touch Kubernetes: a small gateway is the only door into the cluster.

```
Colab notebook ──HTTPS + workshop key──> Gateway (FastAPI) ──SDK──> Sandbox Router ──> Sandbox pod (gVisor)
                                          │                                       ▲
                                          └── creates SandboxClaim ──> warm pool ─┘
```

## Folder map

| Path | What it is |
| --- | --- |
| `infra/setup.sh` | Creates the Autopilot cluster, router, namespace, template and warm pool |
| `infra/sandbox-template.yaml` | The "box": gVisor, no egress, no service account token, CPU and memory limits |
| `infra/sandbox-warmpool.yaml` | 40 pre-warmed sandboxes |
| `infra/sandbox-claim-example.yaml` | One claim, for the "behind the curtain" stage demo |
| `gateway/` | FastAPI service that claims a sandbox, runs code, returns output, deletes the sandbox |
| `notebook/sandboxing_ai_agents_workshop.ipynb` | The attendee notebook (Labs 1 to 4 plus bonus) |
| `stage/` | Terminal versions of the three dangers and the fix, for your laptop on stage |

## 0. Local rehearsal on your laptop (no cloud credits)

Needs Docker Desktop (4+ CPUs, 6+ GB RAM), `brew install kind kubectl`.

```bash
./infra/local/setup-kind.sh          # kind cluster + Agent Sandbox + router + 3 warm sandboxes
cd stage && pip install -r requirements.txt
python smoke_test_local.py           # no Gemini needed: checks secrets, network, timeout
export GOOGLE_API_KEY=...            # SANDBOX_MODE defaults to "local"
python setup_demo.py && python demo_safe.py secrets
```

Local differs from GKE in one way: no gVisor (it can't run inside kind on macOS). The box still has no network out, no Kubernetes credentials and CPU, memory and time limits. Say so on stage: "on GKE, gVisor adds kernel isolation on top."

The safe demo talks to the cluster through `kubectl port-forward`, so no gateway is needed when only you use it.

## 1. Cluster on GKE

```bash
export PROJECT_ID=your-project
./infra/setup.sh
kubectl -n sandboxes get sandboxwarmpool,sandboxes
```

`setup.sh` uses the managed add-on (`--enable-agent-sandbox`). Run `kubectl api-resources | grep agents` afterwards. If the add-on only serves `v1alpha1`, change `apiVersion` in the three YAML files.

## 2. Gateway

```bash
cd gateway
REPO=asia-south1-docker.pkg.dev/$PROJECT_ID/workshop
gcloud artifacts repositories create workshop --repository-format=docker --location=asia-south1
gcloud builds submit --tag $REPO/sandbox-gateway:v1 .
sed -i "s|IMAGE|$REPO/sandbox-gateway:v1|" k8s/gateway.yaml
kubectl apply -f k8s/gateway.yaml
kubectl -n workshop create secret generic workshop-key --from-literal=key="$(openssl rand -hex 6)"
kubectl -n workshop get svc sandbox-gateway   # EXTERNAL-IP goes on the slide
```

Smoke test:

```bash
curl -s http://EXTERNAL-IP/run -H "X-Workshop-Key: KEY" -H "Content-Type: application/json" \
  -d '{"code": "import platform; print(platform.uname())"}'
```

The gateway allows 20 concurrent runs per replica (2 replicas), and each run is limited to 10 seconds. Change `MAX_CONCURRENT` / `CODE_TIMEOUT_S` in `k8s/gateway.yaml` if needed.

**Security notes.** The key is shared, so rotate it right after the event and delete the cluster. The gateway can only create claims and read sandboxes in the `sandboxes` namespace. Sandboxes have no outbound network.

## 3. Stage demos (your laptop)

```bash
cd stage
pip install -r requirements.txt
export GOOGLE_API_KEY=...
# local kind cluster: nothing else to set. Shared GKE gateway instead:
# export SANDBOX_MODE=gateway GATEWAY_URL=http://EXTERNAL-IP WORKSHOP_KEY=KEY
python setup_demo.py            # reset before every run
python demo_unsafe.py secrets   # Danger 1
python demo_unsafe.py inject    # Danger 2 (deletes files in stage/my_project only)
python demo_unsafe.py runaway   # Danger 3 (Ctrl+C to stop)
python setup_demo.py
python demo_safe.py secrets     # same three, now contained
python demo_safe.py inject
python demo_safe.py runaway
```

The unsafe tool only ever runs inside `stage/my_project`. Never point it at a real folder.

## 4. Attendee notebook

Upload `notebook/sandboxing_ai_agents_workshop.ipynb` to Colab, put `GATEWAY_URL` and `WORKSHOP_KEY` in the settings cell (or on a slide), and share a "make a copy" link.

To change the notebook, edit `notebook/build_notebook.py` and run it.

## After the event

```bash
gcloud container clusters delete devfest-sandbox --location=asia-south1
```
