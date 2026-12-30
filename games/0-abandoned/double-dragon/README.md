# Double Dragon

- Slug: `double-dragon`
- Status: **abandoned** (`games/0-abandoned/double-dragon/`; superseded by `games/2-in_progress/double-dragon-arcade/`, last worked state: Phase 0 round-trip build, recon, launchers & baseline route)
- VHD source: `Atari3gb.vhd`, partition at offset 1380526080 (letters 0-F), folder ::/D/DOUBLEDR
- Local copy: `originals/DOUBLEDR` (git-ignored, never modified)
- Loader: PP's HAGA conversion (`RUNME.TOS` + `HAGA`)
- Machine/RAM notes: 1 MB min.
- Alternatives found on VHD (not copied): none
- Total: 12 files, 1,886,178 bytes

## Documentation & Workflow

- **Engine Recon**: [`work/RECON.md`](work/RECON.md) (git-ignored local working notes — memory map, scroll/render pipeline, input hooks, entity struct & AI, audio & `.CRU` assets)
- **Triage Report**: [`TRIAGE.md`](TRIAGE.md)
- **Build (round-trip scaffold)**:
  ```sh
  python3 tools/ddpatch.py              # builds build/game/
  python3 tools/ddpatch.py --dump-work  # also dumps work/DDM.bin, work/RUNME_unpacked.tos, work/ddd/*
  ```
- **Automated Gamebench Checks**:
  ```sh
  ./gb autopilot double-dragon
  ./gb status double-dragon
  python3 tools/route_report.py double-dragon
  ```

## Hatari Launchers

All scripts in `tools/` are executable and accept extra Hatari flags (and `HATARI=echo` for dry-runs):

- `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]` (default: `ste`, 1 MB TOS 1.62)
- `tools/run_ste.sh` — 1 MB STE, TOS 1.62
- `tools/run_st.sh` — 1 MB ST, TOS 1.04
- `tools/run_megaste.sh` — 4 MB Mega STE, 16 MHz, TOS 2.06
- `tools/run_tt.sh` — 4 MB TT, 32 MHz, TOS 3.06
- `tools/run_falcon.sh` — 14 MB Falcon, 16 MHz, TOS 4.02
- `tools/run_orig.sh` — unmodified `originals/DOUBLEDR` on 1 MB STE, TOS 1.62
- `tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]` — cold-boot standalone `dist/DoubleDragon_Enhanced_v*_VHD.zip` (once packaged)

## Original Files

| path | bytes | md5 |
|---|---:|---|
| DOUBLEDR/DD240R.BMP | 77878 | 338b7b5304ab595f2cff698974bf00ad |
| DOUBLEDR/DDRAGON.SWR | 5346 | ab14683eab2ee0521f08cd0729f2b60f |
| DOUBLEDR/FDD273.HST | 69888 | d0e581e8620c04546a51e0331fe6b656 |
| DOUBLEDR/FILES/DDD | 559622 | d8d2f16eafe4b1ee96c1fdd188c3b4f3 |
| DOUBLEDR/FILES/DDM.FIC | 34857 | 536c1e457c28f38d59f5331c615722bd |
| DOUBLEDR/GS00.TOS | 525022 | a1652446173d564da360c58c79eae1e1 |
| DOUBLEDR/GS01.TOS | 525022 | 0192238a5c97f7c87e6f5a731557a20e |
| DOUBLEDR/HAGA | 13448 | b34607ed9baecc5982a5a01ecaf5a3dd |
| DOUBLEDR/LDD273.HST | 69888 | 0ec61a7050b56809e59c06a4677d754b |
| DOUBLEDR/LOG.TXT | 736 | 8f4017826f2e300e9ecedd3a2f789bb1 |
| DOUBLEDR/README.TXT | 293 | 697d83cdaa9e2039a4343446ec1e3604 |
| DOUBLEDR/RUNME.TOS | 4178 | ee335b94a9324bd2c8be8d3997c2c092 |
