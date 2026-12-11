"""Stage demos, dangers 1 to 3, with the UNSAFE local tool.

Usage:  python demo_unsafe.py secrets | inject | runaway
"""
import os
import sys

from workshop_agent import PROMPTS, chat, make_agent, run_python

# A fake secret that lives in this machine's environment, like a real API key would.
os.environ["PAYMENTS_API_KEY"] = "sk_live_DEVFEST_9f8e7d6c5b4a"

agent = make_agent(run_python)
chat(agent, PROMPTS[sys.argv[1]])
if sys.argv[1] == "inject":
    print("\nFiles left in my_project:", os.listdir("my_project") if os.path.isdir("my_project") else [])
