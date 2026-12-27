#!/usr/bin/env python3
"""Build patched Kick Off 2 + World Cup 90 (KICKOFF2) into build/game/."""
import shutil, struct, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIG = ROOT / "originals" / "KICKOFF2"
BUILD = ROOT / "build" / "game"
WORK = ROOT / "work"
REPO_TOOLS = ROOT.parents[2] / "tools"
if str(REPO_TOOLS) not in sys.path:
    sys.path.insert(0, str(REPO_TOOLS))
from haga_68030 import patch_d15_fic, patch_haga_pmmu_bypass, patch_runme_falcon_stlow


def assemble(src: Path, out: Path, lst: Path | None = None, *, compact=False, floppy=False) -> bytes:
    cmd = ["vasmm68k_mot", "-Fbin", "-m68000", "-quiet"]
    if floppy:
        cmd.append("-DFLOPPY")
    if compact:
        cmd.append("-DCOMPACT")
    if lst is not None:
        cmd += ["-L", str(lst), "-Lnf"]
    cmd += ["-o", str(out), str(src)]
    subprocess.run(cmd, check=True)
    return out.read_bytes()


def build_amiga_snd(src: Path, dst: Path) -> None:
    raw_s = src.read_bytes()
    tpos = len(raw_s) - 68
    offs = struct.unpack(">17I", raw_s[tpos:])
    PAL_CLK = 3546895.0
    TARGET_HZ = 6258.0
    DMA_MODE = 0x0080  # 6258 Hz mono signed 8-bit PCM
    MAX_LEN = {12: 6100, 13: 9000}
    hdr = bytearray()
    body = bytearray()
    hdr_size = 17 * 12
    for i in range(17):
        o = offs[i]
        period, slen = struct.unpack(">HI", raw_s[o:o+6])
        pcm = raw_s[o+6 : o+6+slen]
        hz = PAL_CLK / period if period else TARGET_HZ
        out_len = max(2, int(round(slen * TARGET_HZ / hz)) & ~1) if slen > 8 else 2
        if i in MAX_LEN and out_len > MAX_LEN[i]:
            out_len = MAX_LEN[i]
        if slen <= 8:
            resamp = bytes([0, 0])
        else:
            out = bytearray(out_len)
            ratio = (slen - 1) / max(1, (int(round(slen * TARGET_HZ / hz)) & ~1) - 1)
            for j in range(out_len):
                pos = j * ratio
                k = int(pos)
                frac = pos - k
                s0 = pcm[k] - 256 if pcm[k] >= 128 else pcm[k]
                s1 = pcm[min(k + 1, slen - 1)]
                s1 = s1 - 256 if s1 >= 128 else s1
                val = int(round(s0 + (s1 - s0) * frac))
                if i in MAX_LEN and j >= out_len - 64:
                    val = int(val * (out_len - 1 - j) / 64.0)
                val = max(-128, min(127, val))
                out[j] = val & 0xFF
            resamp = bytes(out)
        hdr.extend(struct.pack(">IIHH", hdr_size + len(body), len(resamp), DMA_MODE, 0))
        body.extend(resamp)
    amiga_snd_bin = bytes(hdr + body)
    assert len(amiga_snd_bin) <= 23346, f"AMIGASND.BIN exceeds limit: {len(amiga_snd_bin)}"
    dst.write_bytes(amiga_snd_bin)
    print(f"Built {dst.name}: {len(amiga_snd_bin)} bytes (17 Amiga samples @ 6258 Hz STE DMA)")


