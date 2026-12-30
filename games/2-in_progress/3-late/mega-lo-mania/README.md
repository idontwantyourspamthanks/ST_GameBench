# Mega Lo Mania

- Slug: `mega-lo-mania`
- Status: **in progress — late** (`games/2-in_progress/3-late/mega-lo-mania/`; v1.1 HD/VHD/floppy builds in `dist/`)
- VHD source: `Atari3gb.vhd`, partition at offset 1840700928 (letters G-R), folder ::/M/MEGALOMA
- Local copy: `originals/MEGALOMA` (git-ignored)
- Loader: PP's HAGA conversion (RUNME.TOS + HAGA)
- Machine/RAM notes: 1MB min.
- Alternatives found on VHD (not copied): none
- Total: 11 files, 1769815 bytes

## Files

| path | bytes | md5 |
|---|---:|---|
| MEGALOMA/FILES/MES2.FIC | 83745 | 5a852ce041781ec04b4b03262de0544a |
| MEGALOMA/FILES/MM1 | 732160 | fc661d6f09224c10ceeb297522b7648e |
| MEGALOMA/FILES/MM2 | 691200 | 6678deda58d4e1fa215ca3812f2cfd38 |
| MEGALOMA/FMM273.HST | 69888 | 3e282ee35a2f8fb139716b846418bc90 |
| MEGALOMA/HAGA | 13448 | b34607ed9baecc5982a5a01ecaf5a3dd |
| MEGALOMA/LMM273.HST | 69888 | cf6e08da7e8dd2b1575b8ead4e0cf770 |
| MEGALOMA/LOG.TXT | 852 | 2ff574d4a558cfedd17c8a0d7429d1c6 |
| MEGALOMA/MANUAL.TXT | 26703 | 7f99726231deaec27210b9d813cafd02 |
| MEGALOMA/MM240R.BMP | 77878 | da2894a132bd16af03a53a3b91b7d0a8 |
| MEGALOMA/README.TXT | 291 | b4ac64a6ff23698bc991ba0a0692c452 |
| MEGALOMA/RUNME.TOS | 3762 | 85f580b4797b5b17285bd92b80b92793 |

## Requests

- Request: have all the audio and music enabled at the same time.

## Enhancements (v1.1)

- Amiga `WARINTRO.MOD` intro + `MODMUSIC.BIN` on stereo STE DMA (12.5 kHz stereo STE / 25 kHz stereo 16 MHz Mega STE & Falcon) with authentic L-R-R-L panning and Sector-X SFX panning (cols `0..3`).
- Full STE Blitter offload (`$0053bc`, `$004d60`, and `>16 px` `$004e6a` in shared-bus mode) + Amiga 12-bit STE/Falcon palettes.
- Speech: 34 Amiga 8SVX phrases — full RAM preload on 2 MB+, or 72 KB 4-bit IMA-ADPCM LRU cache on 1 MB STE (zero DMA pauses on hits).
- RTS hotkeys (`Tab` cycle sectors, `B/M/R/F/H/D/E` panels, `Q/Esc` back) + `Shift+Click ±10` men.
- AI difficulty (`NORMAL / SMART / BRUTAL`), Skirmish & Custom Island Pack Creator (`HD` + `A:\CUSTOM.MLM`).
- 2–4P Multiplayer over **MIDI Ring** or bare-metal **MFP RS-232 (`$fffa29`, 19200 8N1)** with a built-in **WiFi232/Zimodem AT terminal** (`MODEM` button) and flicker-free chat (`T`/`C`).

## Run

```sh
tools/run.sh [ste|st|megaste|tt|falcon|orig]    # standard Hatari launcher (default: ste)
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]     # 3-disk floppy set from dist/
tools/run_2p.sh                                 # 2-player MIDI ring
tools/run_4p.sh                                 # 4-player MIDI ring
```
