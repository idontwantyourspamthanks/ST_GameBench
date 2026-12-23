#!/usr/bin/env python3
"""Build patched Player Manager (PLAYERME) into build/game/."""
import shutil, struct, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIG = ROOT / "originals" / "PLAYERME"
if not ORIG.exists():
    ORIG = ROOT.parent / "player-manager" / "originals" / "PLAYERME"
REPO_TOOLS = ROOT.parents[2] / "tools"
if str(REPO_TOOLS) not in sys.path:
    sys.path.insert(0, str(REPO_TOOLS))
from haga_68030 import patch_d15_fic, patch_haga_pmmu_bypass, patch_runme_falcon_stlow
BUILD = ROOT / "build" / "game"
PATCH_SRC = ROOT / "patches" / "micro_opt.s"
WORK = ROOT / "work"
TMP = ROOT / "build" / "tmp"

def assemble(src: Path, out: Path, lst: Path | None = None) -> bytes:
    cmd = ["vasmm68k_mot", "-Fbin", "-m68000", "-quiet"]
    if lst is not None:
        cmd += ["-L", str(lst), "-Lnf"]
    cmd += ["-o", str(out), str(src)]
    subprocess.run(cmd, check=True)
    return out.read_bytes()

# Authentic 1989-90 English Football League (92 clubs: 20 + 24 + 24 + 24)
# Kept <= 15 chars to fit all original Player Manager UI text boxes cleanly.
TEAMS_1989_90 = [
    # Division 1 (20)
    "ARSENAL", "ASTON VILLA", "CHARLTON", "CHELSEA", "COVENTRY CITY",
    "CRYSTAL PALACE", "DERBY COUNTY", "EVERTON", "LIVERPOOL", "LUTON TOWN",
    "MANCHESTER CITY", "MANCHESTER UTD", "MILLWALL", "NORWICH CITY", "NOTTM FOREST",
    "Q.P.R.", "SHEFFIELD WED", "SOUTHAMPTON", "TOTTENHAM", "WIMBLEDON",
    # Division 2 (24)
    "BARNSLEY", "BLACKBURN", "BOURNEMOUTH", "BRADFORD CITY", "BRIGHTON",
    "HULL CITY", "IPSWICH TOWN", "LEEDS UNITED", "LEICESTER CITY", "MIDDLESBROUGH",
    "NEWCASTLE UTD", "OLDHAM ATHLETIC", "OXFORD UNITED", "PLYMOUTH ARGYLE", "PORTSMOUTH",
    "PORT VALE", "SHEFFIELD UTD", "STOKE CITY", "SUNDERLAND", "SWINDON TOWN",
    "WATFORD", "WEST BROMWICH", "WEST HAM UTD", "WOLVERHAMPTON",
    # Division 3 (24)
    "BIRMINGHAM CITY", "BLACKPOOL", "BOLTON", "BRENTFORD", "BRISTOL CITY",
    "BRISTOL ROVERS", "BURY", "CARDIFF CITY", "CHESTER CITY", "CREWE ALEXANDRA",
    "FULHAM", "HUDDERSFIELD", "LEYTON ORIENT", "MANSFIELD TOWN", "NORTHAMPTON",
    "NOTTS COUNTY", "PRESTON", "READING", "ROTHERHAM UTD", "SHREWSBURY",
    "SWANSEA CITY", "TRANMERE ROVERS", "WALSALL", "WIGAN ATHLETIC",
    # Division 4 (24)
    "ALDERSHOT", "BURNLEY", "CAMBRIDGE UTD", "CARLISLE UNITED", "CHESTERFIELD",
    "COLCHESTER UTD", "DONCASTER", "EXETER CITY", "GILLINGHAM", "GRIMSBY TOWN",
    "HALIFAX TOWN", "HARTLEPOOL UTD", "HEREFORD UNITED", "LINCOLN CITY", "MAIDSTONE UTD",
    "PETERBOROUGH", "ROCHDALE", "SCARBOROUGH", "SCUNTHORPE UTD", "SOUTHEND UNITED",
    "STOCKPORT", "TORQUAY UNITED", "WREXHAM", "YORK CITY",
]
assert len(TEAMS_1989_90) == 92
assert all(len(t) <= 15 for t in TEAMS_1989_90)

