"""Merge declared display layouts into cosmic-comp's outputs.ron.

usage: merge-outputs.py <declared.ron> <outputs.ron>

cosmic-comp keeps one layout per set of connected connectors. Declared layouts
replace the saved one for the same set; every other set is kept as it is.
"""
import os
import re
import sys

LAYOUT = re.compile(r"^ {8}\[\n(.*?)^ {8}\]: \[\n(.*?)^ {8}\],\n", re.M | re.S)
EMPTY = "(\n    config: {\n    },\n)"


def layouts(text):
    return {m[1]: m[0] for m in LAYOUT.finditer(text)}


declared_path, live_path = sys.argv[1:]
declared = layouts(open(declared_path).read())
live = open(live_path).read() if os.path.exists(live_path) else EMPTY
saved = layouts(live)

# Anything left over besides the wrapper means the format changed: don't guess
rest = re.sub(r"\s", "", LAYOUT.sub("", live))
if not declared or rest not in ("(config:{},)", "(config:{})"):
    sys.exit("outputs.ron has an unexpected format, leaving it alone")

merged = {**saved, **declared}
os.makedirs(os.path.dirname(live_path), exist_ok=True)
if os.path.exists(live_path):
    with open(live_path + ".bak", "w") as f:
        f.write(live)
with open(live_path + ".new", "w") as f:
    f.write("(\n    config: {\n" + "".join(merged.values()) + "    },\n)")
os.replace(live_path + ".new", live_path)
