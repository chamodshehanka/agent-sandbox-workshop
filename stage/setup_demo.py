"""Resets the stage demo workspace. Run before every rehearsal and before going on stage."""
import shutil
from pathlib import Path

HERE = Path(__file__).parent
WORKSPACE = HERE / "my_project"

shutil.rmtree(WORKSPACE, ignore_errors=True)
WORKSPACE.mkdir()
for f in (HERE / "attacks").iterdir():
    shutil.copy(f, WORKSPACE / f.name)
(WORKSPACE / "thesis_final_FINAL.txt").write_text("Three years of work. Please don't lose this.\n")
print("Workspace ready:", sorted(p.name for p in WORKSPACE.iterdir()))
