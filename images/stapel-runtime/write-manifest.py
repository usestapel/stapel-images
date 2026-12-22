"""Write /etc/stapel-runtime/manifest.json: what this runtime carries.

stapel-tools reads it (`stapel-runtime-image check --manifest`) to tell a
project whose requirements the runtime already satisfies from one that adds a
delta, and Studio reads the tag to keep one base date per host.
"""
import argparse
import json
import platform
from importlib.metadata import distributions
from pathlib import Path

ROOT = Path("/etc/stapel-runtime")

parser = argparse.ArgumentParser()
parser.add_argument("--tag", required=True)
parser.add_argument("--tools-ref", required=True)
args = parser.parse_args()

closure = json.loads((ROOT / "closure.json").read_text())
installed = {d.metadata["Name"]: d.version for d in distributions()}
manifest = {
    "image": "stapel-runtime",
    "tag": args.tag,
    "stapel_tools": closure["stapel_tools"],
    "stapel_tools_ref": args.tools_ref,
    "python": platform.python_version(),
    "composites": closure["composites"],
    "closure": closure["closure"],
    "distributions": dict(sorted(installed.items(), key=lambda kv: kv[0].lower())),
}
(ROOT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
print(f"manifest: {args.tag}, {len(installed)} distributions, composites {', '.join(closure['composites'])}")
