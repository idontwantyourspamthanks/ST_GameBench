# Kick Off 2 + World Cup 90

Dino Dini / Anco Software (1990), based on PP's HAGA conversion and the supplied Amiga pitch and audio data. Enhanced by dad_prg.

## v1.1.1 release

Version 1.1.1 ships as one release with four downloads. v1.1.1 moves the 4 MB whole-image KRD cache to `$280100`, fixing a boot crash when large resident drivers push HAGA's relocated loader down into `$300100`. Earlier versions up to v1.0.9 are also in `dist/`. The two editions have separate loaders and engines. Use the main edition on larger machines.

| Edition | Enhanced play | Media | Renderer |
| --- | --- | --- | --- |
| KickOff2_Enhanced | 2 MB or more on STe / Mega STe | 720 KB floppy, HD folder, 8 MB ACSI VHD | KO2STE.STE, three buffers and all five radar scales cached |
| KickOff2_1MB | 1 MB STe | 720 KB floppy only | KO2LOW.STE, two buffers and one radar scale cached |

The main edition runs Classic on a plain ST, a 1 MB STe, or an Atari TT 030 (no Blitter, TOS 3.06). On an Atari Falcon 030 (14 MB, TOS 4.02, RGB & VGA) `RUNME.TOS` auto-switches VIDEL to ST-Low, configures the Falcon DMA crossbar (`$ff8930`/`$ff8937`), flushes 68030 I+D caches, and runs the full Enhanced `KO2STE.STE` engine. Both TT and Falcon use PP's HAGA 68030 PMMU bypass and 32-bit-clean `D15RF`/`D15RH` exception vectors. The compact edition needs a clean floppy boot. A hard disk driver can leave too little free RAM for its fixed memory layout. The loader checks available space before loading the engine.

Both engines use hardware scrolling, Amiga pitches, the Blitter HUD and DMA sound. The compact engine keeps 64 sprite slots, protects pending sprites against eviction and uses a 4 KiB file cache with direct reads for larger requests. Changing radar scale can pause play while the new scale is built.

The 1 MB floppy runs at fixed **50 Hz PAL** with **radar off at the start of a match**. Press **D** to toggle the radar and **X** to change its scale when visible. The main build retains the original radar default and **H** switches between 50 and 60 Hz. Both editions now check for buffered keyboard input after menu transitions even when the BIOS keyboard queue looks empty.

**Esc** returns to the menu. If play stops on an injury notice, try **F4** or **F5** to choose a substitute. If the HUD says **SUBSTITUTE PLAYER**, press **Space** to confirm.

## Performance and verification

See [the 1 MB soak report](SOAK.md) for the timing samples and remaining hardware checks. The refresh rate and the number of completed frames can differ.

Run `./gb autopilot kick-off-2` from the repository root. It builds scratch media, checks both floppy formats, runs full 1 MB matches with radar off and on, measures Practice on 1 MB floppy and 2 MB GEMDOS, and checks joystick and disk access on ST, STe and Mega STe.

After a passing build, run these from the game directory. Each command cold boots once. Success requires both halves and a menu return for every match. The script prints its output directory under `.gamebench/kick-off-2/`.

```sh
tools/soak.sh off 4
tools/soak.sh on 4
tools/soak.sh alternate 3
KO2_TEST_PITCH=3 tools/soak.sh off 1
```

The optional `KO2_TEST_PITCH` debugger override selects Normal (0), Wet (1), Soggy (2) or Artificial (3) at kit load and checks the loaded pitch number. This tests the floppy data path and renderer independently of the options menu. Omit it for an unmodified session.

Before release, repeat matches on real hardware, including cold boots with junk RAM, injuries, all four pitch conditions, corners, radar changes, disk saves and reloads. Check audio, four-player input, tearing, Blitter timing and floppy head position. ACSI and GEM Desktop launches, Mega STe cache behaviour and TT/Falcon video, audio and cache handling still need hardware review.

## Build and launch

From this directory, run `python3 tools/ko2patch.py` to build `build/game`, `build/floppy` and `build/floppy_1mb`. Run `python3 tools/mkfloppy.py` to create the floppy images and archives. The release script `bash tools/package.sh` writes all four archives to `dist/` and validates both ST/MSA pairs.

```sh
# Test archives outside dist
FLOPPY_ZIP=build/test-v1.1.1/KickOff2_1MB_v1.1.1_Floppy.zip tools/run_floppy.sh 1mb --fastfdc no
FLOPPY_ZIP=build/test-v1.1.1/KickOff2_Enhanced_v1.1.1_Floppy.zip tools/run_floppy.sh ste --fastfdc no

# Launch from dist once the corresponding archive is present
tools/run_floppy.sh [1mb|ste|st|megaste|tt|falcon]
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]

# Development launchers
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/play.sh [--original] [--machine ste|st|megaste] [--ram 1024|2048|4096] [--fresh]
```

The wrappers `run_ste.sh`, `run_st.sh`, `run_megaste.sh`, `run_tt.sh`, `run_falcon.sh` and `run_orig.sh` in `tools/` select the matching target. Use `HATARI=echo` to inspect the command.
