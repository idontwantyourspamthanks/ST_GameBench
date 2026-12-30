# Chase HQ

- Slug: `chase-hq`
- Status: **abandoned** (`games/0-abandoned/chase-hq/`)
- VHD source: `Atari3gb.vhd`, partition at offset 1380526080 (letters 0-F), folder ::/C/CHASEHQ
- Local copy: `originals/CHASEHQ` (git-ignored)
- Loader: Gamex (START.TOS + .PCH/.FIC)
- Machine/RAM notes: 1MB min; ST/STE/Mega STE.
- Alternatives found on VHD (not copied): none
- Total: 6 files, 580607 bytes

## Files

| path | bytes | md5 |
|---|---:|---|
| CHASEHQ/CHASEHQ.PCH | 102470 | a5edf242fce489fdf489f715e0263baa |
| CHASEHQ/CHQ | 409600 | 428b58b7223efdfaee1750a37d8ee043 |
| CHASEHQ/D15R_H5.FIC | 46918 | 4e8979db3831e41fac874f0a259d764e |
| CHASEHQ/GXUT251.PRG | 13057 | a11524e0e0dcd77325c33120b7a1d0f6 |
| CHASEHQ/README.TXT | 300 | c2f5e1b1326aced96ea1a69dcf7d651f |
| CHASEHQ/START.TOS | 8262 | e32491dde3261193e5dfcfab9c107884 |

## Run Scripts

PP's Gamex loader (`START.TOS` + `D15R_H5.FIC`) requires a real ACSI/IDE hard-disk image with `HDDRIVER` (`--gemdos-drive skip`). The launchers build an 8 MB auto-booting image in `build/play-<variant>/hd.img` automatically (requires `hd/HDDRIVER.SYS`, `hd/hddriver_root.bin`, `hd/hddriver_pboot.bin`):

- `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]` (default `ste`)
- `tools/run_st.sh` — 1 MB ST (TOS 1.04)
- `tools/run_ste.sh` — 1 MB 8 MHz STE (TOS 1.62)
- `tools/run_megaste.sh` — 2 MB 16 MHz Mega STE (TOS 2.06)
- `tools/run_tt.sh` — 4 MB 32 MHz TT (TOS 3.06)
- `tools/run_falcon.sh` — 4 MB 16 MHz Falcon (TOS 4.04, `--ide-master`)
- `tools/run_orig.sh` — unpatched original (1 MB STE)

Analysis notes: [`TRIAGE.md`](TRIAGE.md) and [`work/notes/vbl_budget.md`](work/notes/vbl_budget.md).
