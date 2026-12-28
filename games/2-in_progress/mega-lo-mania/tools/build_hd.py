#!/usr/bin/env python3
"""Build Mega Lo Mania HD loader (MLM.PRG), convert Amiga 8SVX audio, and stage DATA/."""

import os
import shutil
import struct
import subprocess
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
SRC_DIR = GAME_DIR / "src"
ST_FILES = GAME_DIR / "work" / "st_files"
AMIGA_FILES = GAME_DIR / "work" / "amiga_files"
BUILD_DIR = GAME_DIR / "build"
HD_DIR = BUILD_DIR / "hd"
DATA_DIR = HD_DIR / "DATA"

DMA_RATE = 12517  # STE DMA 12.5 kHz mono

# 34 ST .SPL filenames -> Amiga Disk 2 8SVX filenames
SPEECH_MAP = {
    "FDEST.SPL": "d2_fdest",
    "PRODRUN.SPL": "d2_-prodrun2",
    "DJOIN.SPL": "d2_djoin",
    "DWHY.SPL": "d2_dwhy",
    "NO.SPL": "d2_NO",
    "MYSIDE2.SPL": "d2_myside2",
    "YOUGOTIT.SPL": "d2_yougotit",
    "NOWAY.SPL": "d2_noway",
    "AWANNA.SPL": "d2_awanna",
    "ASISI.SPL": "d2_asisi",
    "ANOWORK.SPL": "d2_anowork",
    "ERGO.SPL": "d2_ergo",
    "PMYTEAM.SPL": "d2_pmyteam",
    "PVRYWL.SPL": "d2_PVERYWELL",
    "PNO.SPL": "d2_pno",
    "DESREADY.SPL": "d2_desready",
    "TEKLEV2.SPL": "d2_teklev2",
    "DA-TOWER.SPL": "d2_da-tower",
    "DA-OVER.SPL": "d2_da-allover",
    "ARSECT.SPL": "d2_arsect",
    "ARCONQ.SPL": "d2_arconq",
    "ARWON.SPL": "d2_arwon",
    "NDEST.SPL": "d2_ndest",
    "NELEM.SPL": "d2_nelem",
    "LABDES2.SPL": "d2_labdesign2",
    "LABDEST.SPL": "d2_labdest",
    "LABPUK.SPL": "d2_labpuk",
    "DPATH.SPL": "d2_dpath",
    "LAFF.SPL": "d2_laff",
    "ALAFF.SPL": "d2_alaff",
    "PMMM2.SPL": "d2_pmmm2",
    "HOLD.SPL": "d2_hold",
    "ARNUKE.SPL": "d2_arnuke",
    "DA-NUKED.SPL": "d2_da-nuked",
}

# 20 Amiga Disk 1 8SVX SFX files (ordered for AMIGASFX.BIN)
SFX_LIST = [
    "d1_cannon2",      # 0
    "d1_xplo",         # 1
    "d1_missile1d",    # 2
    "d1_machinegun",   # 3
    "d1_laser2b",      # 4
    "d1_spit2",        # 5
    "d1_stick1",       # 6
    "d1_throw",        # 7
    "d1_GRUNT1d",      # 8
    "d1_musk",         # 9
    "d1_orch",         # 10
    "d1_wwind2",       # 11
    "d1_tymp",         # 12
    "d1_sn",           # 13
    "d1_maj",          # 14
    "d1_hist",         # 15
    "d1_lomg1b",       # 16
    "d1_stub2",        # 17
    "d1_harearg2B",    # 18
    "d1_harearg3b",    # 19
]


def run(cmd):
    print("+", " ".join(str(c) for c in cmd))
    subprocess.run(cmd, check=True)