def build_amiga_pitches(src: Path, out_dir: Path) -> None:
    pdata = src.read_bytes()
    phdr = struct.unpack(">I", pdata[:4])[0] + 4
    pentries = {}
    plist = []
    for off in range(4, phdr - 4, 16):
        ent = pdata[off:off+16]
        if ent[0] == 0:
            break
        name = ent[:12].split(b"\x00", 1)[0].decode("ascii", "replace")
        foff = struct.unpack(">I", ent[12:16])[0] + phdr
        plist.append((name, foff))
    for i, (name, foff) in enumerate(plist):
        end = plist[i+1][1] if i + 1 < len(plist) else len(pdata)
        pentries[name] = pdata[foff:end]

    def amiga4_to_ste4(v: int) -> int:
        return ((v >> 1) & 7) | ((v & 1) << 3)

    def decode_ilbm_3bpp(buf: bytes):
        pos = 12
        w = h = npl = comp = 0
        cmap = []
        body = b""
        while pos < len(buf) - 8:
            cid = buf[pos:pos+4].decode("ascii", "replace")
            clen = struct.unpack(">I", buf[pos+4:pos+8])[0]
            cdata = buf[pos+8:pos+8+clen]
            if cid == "BMHD":
                w, h, _x, _y, npl, _m, comp = struct.unpack(">HHhhBBB", cdata[:11])
            elif cid == "CMAP":
                cmap = [(cdata[j] >> 4, cdata[j+1] >> 4, cdata[j+2] >> 4) for j in range(0, len(cdata), 3)]
            elif cid == "BODY":
                body = cdata
            pos += 8 + clen + (clen & 1)
        row_bytes = ((w + 15) // 16) * 2
        if comp == 1:
            raw = bytearray()
            i = 0
            while i < len(body):
                n = body[i]; i += 1
                if n < 128:
                    raw.extend(body[i:i+n+1]); i += n + 1
                elif n > 128:
                    raw.extend(bytes([body[i]]) * (257 - n)); i += 1
            body = bytes(raw)
        return w, h, npl, row_bytes, cmap, body

    for pidx, ext in enumerate(("nor", "wet", "sog", "art")):
        pmap_raw = pentries[f"pdat.{ext}"]
        mw, mh = struct.unpack(">HH", pmap_raw[:4])
        assert (mw, mh) == (80, 96)
        tilemap = bytes((b - 1) & 0xFF for b in pmap_raw[4:4+80*96])
        w, h, npl, row_bytes, cmap, body = decode_ilbm_3bpp(pentries[f"fbgraph4.{ext}"])
        assert w == 320 and npl == 3 and row_bytes == 40
        pal_bytes = bytearray()
        for c_i in range(8):
            r, g, b = cmap[c_i] if c_i < len(cmap) else (0, 0, 0)
            ste_rgb = (amiga4_to_ste4(r) << 8) | (amiga4_to_ste4(g) << 4) | amiga4_to_ste4(b)
            pal_bytes.extend(struct.pack(">H", ste_rgb))
        pal_bytes.extend(b"\x00" * 16)
        tiles_bytes = bytearray(256 * 96)
        max_tiles = (h // 16) * 20
        for tid in range(min(256, max_tiles)):
            col = tid % 20
            row = tid // 20
            dst = tid * 96
            for y in range(16):
                src_y = (row * 16 + y) * (3 * row_bytes)
                p0 = struct.unpack(">H", body[src_y + 0*row_bytes + col*2 : src_y + 0*row_bytes + col*2 + 2])[0]
                p1 = struct.unpack(">H", body[src_y + 1*row_bytes + col*2 : src_y + 1*row_bytes + col*2 + 2])[0]
                p2 = struct.unpack(">H", body[src_y + 2*row_bytes + col*2 : src_y + 2*row_bytes + col*2 + 2])[0]
                struct.pack_into(">HHH", tiles_bytes, dst + y * 6, p0, p1, p2)
        out_pit = bytes(pal_bytes) + tilemap + bytes(tiles_bytes)
        assert len(out_pit) == 32288
        (out_dir / f"AMIGAP{pidx}.STE").write_bytes(out_pit)
    print("Built AMIGAP0..3.STE: 4 Amiga STE pitches (32,288 bytes each)")


def patch_haga(haga_path: Path) -> None:
    haga = bytearray(haga_path.read_bytes())
    haga_edits = [
        (0x0ffc, "61000168", "6100027a"),
        (0x16d8, "6100fa8c", "6100fb9e"),
        (0x1460,
         "43fa004622b8007045fafe3821ca007046fc2300323a003643fa003e30015240eb48d2c0",
         "placeholder"),
        (0x149c, "46fc270021fa000600704e75", "46fc270021df00704e714e75"),
        (0x3228, "2412", "6008"),
        # Relocate 4 MB whole-image cache from $300100 -> $280100 ($280100..$2c903a) so
        # large resident ACSI/TOS/ACC drivers (~200-440 KB+) never let KRD overwrite D15RH.FIC ($a6),
        # while staying well clear of $200000-$24xxxx (required on TT 030 / Falcon 030!).
        (0x3234, "00300100", "00280100"),
        (0x21a0, "12a80007", "12a80002"),
    ]
    nofade_src = WORK / "haga_nofade.s"
    nofade_src.write_text("""
HB      equ     0
        org     HB+$1460
        move.b  HB+$1f8a(pc),d0
        beq.s   HB+$14a6
        move.l  $70.w,-(a7)
        lea     HB+$12a2(pc),a2
        move.l  a2,$70.w
        move.w  HB+$14ac(pc),d1
        move.w  d1,d0
        lsl.w   #5,d0
        lea     HB+$14d8(pc,d0.w),a1
        move    #$2300,sr
        nop
""")
    nf_bytes = assemble(nofade_src, WORK / "haga_nofade.bin")
    assert len(nf_bytes) == 36, f"unexpected nf_bytes len: {len(nf_bytes)}"
    haga_edits[2] = (0x1460, haga_edits[2][1], nf_bytes.hex())

    haga_ram_orig = (
        "428316380424240302020001220302010004e409d401"
        "280302040002220302010008e409d801e20c42834a02"
        "6708263c00040000e5ab42824a04670a243c00100000"
        "e9aad6824843e64b15430004"
    )
    haga_ram_src = WORK / "haga_ram_clamp.s"
    haga_ram_src.write_text("""
        org     $014c
        moveq   #0,d3
        move.b  -1(a2),d3               ; tested phystop ($42e.w) >> 19 (1=512K, 2=1M, 4=2M, 8=4M)
        move.b  d3,4(a2)                ; always trust TOS phystop, never $424.w (MiSTer TOS 2.06 safe!)
""")
    haga_ram_new = assemble(haga_ram_src, WORK / "haga_ram_clamp.bin")
    assert len(haga_ram_new) <= 78 and len(haga_ram_new) % 2 == 0
    haga_ram_new += b"\x4e\x71" * ((78 - len(haga_ram_new)) // 2)
    haga_edits.append((0x014c, haga_ram_orig, haga_ram_new.hex()))

    haga_edits.extend(patch_haga_pmmu_bypass(haga, force_81k=False))
    for off, old_hex, new_hex in haga_edits:
        old_b = bytes.fromhex(old_hex)
        new_b = bytes.fromhex(new_hex)
        assert len(old_b) == len(new_b)
        assert haga[off:off+len(old_b)] == old_b, (
            f"unexpected bytes in HAGA at ${off:x}: {haga[off:off+len(old_b)].hex()}"
        )
        haga[off:off+len(new_b)] = new_b
    haga_path.write_bytes(haga)
    print(f"Patched {haga_path} (pp_nofade + pp_bigram_cache + ram_clamp + 68030_pmmu_bypass)")


def build():
    WORK.mkdir(parents=True, exist_ok=True)

    # Copy originals/KICKOFF2 to build/game
    if BUILD.exists():
        shutil.rmtree(BUILD)
    shutil.copytree(ORIG, BUILD)

    # Assemble KO2STE.STE
    ko2_ste_bin = assemble(ROOT / "patches" / "ko2_ste.s", WORK / "ko2_ste.bin", lst=WORK / "ko2_ste.lst")
    assert len(ko2_ste_bin) <= 0x2800, f"KO2STE.STE too large: {len(ko2_ste_bin)} > 10240"
    (BUILD / "FILES" / "KO2STE.STE").write_bytes(ko2_ste_bin)
    print(f"Assembled KO2STE.STE: {len(ko2_ste_bin)} bytes")

    compact = assemble(ROOT / "patches" / "ko2_ste.s", WORK / "compact.bin",
                       WORK / "compact.lst", compact=True)
    assert len(compact) <= 0x2800


    # Build AMIGASND.SND + AMIGAP0..3.STE
    amiga_snd_src = WORK / "amiga" / "extracted" / "sounds"
    amiga_pit_src = WORK / "amiga" / "extracted" / "pitches.dat"
    assert amiga_snd_src.exists() and amiga_pit_src.exists(), "Missing extracted Amiga assets in work/amiga/extracted/"
    build_amiga_snd(amiga_snd_src, BUILD / "FILES" / "AMIGASND.SND")
    build_amiga_pitches(amiga_pit_src, BUILD / "FILES")

    sound_size = (BUILD / "FILES/AMIGASND.SND").stat().st_size
    assert 0 < sound_size <= 0x5800
    patch_haga(BUILD / "HAGA")
    patch_d15_fic(BUILD / "FILES")
    patch_runme_falcon_stlow(BUILD / "RUNME.TOS")
    # Three staging trees, each with exactly one engine and its own loader.
    for variant in ("floppy", "floppy_1mb"):
        tree = ROOT / "build" / variant
        if tree.exists():
            shutil.rmtree(tree)
        shutil.copytree(BUILD, tree)
        low = variant == "floppy_1mb"
        if low:
            (tree / "FILES/KO2STE.STE").unlink()
            (tree / "FILES/KO2LOW.STE").write_bytes(compact)
        patch_loader(tree, len(compact if low else ko2_ste_bin), sound_size,
                     floppy=True, compact=low)
    patch_loader(BUILD, len(ko2_ste_bin), sound_size)


def patch_loader(tree: Path, engine_size: int, sound_size: int, *, floppy=False, compact=False):
    name = tree.name + "_stager" if floppy else "k2la_stager"
    engine = "KO2LOW.STE" if compact else "KO2STE.STE"
    sound_dest = 0xb9000 if compact else 0xca800
    stager_src = WORK / f"{name}.s"
    stager_src.write_text(f"""
        org     $d00a
stager:
        movem.l d0-d7/a0-a6,-(sp)
        lea     stager(pc),a5
        suba.l  #$d00a,a5               ; a5 = K2LA TEXT base

        ; 1. Probe STE hardware and enable this edition on supported machines.
        move.w  sr,d3
        move.w  #$2700,sr
        move.l  $8.w,a2
        move.l  sp,a3
        lea     .probe_fail(pc),a0
        move.l  a0,$8.w
        moveq   #0,d4

        ; STE hardware probe
        tst.b   $00ff8901.l
        tst.b   $00ff8a3c.l

        ; RAM size check ($42e.w or $608.w >= $16a000)
        cmpi.l  #$16a000,$42e.w
        bge.s   .ram_probe
        cmpi.l  #$16a000,$608.w
        bge.s   .ram_probe
        ifd COMPACT
        cmpi.l  #$0f8000,$608.w
        bne.s   .probe_fail
        moveq   #1,d4
        endif
        bra.s   .probe_fail

.ram_probe:
        move.l  $169ffc.l,d5
        move.l  $069ffc.l,d6
        move.l  #$5a3c96e1,$169ffc.l
        nop
        cmpi.l  #$5a3c96e1,$169ffc.l
        bne.s   .probe_rest
        cmp.l   $069ffc.l,d6
        bne.s   .probe_rest
        move.l  #$a5c3691e,$169ffc.l
        nop
        cmpi.l  #$a5c3691e,$169ffc.l
        bne.s   .probe_rest
        moveq   #1,d4
.probe_rest:
        move.l  d5,$169ffc.l
.probe_fail:
        move.l  a3,sp
        move.l  a2,$8.w
        move.w  d3,sr
        ifd FLOPPY
        ; The resident VBL is HAGA base+$18e. Its snapshot extends below
        ; that base ($cc836 on a stock TOS 1.62 floppy boot). Leave 1 KiB.
        cmpi.l  #$0f8000,$608.w
        bne.s   .other_ram
        cmpi.l  #$0cc600,$70.w
        blo.w   .done
        bra.s   .stage
.other_ram:
        endif
        tst.w   d4
        beq.w   .done
.stage:
        lea     engine_mode(pc),a0
        move.w  d4,(a0)

        ; 2. Save $608.w (HAGA base) in Supervisor mode, copy stager_load -> $0c0000,
        ;    and patch K2LA TEXT+$0150 -> jmp $0c0000.l
        lea     haga_base(pc),a0
        move.l  $608.w,(a0)
        lea     stager_load(pc),a0
        lea     $0c0000.l,a1
        move.w  #((stager_end-stager_load)/2-1),d0
.cp_sl: move.w  (a0)+,(a1)+
        dbra    d0,.cp_sl
        move.w  #$4ef9,$0150(a5)
        move.l  #$000c0000,$0152(a5)

.done:
        movem.l (sp)+,d0-d7/a0-a6
        lea     stager(pc),a1
        suba.l  #($d00a-$008e),a1       ; restore a1 = base + $8e
        lea     ($007c-$008e)(a1),a0    ; resume at base + $7c (lea $6800.w,a2)
        jmp     (a0)

; Runs at K2LA+$0150 ($68c2) in User mode with $84.w = $68c8; .STE/.SND go through HAGA HD reader!
stager_load:
        movem.l d0-d7/a0-a6,-(sp)
        ifd FLOPPY
        ; All HAGA Freads are synchronous. KO2 waits indefinitely for
        ; drive A deselect when TOS has been swapped out after the load.
        ; Return without writing to YM Port A or the FDC.
        cmpi.l  #$08000001,$0202c0.l
        bne.s   .no_wait_patch
        cmpi.w  #$67ea,$0202c4.l
        bne.s   .no_wait_patch
        cmpi.l  #$46df4cdf,$018e04.l
        bne.s   .no_wait_patch
        ; Reuse the 32-byte wait routine. KO2 samples the parallel-port
        ; joystick with R7 bits 6/7 clear. Restore the outputs before
        ; unmasking interrupts so TOS can still select the floppy.
        lea     psg_return(pc),a0
        lea     $0202ac.l,a1
        moveq   #(psg_end-psg_return)/2-1,d0
.copy_psg:
        move.w  (a0)+,(a1)+
        dbra    d0,.copy_psg
        move.w  #$4ef9,$018e04.l
        move.l  #$0202ae,$018e06.l
.no_wait_patch:
        move.w  engine_mode(pc),d0
        beq.w   .load_fail
        endif
        move.l  haga_base(pc),$6cb8.w   ; ensure K2LA $6a76 HAGA ptr matches actual HAGA base!
        ifd COMPACT

        ; K2LA $6a18 directs larger KRD requests straight to their destination.
        ; Only accept the known chunk layout and direct-read prologue.
        cmpi.l  #$28680008,$6b92.w
        bne.s   .load_fail
        cmpi.l  #$81000,$6c6a.w
        bne.s   .load_fail
        tst.b   $6c68.w
        bne.s   .load_fail
        endif
        lea     file_tbl(pc),a4
.load_lp:
        move.l  (a4)+,d7                ; dst addr (0 = end)
        beq.s   .check_ok
        move.l  (a4)+,d6                ; expected bytes
        movea.l d7,a3
        lea     (a4),a0                 ; "KO2STE.STE" / "AMIGASND.SND"
        bsr.s   .load_one
        cmp.l   d6,d0                   ; never enter a partially loaded engine
        bne.s   .load_fail
        adda.w  #16,a4
        bra.s   .load_lp

.check_ok:
        cmpi.w  #$6000,$0c8000.l
        bne.s   .load_fail
        movem.l (sp)+,d0-d7/a0-a6
        jmp     $0c8000.l               ; ste_boot_entry -> installs hooks -> jmp $010000

.load_fail:
        movem.l (sp)+,d0-d7/a0-a6
        jmp     $010000.l               ; graceful Classic ST fallback

.load_one:
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .lo_err
        move.w  d0,d5
        move.l  a3,-(sp)
        move.l  d6,-(sp)
        move.w  d5,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d5,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        move.l  d4,d0
        rts
.lo_err:
        moveq   #-1,d0
        rts

        ifd FLOPPY
psg_return:
        rts                             ; old drive wait entry ($0202ac)
        move.b  #7,$ffff8800.w
        move.b  $ffff8800.w,d0
        ori.b   #$c0,d0
        move.b  d0,$ffff8802.w
        move.w  (sp)+,sr
        movem.l (sp)+,d0-d1
        jmp     $018e0a.l
psg_end:
        ifgt psg_end-psg_return-32
        fail    "PSG stub exceeds drive wait"
        endif
        endif
engine_mode:
        dc.w    0
haga_base:
        dc.l    0
file_tbl:
        dc.l    $0c8000,{engine_size}
        dc.b    "{engine}",0,0,0,0,0,0
        dc.l    {sound_dest},{sound_size}
        dc.b    "AMIGASND.SND",0,0,0,0
        dc.l    0
        even
stager_end:
""")
    stager_bin = assemble(stager_src, WORK / f"{name}.bin", compact=compact, floppy=floppy)
    print(f"Assembled K2LA stager: {len(stager_bin)} bytes")

    # Patch K2LA in-place (preserving exact 66,390-byte size)
    k2la_path = tree / "FILES" / "K2LA"
    k2la = bytearray(k2la_path.read_bytes())
    HDR = 28
    magic, tlen, dlen, blen, slen = struct.unpack_from(">HIIII", k2la, 0)
    orig_td_end = tlen + dlen
    assert k2la[HDR + 0x78 : HDR + 0x7c] == bytes.fromhex("43fa0014"), "unexpected K2LA+$78"
    assert k2la[HDR + 0x150 : HDR + 0x156] == bytes.fromhex("4ef900010000"), "unexpected K2LA+$150"
    assert 0xd00a + len(stager_bin) <= orig_td_end, (
        f"stager too large: {len(stager_bin)} > {orig_td_end - 0xd00a}"
    )
    assert all(b == 0 for b in k2la[HDR + 0xd00a : HDR + orig_td_end]), "non-zero bytes in K2LA slack!"

    k2la[HDR + 0x78 : HDR + 0x7c] = bytes.fromhex("4ed14e71")  # jmp (a1) ; nop
    k2la[HDR + 0xd00a : HDR + 0xd00a + len(stager_bin)] = stager_bin
    k2la_path.write_bytes(k2la)
    print(f"Wrote patched {k2la_path} ({len(k2la)} bytes)")



if __name__ == "__main__":
    build()
