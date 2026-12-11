"""DevFest sandbox gateway.

Attendees never get cluster credentials. Their notebook sends code here with a
shared workshop key; this service claims a sandbox from the warm pool, runs the
code inside it, returns the output and throws the sandbox away.
"""
import asyncio
import hmac
import os
import uuid

from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel, Field
from k8s_agent_sandbox import SandboxClient
from k8s_agent_sandbox.models import SandboxDirectConnectionConfig

WORKSHOP_KEY = os.environ["WORKSHOP_KEY"]
WARMPOOL = os.environ.get("WARMPOOL", "python-box-pool")
NAMESPACE = os.environ.get("SANDBOX_NAMESPACE", "sandboxes")
ROUTER_URL = os.environ.get(
    "ROUTER_URL", "http://sandbox-router-svc.agent-sandbox-system.svc.cluster.local:8080"
)
MAX_CONCURRENT = int(os.environ.get("MAX_CONCURRENT", "40"))
CODE_TIMEOUT_S = float(os.environ.get("CODE_TIMEOUT_S", "10"))
MAX_OUTPUT = 8000

app = FastAPI(title="DevFest sandbox gateway")
slots = asyncio.Semaphore(MAX_CONCURRENT)
_client: SandboxClient | None = None


def get_client() -> SandboxClient:
    global _client
    if _client is None:  # created on first use, inside the cluster
        _client = SandboxClient(connection_config=SandboxDirectConnectionConfig(api_url=ROUTER_URL))
    return _client


class RunRequest(BaseModel):
    code: str = Field(max_length=20_000)
    # Optional extra files to place next to the code, e.g. {"sales.csv": "..."}
    files: dict[str, str] = Field(default_factory=dict, max_length=5)


class RunResult(BaseModel):
    stdout: str
    stderr: str
    exit_code: int
    timed_out: bool
    sandbox: str


def _clip(text: str) -> str:
    return text if len(text) <= MAX_OUTPUT else text[:MAX_OUTPUT] + "\n...[output truncated]"


def _run_in_sandbox(req: RunRequest) -> RunResult:
    sandbox = get_client().create_sandbox(
        warmpool=WARMPOOL,
        namespace=NAMESPACE,
        shutdown_after_seconds=120,  # safety net if we crash before terminate()
    )
    try:
        for name, content in req.files.items():
            sandbox.files.write(os.path.basename(name), content)
        sandbox.files.write("main.py", req.code)
        result = sandbox.commands.run("python3 main.py", command_timeout=CODE_TIMEOUT_S)
        return RunResult(
            stdout=_clip(result.stdout),
            stderr=_clip(result.stderr),
            exit_code=result.exit_code,
            timed_out=result.timed_out,
            sandbox=sandbox.get_pod_name(),
        )
    finally:
        sandbox.terminate()


@app.get("/healthz")
def healthz():
    return {"ok": True}


@app.post("/run", response_model=RunResult)
async def run(req: RunRequest, x_workshop_key: str = Header(default="")):
    if not hmac.compare_digest(x_workshop_key, WORKSHOP_KEY):
        raise HTTPException(status_code=401, detail="Wrong workshop key")
    if slots.locked():
        raise HTTPException(status_code=429, detail="All sandboxes busy, retry in a few seconds")
    async with slots:
        request_id = uuid.uuid4().hex[:8]
        try:
            return await asyncio.to_thread(_run_in_sandbox, req)
        except Exception as exc:  # show a friendly error to beginners
            raise HTTPException(status_code=502, detail=f"Sandbox error ({request_id}): {exc}") from exc
