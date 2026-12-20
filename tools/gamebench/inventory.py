"""Record an exact local source inventory without copying any game data."""
import hashlib
import json
import os
from pathlib import Path

base = Path("originals")
inventory = {}
for path in sorted(base.rglob("*")):
    if path.is_file():
        with path.open("rb") as stream:
            inventory[str(path.relative_to(base))] = hashlib.file_digest(stream, "sha256").hexdigest()
if not inventory:
    raise SystemExit("No files found in originals/")
(Path(os.environ["GB_OUT"]) / "sources.json").write_text(json.dumps(inventory, indent=2))
print(f"Recorded SHA-256 for {len(inventory)} source files")
