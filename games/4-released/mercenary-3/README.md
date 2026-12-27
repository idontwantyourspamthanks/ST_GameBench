# Mercenary 3

- Slug: `mercenary-3`
- Status: **Released (v1.2)**
- VHD source: `Atari3gb.vhd`, partition at offset 1840700928 (letters G-R), folder ::/M/MERCEN3
- Local copy: `originals/MERCEN3` (git-ignored)
- Loader: Gamex (START.TOS + .PCH/.FIC)
- Machine/RAM notes: Gamex; 2MB min.
- Alternatives found on VHD (not copied): none
- Total: 7 files, 426824 bytes

## Enhanced Edition (v1.2)

- Multi-tab resident HUD overlay: Map (waypoints, route highlight, space-map click-to-autopilot), Inventory, Benson message log, numbered Teleports, Public Transport (bus/taxi & airport/spaceport routes) and controls quick-reference.
- 4-slot Quick Save / Quick Load (Shift+F1..F4 save, Shift+F5..F8 load).
- Native HELP menu preserved; runs on ST, STE, Mega STE, TT 030 (50 Hz) and Falcon 030.
- Packaged as HD folder, 720 KB floppy (`.st` + `.msa`) and standalone auto-booting 8 MB `.vhd`.

## Files

| path | bytes | md5 |
|---|---:|---|
| MERCEN3/GXUT270.PRG | 12990 | 2bf76f6677da80e725d76db4e8da0528 |
| MERCEN3/M3T.FIC | 15478 | a6c9ac473a8dc345fe73357195494fdd |
| MERCEN3/M3W.FIC | 275683 | 681f7794fd4b393869624ed4e0a08691 |
| MERCEN3/MERC3.PCH | 102470 | f5eed75c0c78612112f3a9440ea6f806 |
| MERCEN3/MERCEN3.TXT | 12800 | ce7ae78fc9ace3dd5a7e210c9cefcc7b |
| MERCEN3/README.TXT | 281 | 2d895c8d11ac4713ecc2d20990359106 |
| MERCEN3/START.TOS | 7122 | 55259f3cf982de7e8bbdabce6ea9fe5f |

## Run

```sh
tools/run.sh [ste|st|megaste|tt|falcon|orig]    # standard Hatari launcher (default: ste)
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]     # floppy image from dist/
```
