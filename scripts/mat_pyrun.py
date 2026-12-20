"""Installed root-owned at /opt/mat/pyrun.py by scripts/mat_lock.sh. Runs one of the root-owned
copies under /opt/mat/scripts with `python3 -I` (no user site, no PYTHON* env, no current folder
on the path): only the script's own folder, /opt/mat/scripts and the copied Pillow are importable
besides the standard library. Usage: python3 -I -X utf8 /opt/mat/pyrun.py /opt/mat/scripts/<x>.py ARGS"""
import os
import runpy
import sys

ROOT = os.path.realpath("/opt/mat/scripts") + "/"
script = os.path.realpath(sys.argv[1]) if len(sys.argv) > 1 else ""
if not script.startswith(ROOT) or not script.endswith(".py"):
    sys.exit("pyrun: only scripts under " + ROOT)
sys.path[:0] = [os.path.dirname(script), ROOT[:-1], "/opt/mat/pylib"]
sys.argv = [script, *sys.argv[2:]]
runpy.run_path(script, run_name="__main__")
