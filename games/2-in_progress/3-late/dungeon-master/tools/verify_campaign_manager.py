"""Exercise campaign slots and safe replacement on two private Hatari drives.

Run with GB_OUT pointing at scratch space and the repository
tools on PYTHONPATH. Uses a temporary FAT12 disk and never mounts a user disk.
"""
import os
from pathlib import Path
import subprocess
import tempfile
import time

import build_hd
from verify_editor_reuse import keys
import verify_csb as v


def run(scratch: Path):
    hd = scratch / "hd"
    build_hd.build(hd, scratch / "art")
    disk = scratch / "campaign.st"
    old = (hd / "FILES/CUSTOM/CSBPRIS.DUN").read_bytes()
    source = (hd / "FILES/CUSTOM/CRYPT.DUN").read_bytes()
    assert old != source
    subprocess.run(["mkfs.fat", "-C", "-F", "12", str(disk), "720"], check=True)
    for name, data in (("CRYPT.DUN", old), ("CRYPT.SAV", b"keep save"), ("CRYPT.MAP", b"keep map")):
        path = scratch / name
        path.write_bytes(data)
        subprocess.run(["mcopy", "-i", str(disk), str(path), "::" + name],
                       env=dict(os.environ, MTOOLS_SKIP_CHECK="1"), check=True)

    h = v.v.Hatari(game_dir=hd, snapshot=None, machine="ste", memsize_kb=1024, sound=False,
                   extra=["--fast-forward", "yes", "--disk-a", str(disk), "--protect-floppy", "off"])
    try:
        files = h.R / "C/FILES"
        for name in ("CUSTOM/CRYPT.SAV", "CUSTOM/CRYPT3.SAV", "CUSTOM/CSB2.SAV", "DMGAME4.DAT"):
            (files / name).write_bytes(b"slot probe")
        custom = files / "CUSTOM"
        (custom / "CRYPT.B03").write_bytes(old)
        (custom / "CRYPT.B09").write_bytes(b"broken")
        time.sleep(8)
        keys(h, "3")
        time.sleep(7)
        blanks = []
        for key, name, slots in ((None, "crypt", (1, 3)), (72, "original", (4,)), (80, None, ()),
                                 (80, "csb", (2,)), (72, None, ())):
            if key:
                keys(h, key)
            if name:
                frame = v.capture(h, "slots-" + name)
                for i in range(4):
                    x = 256 + i * 24
                    cell = frame.crop((x, 286, x+12, 302))
                    # A digit has ink on several lines. A dash spans just one.
                    lines = sum((238, 204, 0) in [cell.getpixel((j, y)) for j in range(12)]
                                for y in range(16))
                    assert (lines > 2) == (i+1 in slots), (name, i+1, lines)
                    if i+1 not in slots:
                        blanks.append(cell.tobytes())
        assert len(set(blanks)) == 1
        keys(h, 46)
        time.sleep(3)
        v.capture(h, "replace-dialog")
        keys(h, 28)
        v.capture(h, "cancelled")
        keys(h, 46, "2")
        time.sleep(6)
        v.capture(h, "replaced")
        assert (files / "CUSTOM/CRYPT.DUN").read_bytes() == source
        keys(h, 31)
        v.capture(h, "names")
        keys(h, "3", 37, 22, 57, 37, 18, 21, 28)
        time.sleep(2)
        v.capture(h, "named")
        keys(h, 31)
        v.capture(h, "reopened")
        keys(h, "0x01")
        label = custom / "CRYPT.NAM"
        assert label.read_bytes() == b"DMN1" + bytes(42) + b"KU KEY" + bytes(36)
        assert (custom / "CRYPT3.SAV").read_bytes() == b"slot probe"
        names = label.read_bytes()
        keys(h, 48)
        time.sleep(2)
        v.capture(h, "backups")
        keys(h, "1")
        v.capture(h, "invalid")
        assert (custom / "CRYPT.DUN").read_bytes() == source
        keys(h, 48, "2")
        comparison = v.capture(h, "restore")
        # Same floor on both sides, two distinct actual campaign layouts.
        panels = [comparison.crop((x, 204, x+128, 332)) for x in (20, 332)]
        assert all(len(panel.getcolors()) >= 3 for panel in panels)
        assert panels[0].tobytes() != panels[1].tobytes()
        keys(h, 28)
        assert not (custom / "CRYPT.B00").exists()
        keys(h, 48, "2", "2")
        time.sleep(3)
        v.capture(h, "restored")
        assert (custom / "CRYPT.DUN").read_bytes() == old
        assert (custom / "CRYPT.B03").read_bytes() == old
        assert (custom / "CRYPT.B00").read_bytes() == source
        assert label.read_bytes() == names
        assert (custom / "CRYPT.B09").read_bytes() == b"broken"
        assert (custom / "CRYPT.SAV").read_bytes() == b"slot probe"
        print("Slot names, invalid backup rejection, safe default and recovery passed.")
        keys(h, 25)
        a4 = v.v.vdm.wait_door_after_select(h, timeout=110)
        assert v.v.vab.read_bytes(h, 0xBDF80, 88) == names
        v.capture(h, "slot-1")
        for slot in (1, 2):
            v.v.dm_push_click(h, a4, 0xCD, 276, 175)
            time.sleep(1)
            assert v.v.vab.read_u16(h, 0xBDFE0) == slot
        v.capture(h, "slot-3")
        print("Slot labels reached the game and single clicks selected slots 2 and 3.")
        h.proc.terminate()
        h.proc.wait(timeout=8)
    finally:
        h.close()

    for name, expected in (("CRYPT.DUN", source), ("CRYPT.B00", old),
                           ("CRYPT.SAV", b"keep save"), ("CRYPT.MAP", b"keep map")):
        assert v.v.vab.mtype_file(disk, name) == expected, name
    assert "B01" not in v.v.vab.mdir_list(disk), "default confirmation wrote a backup"
    print("Slot indicators, default cancel, replacement, backup and untouched sidecars passed.")


if __name__ == "__main__":
    v.OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        run(Path(tmp))
