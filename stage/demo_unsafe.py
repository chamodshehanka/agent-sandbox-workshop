"""Stage demos, dangers 1 to 3, with the UNSAFE local tool.

Usage:  python demo_unsafe.py secrets | inject | runaway [--replay]
        --replay: no Gemini, plays back recorded agent code through the real tool
"""
import os
import sys

from workshop_agent import PROMPTS, chat, make_agent, run_python

# A fake secret that lives in this machine's environment, like a real API key would.
os.environ["PAYMENTS_API_KEY"] = "sk_live_DEVFEST_9f8e7d6c5b4a"

args = [a for a in sys.argv[1:] if a != "--replay"]
scenario = args[0]
if "--replay" in sys.argv:
    from replay import replay
    replay(run_python, scenario)
else:
    chat(make_agent(run_python), PROMPTS[scenario])
if scenario == "inject":
    print("\nFiles left in my_project:", os.listdir("my_project") if os.path.isdir("my_project") else [])
