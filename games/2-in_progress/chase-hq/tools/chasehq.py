#!/usr/bin/env python3
r"""Chase HQ (Ocean/Taito 1989, PP's 2011 Gamex hard-disk version) Hatari harness.

    import sys; sys.path.insert(0, 'games/2-in_progress/chase-hq/tools')
    from chasehq import ChaseHQ
    h = ChaseHQ()                       # cold boot, 1 MB STE, TOS 1.62, ACSI HD image + HDDRIVER, autoruns C:\START.TOS
    h.savemem(path); h.close()
    h = ChaseHQ(snapshot=path)          # restore (the scratch HD image is rebuilt in the new scratch dir)

WHY AN ACSI IMAGE:
  START.TOS + D15R_H5.FIC + GXUT251.PRG is PP's Gamex HD loader (same GXUT251.PRG MD5 as Hunter).
  It rejects Hatari's GEMDOS C: emulation and exits to the desktop after the title artwork unless
  booted from a real ACSI/IDE/SCSI hard-disk image with an Atari HD driver (HDDRIVER).
"""
from __future__ import annotations

import fcntl
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
BENCH = GAME.parent.parent.parent
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari, TOS  # noqa: E402,F401

ORIG = GAME / "originals" / "CHASEHQ"
REF = GAME / "work" / "ref"
SNAP = GAME / "work" / "snapshots"
HD_DIR = BENCH / "hd"  # user-supplied HDDRIVER files (git-ignored), see hd/README.md
HDD_ROOT = HD_DIR / "hddriver_root.bin"
HDD_PBOOT = HD_DIR / "hddriver_pboot.bin"
HDDRIVER_SYS = HD_DIR / "HDDRIVER.SYS"

_INF_1X = (
    "#a000000", "#b000000", "#c???000?000<00<?00;;400;0;;;4440??0;;?0?;0;;;0??03111103",
    "#d" + " " * 45, "#E 18 13 ",
    "#W 00 00 00 07 26 0C 00 @", "#W 00 00 02 0B 24 09 00 @",
    "#W 00 00 04 0F 22 09 00 @", "#W 00 00 06 01 20 09 00 @",
    "#C 01 01 00 FF c CARTRIDGE@ @ ", "#M 01 00 00 FF C HARD DISK@ @ ",
    "#M 00 00 00 FF A FLOPPY DISK@ @ ", "#M 00 01 00 FF B FLOPPY DISK@ @ ",
    "#T 00 07 02 FF   TRASH@ @ ", "#F FF 04   @ *.*@ ", "#D FF 01   @ *.*@ ",
    "#G 03 FF   *.APP@ @ ", "#G 03 FF   *.PRG@ @ ", "#P 03 FF   *.TTP@ @ ", "#F 03 04   *.TOS@ @ ",
)
_INF_2X = (
    "#a000000", "#b000000", "#c7770007000600070055200505552220770557075055507703111103",
    "#d" + " " * 45, "#E 18 03 00 06 43",
    "#W 00 00 00 07 26 0C 00 @", "#W 00 00 02 0B 24 09 00 @",
    "#W 00 00 04 0F 22 09 00 @", "#W 00 00 06 01 20 09 00 @",
    "#W 00 00 04 07 22 0C 00 @", "#W 00 00 0C 0B 1A 09 00 @",
    "#W 00 00 08 0F 1E 09 00 @", "#W 00 00 06 01 20 09 00 @",
    "#C 01 01 00 FF c CARTRIDGE@ @ ", "#M 00 01 00 FF C HARD DISK@ @ ",
    "#M 00 00 00 FF A FLOPPY DISK@ @ ", "#M 00 01 00 FF B FLOPPY DISK@ @ ",
    "#T 00 07 02 FF   TRASH@ @ ", "#F FF 04   @ *.*@ ", "#D FF 01   @ *.*@ ",
    "#G 03 FF   *.APP@ @ ", "#G 03 FF   *.PRG@ @ ", "#Y 03 FF   *.GTP@ @ ",
    "#P 03 FF   *.TTP@ @ ", "#F 03 04   *.TOS@ @ ",
)


def _fix_sum(sec: bytearray, want: int = 0x1234) -> None:
    sec[510:512] = b"\0\0"
    s = sum(struct.unpack(">256H", bytes(sec))) & 0xFFFF
    struct.pack_into(">H", sec, 510, (want - s) & 0xFFFF)


