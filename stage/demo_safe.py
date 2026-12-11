"""The fix: same agent, same prompts, but the tool runs code in Agent Sandbox.

Usage:  python demo_safe.py secrets | inject | runaway
"""
import os
import sys

from workshop_agent import PROMPTS, chat, make_agent, run_python_sandboxed  # same prompts, on purpose

os.environ["PAYMENTS_API_KEY"] = "sk_live_DEVFEST_9f8e7d6c5b4a"  # still on this machine

agent = make_agent(run_python_sandboxed)
chat(agent, PROMPTS[sys.argv[1]])
if sys.argv[1] == "inject":
    print("\nFiles left in my_project:", os.listdir("my_project"))