def parse_8svx(path: Path) -> tuple[int, bytes]:
    data = path.read_bytes()
    if data[:4] != b"FORM" or data[8:12] != b"8SVX":
        raise ValueError(f"{path} is not IFF 8SVX")
    pos = 12
    rate = 8363
    body = b""
    while pos + 8 <= len(data):
        ck = data[pos:pos + 4]
        sz = struct.unpack(">I", data[pos + 4:pos + 8])[0]
        payload = data[pos + 8:pos + 8 + sz]
        if ck == b"VHDR" and len(payload) >= 14:
            rate = struct.unpack(">H", payload[12:14])[0] or 8363
        elif ck == b"BODY":
            body = payload
        pos += 8 + ((sz + 1) & ~1)
    return rate, body


def resample_s8(body: bytes, src_rate: int, dst_rate: int = DMA_RATE) -> bytes:
    if not body:
        return b""
    if src_rate == dst_rate:
        return body
    src = memoryview(body).cast("b")
    n_src = len(src)
    n_dst = max(1, int(round(n_src * dst_rate / src_rate)))
    out = bytearray(n_dst)
    step = src_rate / dst_rate
    for i in range(n_dst):
        p = i * step
        idx = int(p)
        frac = p - idx
        s0 = src[idx]
        s1 = src[idx + 1] if idx + 1 < n_src else s0
        val = int(round(s0 + (s1 - s0) * frac))
        if val < -128:
            val = -128
        elif val > 127:
            val = 127
        out[i] = val & 0xFF
    if len(out) & 1:
        out.append(0)
    return bytes(out)


def build_audio_assets():
    # 1. Convert 34 Amiga speech files -> DATA/*.SPL (12,517 Hz signed 8-bit PCM)
    spl_items = []
    for spl_name in sorted(SPEECH_MAP):
        amiga_name = SPEECH_MAP[spl_name]
        rate, body = parse_8svx(AMIGA_FILES / amiga_name)
        pcm = resample_s8(body, rate, DMA_RATE)
        (DATA_DIR / spl_name).write_bytes(pcm)
        spl_items.append((spl_name.upper(), pcm))
    print(f"Converted {len(SPEECH_MAP)} Amiga 8SVX speech files -> DATA/*.SPL @ {DMA_RATE} Hz.")

    # 1b. Pack all 34 .SPL files -> DATA/AMIGASPL.BIN for 2 MB+ RAM preloading
    spl_hdr_size = 8 + len(spl_items) * 20
    cur_off = spl_hdr_size
    spl_hdr = bytearray(struct.pack(">4sHH", b"ASPL", len(spl_items), 0))
    spl_blob = bytearray()
    for name_up, pcm in spl_items:
        name_b = name_up.encode("ascii")[:12].ljust(12, b"\x00")
        spl_hdr += struct.pack(">12sII", name_b, cur_off, len(pcm))
        spl_blob += pcm
        cur_off += len(pcm)
        if len(pcm) & 1:
            spl_blob.append(0)
            cur_off += 1
    amiga_spl = bytes(spl_hdr) + bytes(spl_blob)
    (DATA_DIR / "AMIGASPL.BIN").write_bytes(amiga_spl)
    print(f"Built DATA/AMIGASPL.BIN ({len(amiga_spl)} bytes, {len(spl_items)} phrases).")

    # 2. Convert 20 Amiga SFX files -> DATA/AMIGASFX.BIN
    bodies = []
    for sfx_name in SFX_LIST:
        rate, body = parse_8svx(AMIGA_FILES / sfx_name)
        bodies.append(resample_s8(body, rate, DMA_RATE))

    hdr_size = 2 + len(bodies) * 8
    cur_off = hdr_size
    hdr = bytearray(struct.pack(">H", len(bodies)))
    blob = bytearray()
    for b in bodies:
        hdr += struct.pack(">II", cur_off, len(b))
        blob += b
        cur_off += len(b)
    amiga_sfx = bytes(hdr) + bytes(blob)
    (DATA_DIR / "AMIGASFX.BIN").write_bytes(amiga_sfx)
    print(f"Built DATA/AMIGASFX.BIN ({len(amiga_sfx)} bytes, {len(bodies)} samples).")

    # 3. Stage d1_mod.music -> DATA/MODMUSIC.BIN and d1_mod.warintro -> DATA/WARINTRO.MOD
    shutil.copy2(AMIGA_FILES / "d1_mod.music", DATA_DIR / "MODMUSIC.BIN")
    shutil.copy2(AMIGA_FILES / "d1_mod.warintro", DATA_DIR / "WARINTRO.MOD")
    print(
        f"Staged DATA/MODMUSIC.BIN ({(DATA_DIR / 'MODMUSIC.BIN').stat().st_size} B) & "
        f"DATA/WARINTRO.MOD ({(DATA_DIR / 'WARINTRO.MOD').stat().st_size} B)."
    )