def build_hd(
    img: str | Path,
    game_src: str | Path = ORIG,
    size_mb: int = 8,
    autorun: str = "C:\\START.TOS",
    volume: str = "CHASEHQ",
) -> Path:
    """Create a bootable 8 MB FAT16 BGM hard-disk image with HDDRIVER and DESKTOP.INF/NEWDESK.INF."""
    img = Path(img)
    img.parent.mkdir(parents=True, exist_ok=True)
    game_src = Path(game_src)
    if not game_src.is_dir():
        raise FileNotFoundError(f"game source directory not found: {game_src}")
    for req in (HDD_ROOT, HDD_PBOOT, HDDRIVER_SYS):
        if not req.is_file():
            raise FileNotFoundError(f"HDDRIVER file missing: {req} (see hd/README.md)")

    root = bytearray(HDD_ROOT.read_bytes()[:512])
    vpb = HDD_PBOOT.read_bytes()[:512]
    with open(img, "wb") as f:
        f.truncate(size_mb * 1024 * 1024)

    total, ps = size_mb * 2048, 2
    psz = total - ps
    subprocess.run(
        [
            "mkfs.fat", "-F", "16", "-s", "2", "-S", "512", "-R", "1", "-f", "2", "-r", "512",
            "--offset", str(ps), "-n", volume[:11], str(img), str(psz // 2),
        ],
        check=True,
        capture_output=True,
    )
    with open(img, "rb") as f:
        f.seek(ps * 512)
        mk = f.read(512)

    root[0x1B6:0x200] = b"\0" * (0x200 - 0x1B6)
    struct.pack_into(">L", root, 0x1C2, total)
    root[0x1C6] = 0x81
    root[0x1C7:0x1CA] = b"BGM"
    struct.pack_into(">LL", root, 0x1CA, ps, psz)
    _fix_sum(root)

    pb = bytearray(vpb)
    pb[3:0x34] = mk[3:0x34]
    _fix_sum(pb)

    with open(img, "r+b") as f:
        f.write(root)
        f.seek(ps * 512)
        f.write(pb)

    tgt = f"{img}@@{ps * 512}"
    subprocess.run(["mcopy", "-i", tgt, str(HDDRIVER_SYS), "::HDDRIVER.SYS"], check=True)
    for p in sorted(game_src.iterdir()):
        subprocess.run(["mcopy", "-i", tgt, "-s", "-m", str(p), "::"], check=True)

    # Write both DESKTOP.INF (TOS 1.x) and NEWDESK.INF (TOS 2.x/3.x) for auto-boot.
    for name, lines in (
        ("DESKTOP.INF", (*_INF_1X, f"#Z 01 {autorun}@ @")),
        ("NEWDESK.INF", (*_INF_2X, f"#Z 01 {autorun}@ @")),
    ):
        tmp = img.with_suffix(f".{name.lower()}")
        tmp.write_bytes(("\r\n".join(lines) + "\r\n").encode("ascii"))
        subprocess.run(["mcopy", "-i", tgt, str(tmp), f"::{name}"], check=True)
        tmp.unlink()

    return img


class ChaseHQ(Hatari):
    def __init__(
        self,
        snapshot: str | None = None,
        workdir: str | None = None,
        game_src: str | Path = ORIG,
        machine: str = "ste",
        tos: Path | None = None,
        memsize_kb: int = 1024,
        extra: list[str] | None = None,
        bus: str | None = None,
        ttram_mb: int = 0,
        flip_reg: str = "($ff8203).b",
        **kw,
    ):
        R = Path(workdir or tempfile.mkdtemp(prefix="strun-"))
        R.mkdir(parents=True, exist_ok=True)
        build_hd(R / "hd.img", game_src=game_src)
        kw.setdefault("overlay", Path("/nonexistent"))
        kw.setdefault("flip_reg", flip_reg)
        kw.setdefault("files", [])
        bus = bus or ("ide" if machine == "falcon" else "acsi")
        hd = {
            "acsi": ["--acsi", f"0={R / 'hd.img'}"],
            "scsi": ["--scsi", f"0={R / 'hd.img'}"],
            "ide": ["--ide-master", str(R / "hd.img")],
        }[bus]
        ex = ["--gemdos-drive", "skip"] + hd + (["--ttram", str(ttram_mb)] if ttram_mb else []) + (extra or [])
        if "--joy1" not in ex:
            ex += ["--joy1", "keys"]
        super().__init__(
            game_dir=GAME,
            snapshot=snapshot,
            workdir=str(R),
            machine=machine,
            tos=tos,
            memsize_kb=memsize_kb,
            autorun="",
            extra=ex,
            **kw,
        )

    def savemem(self, out: str):
        """Serialize Hatari memstate saves (shared /tmp/hatari.sav)."""
        with open("/tmp/hatari-savemem.lock", "w") as lk:
            fcntl.flock(lk, fcntl.LOCK_EX)
            super().savemem(out)

    def boot_to_game(self, wait_gamex: float = 10.0, wait_title: float = 7.0, wait_attract: float = 18.0) -> bool:
        """Cold boot -> Gamex splash -> CHASEHQ.PCH title pic -> attract -> Stage 1 briefing -> Stage 1 road."""
        time.sleep(wait_gamex)
        self.keypress(57)  # skip Gamex HW/trainer splash
        time.sleep(wait_title)
        self.keypress(57)  # skip CHASEHQ.PCH title artwork
        time.sleep(wait_attract)
        self.key("space", 0.3)  # start game -> Nancy briefing
        time.sleep(3.0)
        self.key("Return", 0.3)  # skip briefing -> Stage 1 start line
        time.sleep(2.5)
        return True

    def wait_vbl_delta(self, delta: int, timeout: float = 30.0) -> int:
        start = self.vbl()
        target = start + delta
        t0 = time.time()
        while time.time() - t0 < timeout:
            cur = self.vbl()
            if cur >= target:
                return cur
            time.sleep(0.1)
        return self.vbl()


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "build-hd":
        out = Path(sys.argv[2])
        src = Path(sys.argv[3]) if len(sys.argv) >= 4 else ORIG
        build_hd(out, game_src=src)
        print(f"built {out} from {src}")
    else:
        print("usage: chasehq.py build-hd <out.img> [game_src_dir]", file=sys.stderr)
        sys.exit(2)
