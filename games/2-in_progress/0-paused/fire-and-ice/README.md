# Fire and Ice

- Slug: `fire-and-ice`
- Status: **in progress — paused** (`games/2-in_progress/0-paused/fire-and-ice/`; intake & 1 MB STE VBL budget analysis)
- VHD source: `Atari3gb.vhd`, partition at offset 1380526080 (letters 0-F), folder ::/F/FIREICE
- Local copy: `originals/FIREICE` (git-ignored)
- Loader: PP's HAGA conversion (RUNME.TOS + HAGA)
- Machine/RAM notes: 1MB min; uses little RAM; more RAM only speeds loading.
- Alternatives found on VHD (not copied): none
- Total: 23 files, 1697662 bytes

## Documentation

- **VBL Budget Analysis**: [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md) (1 MB 8 MHz STE cycle-exact profile, architecture breakdown, and enhancement feasibility; raw dumps archived locally under `work/dumps/`, git-ignored)
- **Triage Report**: [`TRIAGE.md`](TRIAGE.md) (initial automated triage probe)

## Hatari Launchers

All scripts in `tools/` are executable and accept extra Hatari flags (and `HATARI=echo` for dry-runs). Until `build/game` exists, `run.sh` copies `originals/FIREICE` into scratch `build/play-orig`:

- `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]` (default: `ste`, 1 MB TOS 1.62)
- `tools/run_ste.sh` — 1 MB STE, TOS 1.62
- `tools/run_st.sh` — 1 MB ST, TOS 1.04
- `tools/run_megaste.sh` — 4 MB Mega STE, 16 MHz, TOS 2.06
- `tools/run_tt.sh` — 4 MB TT, 32 MHz, TOS 3.06
- `tools/run_falcon.sh` — 14 MB Falcon, 16 MHz, TOS 4.02
- `tools/run_orig.sh` — unmodified `originals/FIREICE` on 1 MB STE, TOS 1.62
- `tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]` — cold-boot standalone `dist/*_vhd*.zip` (once packaged)

## Files

| path | bytes | md5 |
|---|---:|---|
| FIREICE/FILES/D15H5.FIC | 38975 | 70b81c4daa0ed1255a12e31f65fb1888 |
| FIREICE/FILES/FI0 | 32128 | 1a00371b9581c99628a52e57f64fa558 |
| FIREICE/FILES/FI1 | 32128 | c0335170373b579c2db082ffb17c0e48 |
| FIREICE/FILES/FI2 | 6240 | cb26927c00b174dc8a28307bef5100a8 |
| FIREICE/FILES/FI3 | 6 | 4aff02515d316e300464e0736127325d |
| FIREICE/FILES/FI4 | 166 | 1f76fe92d308043d276505c7318c5219 |
| FIREICE/FILES/FI5 | 39634 | ffc03bc39f1fa7d4f8944d646b41de32 |
| FIREICE/FILES/FI6 | 190032 | b1034b44ff8d6cca12599a63a305f52b |
| FIREICE/FILES/FI7 | 199562 | 2a6480e7caa72aa798f5b0be8741758e |
| FIREICE/FILES/FI8 | 204688 | 0417b30e539d0abe6a82dc910be5b05d |
| FIREICE/FILES/FI9 | 177674 | e5678fa02b0c32418463cb40d942316e |
| FIREICE/FILES/FIA | 204786 | 93ecbb58b585909887781039f364db10 |
| FIREICE/FILES/FIB | 133254 | 46581e0afdb58408a7646aa6459488e3 |
| FIREICE/FILES/FIC | 193578 | c8d941eaea4a66061d0bc0666a7e7343 |
| FIREICE/FILES/FIRA1.FIC | 102670 | e9b71aa1318b3d35e711661b5a488e87 |
| FIREICE/FILES/GL.FIC | 5425 | 09b84b0fa199845c15504d821c91f854 |
| FIREICE/FIREICE.PCH | 102470 | e8ea642445e8b2c2049502ffad33eb26 |
| FIREICE/FIREICE.TXT | 13399 | 6da34c4a5a7e3acdf4385906ff55b30b |
| FIREICE/GSAU.TOS | 250 | 2b6731886a5629058e40568dcf40181b |
| FIREICE/HAGA | 10936 | 4d75bae8e5ee18f80efdd2de8c1b5c81 |
| FIREICE/LOG.TXT | 2850 | f449924a6d1146dbc03d4f0aa189fb3f |
| FIREICE/README.TXT | 1757 | d9499ae960e77a9cb8389a4cfc098c05 |
| FIREICE/RUNME.TOS | 5054 | 713dc7e1d8e5728f8e7f157008209ea0 |