def main():
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    HD_DIR.mkdir(parents=True, exist_ok=True)
    DATA_DIR.mkdir(parents=True, exist_ok=True)

    # Stage ST assets first (prefer d1_ over d2_ on collision)
    staged = {}
    for fname in sorted(os.listdir(ST_FILES)):
        disk, asset = fname.split("_", 1)
        if asset in staged or asset in ("W.MOD", "TRACKER.ROT"):
            continue
        staged[asset] = fname
        shutil.copy2(ST_FILES / fname, DATA_DIR / asset)
    for obsolete in ("W.MOD", "TRACKER.ROT"):
        obs_p = DATA_DIR / obsolete
        if obs_p.exists():
            obs_p.unlink()

    # Override .SPL files with Amiga 8SVX conversions + add AMIGASFX.BIN & MODMUSIC.BIN
    build_audio_assets()

    res_bin = BUILD_DIR / "res_hd.bin"
    ext_bin = BUILD_DIR / "ext_v11.bin"
    snd_bin = BUILD_DIR / "snd_dma.bin"
    chat_bin = BUILD_DIR / "chat_ui.bin"
    ed_bin = DATA_DIR / "EDITOR.BIN"
    prg_out = HD_DIR / "MLM.PRG"

    run([
        "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
        "-o", str(res_bin),
        str(SRC_DIR / "mlm_res.s"),
    ])
    run([
        "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
        "-o", str(ext_bin),
        str(SRC_DIR / "mlm_ext.s"),
    ])
    run([
        "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
        "-o", str(snd_bin),
        str(SRC_DIR / "mlm_snd.s"),
    ])
    run([
        "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
        "-o", str(chat_bin),
        str(SRC_DIR / "mlm_chat.s"),
    ])
    run([
        "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
        "-o", str(ed_bin),
        str(SRC_DIR / "mlm_editor.s"),
    ])
    assert res_bin.stat().st_size <= 20480, f"res_hd.bin too large: {res_bin.stat().st_size}"
    assert ext_bin.stat().st_size <= 11776, f"ext_v11.bin too large: {ext_bin.stat().st_size}"
    assert snd_bin.stat().st_size <= 3840, f"snd_dma.bin too large: {snd_bin.stat().st_size}"
    assert chat_bin.stat().st_size <= 2304, f"chat_ui.bin too large: {chat_bin.stat().st_size}"
    print(
        f"Sizes: res_hd.bin={res_bin.stat().st_size}/20480, "
        f"ext_v11.bin={ext_bin.stat().st_size}/11776, "
        f"snd_dma.bin={snd_bin.stat().st_size}/3840, "
        f"chat_ui.bin={chat_bin.stat().st_size}/2304"
    )
    run([
        "vasmm68k_mot", "-Ftos", "-m68000", "-quiet",
        "-I" + str(BUILD_DIR),
        "-o", str(prg_out),
        str(SRC_DIR / "mlm_boot.s"),
    ])

    print(f"Built {prg_out} ({prg_out.stat().st_size} bytes) + {len(os.listdir(DATA_DIR))} DATA/ files.")


if __name__ == "__main__":
    main()