SQUAD_BY_DIV = [
    (2, 7, 7, 5),  # Div 1 (20 x 21 = 420)
    (2, 6, 6, 5),  # Div 2 (24 x 19 = 456)
    (2, 6, 6, 4),  # Div 3 (24 x 18 = 432)
    (2, 6, 5, 4),  # Div 4 (24 x 17 = 408) -> total 1,716
]

# Authentic 1989-90 English Football League kit colours for all 92 clubs.
# Verified Kick Off 2 styles (0..5):
#   0=Plain, 1=Stripes, 2=Chest Band/Hoops, 3=Contrasting Sleeves, 4=Shoulders/Yoke, 5=Diagonal Sash
# Verified Kick Off 2 20-colour palette (0..19):
#   0=Navy($005), 1=RoyalBlue($007), 2=SkyBlue($047), 3=Cyan($077), 4=White($777),
#   5=LtGrey($555), 6=DkGrey($444), 7=Black($000), 8=Claret($300), 9=DkRed($500),
#   10=Red($700), 11=Orange($730), 12=Yellow($770), 13=Pink($747), 14=Magenta($707),
#   15=Purple($307), 16=DkGreen($030), 17=Green($050), 18=Slate($245), 19=Teal($043)
TEAM_KITS_1989_90 = [
    # Division 1 (20)
    (3, 10, 4),  # ARSENAL          - Red w/ white sleeves
    (3, 8, 2),   # ASTON VILLA      - Claret w/ sky blue sleeves
    (0, 10, 4),  # CHARLTON         - Red & white
    (0, 1, 4),   # CHELSEA          - Royal blue & white
    (0, 2, 4),   # COVENTRY CITY    - Sky blue & white
    (1, 10, 1),  # CRYSTAL PALACE   - Red & blue stripes
    (0, 4, 7),   # DERBY COUNTY     - White & black
    (0, 1, 4),   # EVERTON          - Royal blue & white
    (0, 10, 10), # LIVERPOOL        - All red
    (0, 4, 11),  # LUTON TOWN       - White & orange
    (0, 2, 4),   # MANCHESTER CITY  - Sky blue & white
    (0, 10, 4),  # MANCHESTER UTD   - Red & white
    (0, 0, 4),   # MILLWALL         - Navy & white
    (0, 12, 17), # NORWICH CITY     - Yellow & green
    (0, 10, 4),  # NOTTM FOREST     - Red & white
    (2, 1, 4),   # Q.P.R.           - Blue & white band/hoops
    (1, 1, 4),   # SHEFFIELD WED    - Blue & white stripes
    (1, 10, 4),  # SOUTHAMPTON      - Red & white stripes
    (0, 4, 0),   # TOTTENHAM        - White & navy
    (0, 1, 12),  # WIMBLEDON        - Royal blue & yellow
    # Division 2 (24)
    (0, 10, 4),  # BARNSLEY         - Red & white
    (4, 1, 4),   # BLACKBURN        - Blue & white
    (1, 10, 7),  # BOURNEMOUTH      - Red & black stripes
    (1, 8, 12),  # BRADFORD CITY    - Claret & amber stripes
    (1, 1, 4),   # BRIGHTON         - Blue & white stripes
    (1, 11, 7),  # HULL CITY        - Amber & black stripes
    (0, 1, 4),   # IPSWICH TOWN     - Royal blue & white
    (0, 4, 12),  # LEEDS UNITED     - White & yellow
    (0, 1, 4),   # LEICESTER CITY   - Royal blue & white
    (0, 10, 4),  # MIDDLESBROUGH    - Red & white
    (1, 7, 4),   # NEWCASTLE UTD    - Black & white stripes
    (0, 1, 4),   # OLDHAM ATHLETIC  - Royal blue & white
    (0, 12, 0),  # OXFORD UNITED    - Yellow & navy
    (0, 16, 4),  # PLYMOUTH ARGYLE  - Dark green & white
    (0, 1, 4),   # PORTSMOUTH       - Royal blue & white
    (0, 4, 7),   # PORT VALE        - White & black
    (1, 10, 4),  # SHEFFIELD UTD    - Red & white stripes
    (1, 10, 4),  # STOKE CITY       - Red & white stripes
    (1, 10, 4),  # SUNDERLAND       - Red & white stripes
    (0, 10, 4),  # SWINDON TOWN     - Red & white
    (0, 12, 7),  # WATFORD          - Yellow & black
    (1, 0, 4),   # WEST BROMWICH    - Navy & white stripes
    (3, 8, 2),   # WEST HAM UTD     - Claret w/ sky blue sleeves
    (0, 11, 7),  # WOLVERHAMPTON    - Old gold & black
    # Division 3 (24)
    (0, 1, 4),   # BIRMINGHAM CITY  - Royal blue & white
    (0, 11, 4),  # BLACKPOOL        - Tangerine & white
    (0, 4, 0),   # BOLTON           - White & navy
    (1, 10, 4),  # BRENTFORD        - Red & white stripes
    (0, 10, 4),  # BRISTOL CITY     - Red & white
    (4, 1, 4),   # BRISTOL ROVERS   - Blue & white
    (0, 4, 0),   # BURY             - White & navy
    (0, 1, 4),   # CARDIFF CITY     - Royal blue & white
    (1, 1, 4),   # CHESTER CITY     - Blue & white stripes
    (0, 10, 4),  # CREWE ALEXANDRA  - Red & white
    (0, 4, 7),   # FULHAM           - White & black
    (1, 1, 4),   # HUDDERSFIELD     - Blue & white stripes
    (0, 10, 4),  # LEYTON ORIENT    - Red & white
    (0, 12, 1),  # MANSFIELD TOWN   - Amber & blue
    (0, 8, 4),   # NORTHAMPTON      - Claret & white
    (1, 7, 4),   # NOTTS COUNTY     - Black & white stripes
    (0, 4, 0),   # PRESTON          - White & navy
    (2, 1, 4),   # READING          - Blue & white band/hoops
    (3, 10, 4),  # ROTHERHAM UTD    - Red w/ white sleeves
    (1, 1, 12),  # SHREWSBURY       - Blue & amber stripes
    (0, 4, 7),   # SWANSEA CITY     - White & black
    (0, 4, 1),   # TRANMERE ROVERS  - White & blue
    (0, 10, 4),  # WALSALL          - Red & white
    (1, 1, 4),   # WIGAN ATHLETIC   - Blue & white stripes
    # Division 4 (24)
    (0, 10, 1),  # ALDERSHOT        - Red & blue
    (3, 8, 2),   # BURNLEY          - Claret w/ sky blue sleeves
    (0, 12, 7),  # CAMBRIDGE UTD    - Amber & black
    (0, 1, 4),   # CARLISLE UNITED  - Royal blue & white
    (0, 1, 4),   # CHESTERFIELD     - Royal blue & white
    (1, 1, 4),   # COLCHESTER UTD   - Blue & white stripes
    (2, 10, 4),  # DONCASTER        - Red & white band/hoops
    (1, 10, 4),  # EXETER CITY      - Red & white stripes
    (0, 1, 4),   # GILLINGHAM       - Royal blue & white
    (1, 7, 4),   # GRIMSBY TOWN     - Black & white stripes
    (0, 1, 4),   # HALIFAX TOWN     - Royal blue & white
    (1, 1, 4),   # HARTLEPOOL UTD   - Blue & white stripes
    (0, 4, 7),   # HEREFORD UNITED  - White & black
    (1, 10, 4),  # LINCOLN CITY     - Red & white stripes
    (0, 12, 7),  # MAIDSTONE UTD    - Yellow & black
    (0, 1, 4),   # PETERBOROUGH     - Royal blue & white
    (1, 1, 7),   # ROCHDALE         - Blue & black stripes
    (0, 10, 4),  # SCARBOROUGH      - Red & white
    (0, 8, 2),   # SCUNTHORPE UTD   - Claret & sky blue
    (0, 0, 4),   # SOUTHEND UNITED  - Navy & white
    (0, 1, 4),   # STOCKPORT        - Royal blue & white
    (0, 12, 1),  # TORQUAY UNITED   - Yellow & blue
    (0, 10, 4),  # WREXHAM          - Red & white
    (0, 10, 4),  # YORK CITY        - Red & white
]
assert len(TEAM_KITS_1989_90) == 92

