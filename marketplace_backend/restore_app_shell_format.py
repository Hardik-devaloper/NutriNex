"""Remove only dart-format whitespace churn while retaining every semantic edit."""
from pathlib import Path
import shutil
import subprocess

root = Path.cwd()
relative = Path("lib/app/app_shell.dart")
original = (root / relative).read_bytes()
head = subprocess.check_output(["git", "show", "HEAD:lib/app/app_shell.dart"], cwd=root)
patch = subprocess.check_output(["git", "diff", "-w", "--", str(relative)], cwd=root)
scratch = root / ".marketplace-format-check"
target = scratch / relative
target.parent.mkdir(parents=True, exist_ok=True)
target.write_bytes(head)
try:
    subprocess.run(["git", "apply", "--ignore-space-change", f"--directory={scratch.name}"], input=patch, cwd=root, check=True)
except Exception:
    shutil.rmtree(scratch)
    raise
candidate = target.read_bytes()
check = subprocess.run(["git", "diff", "--no-index", "-w", "--", str(root / relative), str(target)], cwd=root, capture_output=True)
if check.returncode != 0:
    shutil.rmtree(scratch)
    raise SystemExit("Whitespace-only reconstruction differed semantically; original file was kept.")
(root / relative).write_bytes(candidate)
shutil.rmtree(scratch)
print("Restored app_shell formatting while preserving all non-whitespace edits.")
