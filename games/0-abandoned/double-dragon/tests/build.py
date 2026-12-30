#!/usr/bin/env python3
"""Build Double Dragon into $GB_OUT/game and verify round-trip integrity."""
from __future__ import annotations

import os
import struct
import subprocess
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
OUT = Path(os.environ["GB_OUT"]) / "game"
TOOLS = GAME_DIR / "tools"


def main() -> None:
    subprocess.run(
        [sys.executable, str(TOOLS / "ddpatch.py"), "--out", str(OUT)],
        check=True,
    )

    runme = (OUT / "RUNME.TOS").read_bytes()
    assert struct.unpack(">H", runme[:2])[0] == 0x601A, "RUNME.TOS is not GEMDOS $601a"
    assert len(runme) == 18080, f"Unexpected RUNME.TOS length: {len(runme)}"

    sys.path.insert(0, str(TOOLS))
    import ddpatch  # noqa: E402

    ddm_fic = (OUT / "FILES" / "DDM.FIC").read_bytes()
    _, ddm_unpacked = ddpatch.unpack_c3(ddm_fic)
    assert len(ddm_unpacked) > ddpatch.DDM_UNPACKED_SIZE, f"Expected embedded dd_ste.bin: {len(ddm_unpacked):#x}"
    assert len(ddm_unpacked) <= ddpatch.DDM_UNPACKED_SIZE + ddpatch.DD_STE_MAX_BIN
    for off in ddpatch.DDM_SIZE_OFFSETS:
        size = struct.unpack(">I", runme[off : off + 4])[0]
        assert size == len(ddm_fic), f"RUNME+{off:#x} size mismatch: {size} != {len(ddm_fic)}"

    print(
        f"Verified build at {OUT}: RUNME.TOS={len(runme)} B, "
        f"DDM.FIC={len(ddm_fic)} B -> {len(ddm_unpacked):#x} B "
        f"(dd_ste={len(ddm_unpacked) - ddpatch.DDM_UNPACKED_SIZE} B)"
    )


if __name__ == "__main__":
    main()