# Authentic 1989-90 English Football League 2nd (Away) kits for all 92 clubs.
# Every away kit contrasts strongly with its club's home kit for automatic clash resolution!
TEAM_AWAY_KITS_1989_90 = [
    # Division 1 (20)
    (0, 12, 0),  # ARSENAL          - Yellow & navy
    (0, 4, 8),   # ASTON VILLA      - White & claret
    (0, 12, 7),  # CHARLTON         - Yellow & black
    (0, 4, 10),  # CHELSEA          - White & red
    (0, 12, 0),  # COVENTRY CITY    - Yellow & navy
    (0, 12, 1),  # CRYSTAL PALACE   - Yellow & blue
    (0, 1, 4),   # DERBY COUNTY     - Royal blue & white
    (0, 12, 1),  # EVERTON          - Yellow & blue
    (0, 5, 10),  # LIVERPOOL        - Silver/grey & red (iconic 89-90 away!)
    (0, 1, 11),  # LUTON TOWN       - Blue & orange
    (0, 8, 4),   # MANCHESTER CITY  - Maroon & white
    (0, 1, 4),   # MANCHESTER UTD   - Royal blue & white
    (0, 12, 0),  # MILLWALL         - Yellow & navy
    (0, 4, 17),  # NORWICH CITY     - White & green
    (0, 12, 1),  # NOTTM FOREST     - Yellow & blue
    (0, 10, 4),  # Q.P.R.           - Red & white
    (0, 12, 0),  # SHEFFIELD WED    - Yellow & navy
    (0, 12, 1),  # SOUTHAMPTON      - Yellow & blue
    (0, 12, 0),  # TOTTENHAM        - Yellow & navy
    (0, 12, 1),  # WIMBLEDON        - Yellow & blue
    # Division 2 (24)
    (0, 4, 10),  # BARNSLEY         - White & red
    (0, 10, 7),  # BLACKBURN        - Red & black
    (0, 12, 7),  # BOURNEMOUTH      - Yellow & black
    (0, 4, 8),   # BRADFORD CITY    - White & claret
    (0, 12, 1),  # BRIGHTON         - Yellow & blue
    (0, 4, 7),   # HULL CITY        - White & black
    (0, 12, 1),  # IPSWICH TOWN     - Yellow & blue
    (0, 12, 1),  # LEEDS UNITED     - Yellow & blue
    (0, 12, 1),  # LEICESTER CITY   - Yellow & blue
    (0, 2, 0),   # MIDDLESBROUGH    - Sky blue & navy
    (0, 12, 16), # NEWCASTLE UTD    - Yellow & green
    (0, 11, 1),  # OLDHAM ATHLETIC  - Tangerine & blue
    (0, 4, 0),   # OXFORD UNITED    - White & navy
    (0, 4, 16),  # PLYMOUTH ARGYLE  - White & dark green
    (0, 4, 1),   # PORTSMOUTH       - White & blue
    (0, 12, 7),  # PORT VALE        - Yellow & black
    (0, 12, 7),  # SHEFFIELD UTD    - Yellow & black
    (0, 2, 0),   # STOKE CITY       - Sky blue & navy
    (0, 1, 4),   # SUNDERLAND       - Royal blue & white
    (0, 4, 10),  # SWINDON TOWN     - White & red
    (0, 4, 7),   # WATFORD          - White & black
    (0, 12, 17), # WEST BROMWICH    - Yellow & green
    (0, 4, 8),   # WEST HAM UTD     - White & claret
    (0, 4, 7),   # WOLVERHAMPTON    - White & black
    # Division 3 (24)
    (0, 12, 1),  # BIRMINGHAM CITY  - Yellow & blue
    (0, 4, 11),  # BLACKPOOL        - White & tangerine
    (0, 10, 4),  # BOLTON           - Red & white
    (0, 12, 1),  # BRENTFORD        - Yellow & blue
    (0, 12, 7),  # BRISTOL CITY     - Yellow & black
    (0, 12, 1),  # BRISTOL ROVERS   - Yellow & blue
    (0, 1, 4),   # BURY             - Royal blue & white
    (0, 12, 1),  # CARDIFF CITY     - Yellow & blue
    (0, 12, 1),  # CHESTER CITY     - Yellow & blue
    (0, 4, 10),  # CREWE ALEXANDRA  - White & red
    (0, 10, 4),  # FULHAM           - Red & white
    (0, 12, 0),  # HUDDERSFIELD     - Yellow & navy
    (0, 2, 0),   # LEYTON ORIENT    - Sky blue & navy
    (0, 1, 4),   # MANSFIELD TOWN   - Royal blue & white
    (0, 4, 8),   # NORTHAMPTON      - White & claret
    (0, 12, 7),  # NOTTS COUNTY     - Yellow & black
    (0, 12, 0),  # PRESTON          - Yellow & navy
    (0, 12, 1),  # READING          - Yellow & blue
    (0, 12, 7),  # ROTHERHAM UTD    - Yellow & black
    (0, 4, 1),   # SHREWSBURY       - White & blue
    (0, 10, 4),  # SWANSEA CITY     - Red & white
    (0, 1, 4),   # TRANMERE ROVERS  - Royal blue & white
    (0, 17, 4),  # WALSALL          - Green & white
    (0, 12, 1),  # WIGAN ATHLETIC   - Yellow & blue
    # Division 4 (24)
    (0, 12, 1),  # ALDERSHOT        - Yellow & blue
    (0, 4, 8),   # BURNLEY          - White & claret
    (0, 4, 7),   # CAMBRIDGE UTD    - White & black
    (0, 10, 4),  # CARLISLE UNITED  - Red & white
    (0, 12, 1),  # CHESTERFIELD     - Yellow & blue
    (0, 12, 1),  # COLCHESTER UTD   - Yellow & blue
    (0, 12, 7),  # DONCASTER        - Yellow & black
    (0, 12, 7),  # EXETER CITY      - Yellow & black
    (0, 12, 1),  # GILLINGHAM       - Yellow & blue
    (0, 10, 4),  # GRIMSBY TOWN     - Red & white
    (0, 12, 1),  # HALIFAX TOWN     - Yellow & blue
    (0, 12, 1),  # HARTLEPOOL UTD   - Yellow & blue
    (0, 10, 4),  # HEREFORD UNITED  - Red & white
    (0, 12, 7),  # LINCOLN CITY     - Yellow & black
    (0, 4, 7),   # MAIDSTONE UTD    - White & black
    (0, 12, 1),  # PETERBOROUGH     - Yellow & blue
    (0, 12, 1),  # ROCHDALE         - Yellow & blue
    (0, 12, 7),  # SCARBOROUGH      - Yellow & black
    (0, 4, 8),   # SCUNTHORPE UTD   - White & claret
    (0, 12, 0),  # SOUTHEND UNITED  - Yellow & navy
    (0, 12, 1),  # STOCKPORT        - Yellow & blue
    (0, 1, 4),   # TORQUAY UNITED   - Royal blue & white
    (0, 4, 10),  # WREXHAM          - White & red
    (0, 12, 1),  # YORK CITY        - Yellow & blue
]
assert len(TEAM_AWAY_KITS_1989_90) == 92

