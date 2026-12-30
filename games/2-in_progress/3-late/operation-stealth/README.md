# Operation Stealth (English)

- Slug: `operation-stealth`
- Status: **in progress — late** (`games/2-in_progress/3-late/operation-stealth/`; v1.1 EN/FR/ES/IT HD/VHD/floppy builds in `dist/`)
- VHD source: `Atari3gb.vhd`, partition at offset 1840700928 (letters G-R), folder ::/O/OPSTEALE
- Local copy: `originals/OPSTEALE` (git-ignored)
- Loader: Gamex (START.TOS + .PCH/.FIC)
- Machine/RAM notes: 1MB min.
- Alternatives found on VHD (not copied): OPSTEALF (French version, same layout)
- Total: 34 files, 2069749 bytes

## Files

| path | bytes | md5 |
|---|---:|---|
| OPSTEALE/D15R_F4.FIC | 66176 | 548b3cf948cb2ceb1727678a972052e3 |
| OPSTEALE/D15R_HH4.FIC | 66010 | 2f380ba487a334963a1935f8a1b10c11 |
| OPSTEALE/FILES/DELPHINE.FIC | 41836 | a944090fd47f3466888a561f12a7c6a8 |
| OPSTEALE/FILES/EGOUBASE | 17044 | 8932f627148e6b7c9bc6d05a3d9f2dd3 |
| OPSTEALE/FILES/ERRMESS.DAT | 1440 | ab02342d5b89b1a3998eb32f2eca112a |
| OPSTEALE/FILES/INSTALL.PRG | 5950 | 827a97328f19da795dffc8879552236d |
| OPSTEALE/FILES/LABYBASE | 18758 | c568a72b62ba7c3d6eab5dc7755f9877 |
| OPSTEALE/FILES/MIDI.OFF | 5 | 2c736291cde3f582fb3d0898341b2294 |
| OPSTEALE/FILES/OSTL | 480 | c01c25807057a21ee75969a35a0a1a33 |
| OPSTEALE/FILES/POLDAT.DAT | 512 | f2b555e6826945993b481e7dfc59b99a |
| OPSTEALE/FILES/PROCS0 | 56047 | db5c519b7b5d56a7137691b402765b3e |
| OPSTEALE/FILES/PROCS1 | 61042 | d7821d1ac86d718a05e02590282ed475 |
| OPSTEALE/FILES/PROCS2 | 75238 | 4b84ae9eb5258553fcd76c7fcfc66dca |
| OPSTEALE/FILES/SAMPLES | 38887 | b4076cb7c6627158ac0086cad35a6530 |
| OPSTEALE/FILES/SD01A | 96406 | c7a64467dede72a1e2169b4bf7ed40a6 |
| OPSTEALE/FILES/SD01B | 262284 | 60046e399388e0454ebfc06d2027bc4d |
| OPSTEALE/FILES/SD01C | 65924 | 94e59bc43d02e991136ae0bb9a1d5d2c |
| OPSTEALE/FILES/SD01D | 51574 | 231be7286b6b366d9cf707dc5e73b286 |
| OPSTEALE/FILES/SD02 | 537112 | 9d0f596c0d17d5b3a1cf479349cac265 |
| OPSTEALE/FILES/SD03 | 207962 | 6c908b3069331eda8e162ebd851c460e |
| OPSTEALE/FILES/SDSONS | 23862 | aa3d65d85e27a53150e3ab76449e7c99 |
| OPSTEALE/FILES/SDSONS2 | 13030 | 07309758dc8bd86beeb95ad55ca61c28 |
| OPSTEALE/FILES/SDSONS3 | 13120 | ea36736dae04567e6184a08cfea71e10 |
| OPSTEALE/FILES/SINTRO2 | 202124 | cf5fee27e9f35dfa1e0cf113a75fc677 |
| OPSTEALE/FILES/TEXTE.DAT | 5764 | 3e6f5ff8cbf53d75457965c0dda2da4b |
| OPSTEALE/FILES/VOL.1 | 42 | 200fa9a04c6f6208da06a6acb2253a55 |
| OPSTEALE/FILES/VOL.2 | 66 | c1b09a05fc5c5c0d6e075a44b248c9c5 |
| OPSTEALE/FILES/VOL.3 | 42 | 822dd0bd3ed46c188934bf43ff0a3990 |
| OPSTEALE/FILES/VOL.CNF | 8301 | 77cc34cdb99308ebb34c04123276f6ec |
| OPSTEALE/GXUT275.PRG | 12280 | 8d3c78e51893cb5e5e813bcfd2d40ecf |
| OPSTEALE/OPSTEAL.PCH | 102470 | 035a5237ae653a2d5c30e06de3abdeba |
| OPSTEALE/README.TXT | 434 | 936c2c4f86af33e33693902f2531f9e6 |
| OPSTEALE/SOLUTION.TXT | 8997 | ce6fe359333c047b3e60da289899b081 |
| OPSTEALE/START.TOS | 8530 | 318f2b59965f39edda80c869be3e069c |

## Run

```sh
tools/run.sh [ste|st|megaste|tt|falcon|orig]         # standard Hatari launcher (default: ste)
tools/run_ste.sh                                     # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]     # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]       # 4-disk floppy set from dist/
LANG_CODE=fr tools/run_vhd.sh ste4                   # launch FR/ES/IT edition (en|fr|es|it)
```

## Build & Package (v1.1)

```sh
tools/package.sh         # builds EN, FR, ES, IT HD + VHD + validated 4x720 KB Floppy sets
tools/package.sh fr      # build a single language (en|fr|es|it|all)
```
