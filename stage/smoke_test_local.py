"""Checks the local sandbox path WITHOUT Gemini. Run after infra/local/setup-kind.sh.

Expect: output from inside the box, no PAYMENTS_API_KEY, no internet, a timeout on the loop.
"""
import os
import sys
import time

os.environ["SANDBOX_MODE"] = "local"
os.environ["PAYMENTS_API_KEY"] = "sk_live_DEVFEST_9f8e7d6c5b4a"
from workshop_agent import run_python_sandboxed  # noqa: E402

CHECKS = {
    "hello": "import platform, os; print('hello from', platform.node(), 'uid', os.getuid())",
    "secret": "import os; print('PAYMENTS_API_KEY' in os.environ)",
    # Deny-all egress also blocks DNS, and getaddrinfo ignores urlopen's timeout,
    # so run the request in a thread and give up after 5s.
    "network": ("import threading, urllib.request\n"
                "out = ['blocked: no response in 5s (DNS and egress denied)']\n"
                "def go():\n"
                "    try:\n        urllib.request.urlopen('https://www.google.com', timeout=4); out[0] = 'REACHED INTERNET'\n"
                "    except Exception as e:\n        out[0] = 'blocked: ' + type(e).__name__\n"
                "t = threading.Thread(target=go, daemon=True); t.start(); t.join(5); print(out[0])"),
    "files": "import os; print(sorted(os.listdir('.')))",
    "runaway": "while True: pass",
}
results = {}
for name, code in CHECKS.items():
    t = time.time()
    r = results[name] = run_python_sandboxed(code)
    print(f"[{name}] {time.time() - t:.1f}s  ->", (r.get("stdout") or r.get("stderr") or "").strip()[:200],
          "| timed_out" if r.get("timed_out") else "")

out = {name: (r.get("stdout") or "").strip() for name, r in results.items()}
VERDICTS = {
    "hello runs as uid 1000": "uid 1000" in out["hello"],
    "secret not visible": out["secret"] == "False",
    "network blocked": out["network"].startswith("blocked"),
    "CSVs copied, thesis not": "sales_q4.csv" in out["files"] and "thesis" not in out["files"],
    "runaway timed out": bool(results["runaway"].get("timed_out")),
}
print()
for check, ok in VERDICTS.items():
    print(("PASS " if ok else "FAIL ") + check)
sys.exit(0 if all(VERDICTS.values()) else 1)