def pack_kit_word(style: int, col1: int, col2: int) -> int:
    return 0x8000 | ((style & 7) << 10) | ((col1 & 31) << 5) | (col2 & 31)

def build():
    WORK.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)
    lst_path = TMP / "micro_opt.lst"
    payload = assemble(PATCH_SRC, TMP / "micro_opt.bin", lst=lst_path)
    # Export base $0b3000 helper symbols for PMEXT.BIN ($16c000)
    import re
    wanted = {
        "l92_fill_rect", "l92_draw_str", "load_hd_file", "reset_team_names_92",
        "ui_logbase", "ui_mouse_held", "club_kit_picker", "draw_wait_pct",
        "ed_install_haga_hook",
    }
    sym_map = {}
    for line in lst_path.read_text(errors="replace").splitlines():
        m = re.match(r"^(\S+)\s+A:([0-9a-fA-F]+)", line)
        if m and m.group(1) in wanted:
            sym_map[m.group(1)] = int(m.group(2), 16)
    assert len(sym_map) == len(wanted), f"Missing exported base syms: {wanted - set(sym_map)}"
    (TMP / "pm_base_syms.inc").write_text(
        "".join(f"{k:<24} equ ${v:06x}\n" for k, v in sorted(sym_map.items()))
    )
    # Pad payload to multiple of 4 bytes
    if len(payload) % 4:
        payload += b"\x00" * (4 - len(payload) % 4)
    payload_longs = len(payload) // 4
    print(f"Assembled micro_opt.s: {len(payload)} bytes ({payload_longs} longs)")

    # Assemble tiny PC-relative stager at PMLA+$eed2 (copies payload at PMLA+$f000 to $b3000)
    stager_src = TMP / "stager.s"
    stager_src.write_text(f"""
        org $eed2
stager:
        lea     $f000(pc),a0
        lea     $b3000.l,a2
        move.w  #{payload_longs - 1},d2
.cp:
        move.l  (a0)+,(a2)+
        dbra    d2,.cp
        suba.l  #($eed2-$00a2),a1
        lea     ($0090-$00a2)(a1),a0
        jmp     (a0)
""")
    stager = assemble(stager_src, TMP / "stager.bin")
    assert len(stager) <= (0xf000 - 0xeed2), f"stager too big: {len(stager)}"
    print(f"Assembled stager: {len(stager)} bytes")

    # Copy originals/PLAYERME to build/game
    if BUILD.exists():
        shutil.rmtree(BUILD)
    shutil.copytree(ORIG, BUILD)

    pmla_path = BUILD / "FILES" / "PMLA"
    pmla = bytearray(pmla_path.read_bytes())

    # Verify original bytes in PMLA (file offset = 28 + text_offset)
    HDR = 28
    # 008c: lea $a2(pc),a1 (43fa 0014)
    assert pmla[HDR + 0x8c : HDR + 0x90] == bytes.fromhex("43fa0014"), \
        f"unexpected bytes at PMLA+$8c: {pmla[HDR+0x8c:HDR+0x90].hex()}"
    # 01de: jmp $10000.l (4ef9 0001 0000)
    assert pmla[HDR + 0x1de : HDR + 0x1e4] == bytes.fromhex("4ef900010000"), \
        f"unexpected bytes at PMLA+$1de: {pmla[HDR+0x1de:HDR+0x1e4].hex()}"
    # Verify data space at $eed2..tlen+dlen is all zeroes; NEVER grow PMLA past 79,409 bytes
    # because HAGA's fixed PMLA loader buffer clips the relocation tail if PMLA > $137b8!
    magic, tlen, dlen, blen, slen = struct.unpack_from(">HIIII", pmla, 0)
    orig_data_end = tlen + dlen
    assert all(b == 0 for b in pmla[HDR + 0xeed2 : HDR + orig_data_end]), \
        "non-zero bytes in PMLA data target region!"
    assert 0xf000 + len(payload) <= orig_data_end, \
        f"payload too large for PMLA 17,926B slack: {len(payload)} > {orig_data_end - 0xf000}"

    # Patch 008c -> jmp (a1) ; nop (4ed1 4e71)
    pmla[HDR + 0x8c : HDR + 0x90] = bytes.fromhex("4ed14e71")
    # Patch 01de -> jmp $b3000.l (4ef9 000b 3000)
    pmla[HDR + 0x1de : HDR + 0x1e4] = bytes.fromhex("4ef9000b3000")
    # Write stager at $eed2 and payload at $f000
    pmla[HDR + 0xeed2 : HDR + 0xeed2 + len(stager)] = stager
    pmla[HDR + 0xf000 : HDR + 0xf000 + len(payload)] = payload

    pmla_path.write_bytes(pmla)
    print(f"Wrote patched {pmla_path} ({len(pmla)} bytes)")

    demo_src = WORK / "DEMO92.DAT"
    if demo_src.exists():
        demo_bytes = bytearray(demo_src.read_bytes())
        # Store default Home (Plain, Royal Blue & White) at -$24c8(a4) and Away (Plain, Yellow & Navy) at -$24c6(a4)
        hum_kit_off = 92 * 100 + 2600 * 42 + (0x2e70 - 0x24c8)
        assert demo_bytes[hum_kit_off:hum_kit_off+4] == b"\x00\x00\x00\x00", "unexpected non-zero bytes at -$24c8..-$24c5(a4) in DEMO92.DAT"
        struct.pack_into(">HH", demo_bytes, hum_kit_off, pack_kit_word(0, 1, 4), pack_kit_word(0, 12, 0))
        (BUILD / "FILES" / "DEMO92.DAT").write_bytes(demo_bytes)
        print(f"Copied 92-team {demo_src.name} (+ default 1st & 2nd club kits) into {BUILD / 'FILES'}")

    # Task 2: Copy PM match segment + build Sensible Soccer assets, country packs & external overlays
    assert 0xb3000 + len(payload) + 1024 <= 0xb7b00, f"payload+BSS overlaps BR_STATE: ${0xb3000 + len(payload) + 1024:x}"
    pm_ram = WORK / "setup_ram.bin"
    if pm_ram.exists():
        pm_bytes = pm_ram.read_bytes()
        (BUILD / "FILES" / "PMCODE.BIN").write_bytes(pm_bytes[0x10000:0x25900])
        import sys
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        from build_sensi_assets import build_all as build_sensi_all
        build_sensi_all(BUILD / "FILES")
        sensi_run_src = ROOT / "patches" / "sensi_run.s"
        sensi_run_bin = assemble(sensi_run_src, TMP / "sensi_run.bin")
        assert len(sensi_run_bin) <= 0x4000, f"SENSIRUN.BIN too large: {len(sensi_run_bin)} > 16384"
        (BUILD / "FILES" / "SENSIRUN.BIN").write_bytes(sensi_run_bin)
        print(f"Assembled SENSIRUN.BIN: {len(sensi_run_bin)} bytes (resident at $159000)")
        # v1.2: Build 4 external 1989-90 country data packs (LG_ENG/SCO/ITA/ESP.BIN)
        from leagues_data import build_country_packs
        build_country_packs(BUILD / "FILES", pm_bytes[0x24090:0x245a5])
        # v1.3/v1.4/v1.5: Assemble external resident overlay PMEXT.BIN ($16c000, max 32 KB)
        pmext_src = ROOT / "patches" / "pmext.s"
        if pmext_src.exists():
            pmext_bin = assemble(pmext_src, TMP / "pmext.bin")
            assert len(pmext_bin) <= 0x8000, f"PMEXT.BIN too large: {len(pmext_bin)} > 32768"
            (BUILD / "FILES" / "PMEXT.BIN").write_bytes(pmext_bin)
            print(f"Assembled PMEXT.BIN: {len(pmext_bin)} bytes (resident at $16c000)")
        # v1.5: Assemble on-demand Custom Nation Editor overlay PMEDIT.BIN ($0d0000, max 48 KB)
        pmedit_src = ROOT / "patches" / "pmedit.s"
        if pmedit_src.exists():
            pmedit_bin = assemble(pmedit_src, TMP / "pmedit.bin")
            assert len(pmedit_bin) <= 0xc000, f"PMEDIT.BIN too large: {len(pmedit_bin)} > 49152"
            (BUILD / "FILES" / "PMEDIT.BIN").write_bytes(pmedit_bin)
            print(f"Assembled PMEDIT.BIN: {len(pmedit_bin)} bytes (on-demand at $0d0000)")

    # Patch HAGA: pp_nofade (remove grey fade on saves/loads) + pp_bigram_cache (4MB+ safe for $b3000)
    # + clamp HAGA's $424-derived RAM units against phystop ($42e >> 19) so MiSTerFPGA MEM1M + TOS 1.62
    # ($424=$08 while $42e=$100000) never relocates HAGA into unmapped $1f8000 (3-bomb Address Error!).
    haga_path = BUILD / "HAGA"
    haga = bytearray(haga_path.read_bytes())
    haga_edits = [
        # pp_nofade (verified against HAGA md5 b34607ed...)
        (0x0ffc, "61000168", "6100027a"),  # bsr.w $1278
        (0x16d8, "6100fa8c", "6100fb9e"),  # bsr.w $1278
        (0x1460,
         "43fa004622b8007045fafe3821ca007046fc2300323a003643fa003e30015240eb48d2c0",
         "103a0b2867402f38007045fafe3621ca0070323a00363001eb4843fb006446fc23004e71"),
        (0x149c, "46fc270021fa000600704e75", "46fc270021df00704e714e75"),
        # pp_bigram_cache: keep chunked cache on >=4MB 68000 machines so $b3000 isn't overwritten
        (0x3228, "2412", "602a"),
        # pp_phystop_ram: read tested phystop>>19 ($2(a0), from $42e.w) instead of $424.w bank config ($7(a0))
        # so MiSTerFPGA MEM1M + TOS 1.62 ($424=$08, $42e=$100000) relocates HAGA to $0f8000 instead of $1f8000!
        (0x21a0, "12a80007", "12a80002"),
    ]
    # Assemble exact bytes for pp_nofade $1460..$1483
    nofade_src = TMP / "haga_nofade.s"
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
    nf_bytes = assemble(nofade_src, TMP / "haga_nofade.bin")
    assert len(nf_bytes) == 36, f"unexpected nf_bytes len: {len(nf_bytes)}"
    haga_edits[2] = (0x1460, haga_edits[2][1], nf_bytes.hex())

    # Assemble 32-bit-clean HAGA $014c..$0199 (78 bytes): preserve upper words of d1/d2/d3/d4 = 0
    # and clamp $424-derived 512KB units d3 <= -1(a2) (phystop>>19) so BOTH RUNME.TOS and HAGA
    # relocate HAGA to $0f8000 (never unmapped $1f8000!) on MiSTerFPGA MEM1M + TOS 1.62 ($424=$08).
    haga_ram_orig = (
        "428316380424240302020001220302010004e409d401"
        "280302040002220302010008e409d801e20c42834a02"
        "6708263c00040000e5ab42824a04670a243c00100000"
        "e9aad6824843e64b15430004"
    )
    haga_ram_src = TMP / "haga_ram_clamp.s"
    haga_ram_src.write_text("""
        org     $014c
        moveq   #0,d3
        move.b  $424.w,d3
        move.l  d3,d2
        andi.b  #1,d2
        move.l  d3,d1
        andi.b  #4,d1
        lsr.b   #2,d1
        add.b   d1,d2
        move.l  d3,d4
        andi.b  #2,d4
        move.l  d3,d1
        andi.b  #8,d1
        lsr.b   #2,d1
        add.b   d1,d4
        lsr.b   #1,d4
        moveq   #0,d3
        tst.b   d2
        beq.s   .b1
        moveq   #1,d3
        subq.b  #1,d2
        lsl.b   d2,d3
.b1:    moveq   #0,d2
        tst.b   d4
        beq.s   .cl
        moveq   #2,d2
        lsl.b   d4,d2
        add.b   d2,d3
.cl:    cmp.b   -1(a2),d3
        bls.s   .ok
        move.b  -1(a2),d3
.ok:    move.b  d3,4(a2)
""")
    haga_ram_new = assemble(haga_ram_src, TMP / "haga_ram_clamp.bin")
    assert len(haga_ram_new) <= 78 and len(haga_ram_new) % 2 == 0
    haga_ram_new += b"\x4e\x71" * ((78 - len(haga_ram_new)) // 2)
    haga_edits.append((0x014c, haga_ram_orig, haga_ram_new.hex()))

    haga_edits.extend(patch_haga_pmmu_bypass(haga, force_81k=True))
    for off, orig_hex, new_hex in haga_edits:
        orig = bytes.fromhex(orig_hex)
        new = bytes.fromhex(new_hex)
        assert len(orig) == len(new)
        assert haga[off:off+len(orig)] == orig, f"HAGA+{off:#x} mismatch: {haga[off:off+len(orig)].hex()} != {orig_hex}"
        haga[off:off+len(new)] = new
    haga_path.write_bytes(haga)
    print(f"Patched {haga_path} (pp_nofade + pp_bigram_cache + ram_clamp + 68030_pmmu_bypass)")

    patch_d15_fic(BUILD / "FILES")
    patch_runme_falcon_stlow(BUILD / "RUNME.TOS")

if __name__ == "__main__":
    build()
