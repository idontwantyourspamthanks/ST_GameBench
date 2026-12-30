# Damocles

- Slug: `damocles`
- Status: **released** (`games/4-released/damocles/`; see `dist/` for release packages)
- VHD source: `Atari3gb.vhd`, partition at offset 1380526080 (letters 0-F), folder ::/D/DAMOCLES
- Local copy: `originals/DAMOCLES` (git-ignored)
- Loader: Gamex (START.TOS + .PCH/.FIC)
- Machine/RAM notes: Gamex; 2MB min.
- Alternatives found on VHD (not copied): none
- Total: 8 files, 402337 bytes

## Files

| path | bytes | md5 |
|---|---:|---|
| DAMOCLES/DAM.FIC | 220267 | 4a62459bf79ebe9138b2ddc468ef4974 |
| DAMOCLES/DAMOCL.PCH | 102470 | 958ef567f10af6ea6c489a78aca80c91 |
| DAMOCLES/DAMOCLES.DOC | 12378 | d3c309b56dc9cd2e3694492c0b7fddc3 |
| DAMOCLES/DAMOCLES.TXT | 10664 | 3fe395140c50dd505767e1157a704593 |
| DAMOCLES/GXUT270.PRG | 12990 | 2bf76f6677da80e725d76db4e8da0528 |
| DAMOCLES/README.TXT | 293 | 0bb087f91b82e07f8d7bc121d378e5c3 |
| DAMOCLES/START.TOS | 7098 | 956abf5f142ec81867b7e844dfa22306 |
| DAMOCLES/UPPT.FIC | 36177 | 2847dfe8ff733e6fc31eb8e6043fad81 |

## Run

```sh
tools/run.sh [ste|st|megaste|tt|falcon|orig]    # standard Hatari launcher (default: ste)
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]     # floppy image from dist/
tools/run_jag.sh                                # Atari Jaguar port in BigPEmu
```
