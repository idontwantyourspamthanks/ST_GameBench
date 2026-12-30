# Gamebench Agent Guidelines

## Game missions

When working on a game mission, use [the workflow](tools/gamebench/README.md). Discover the existing stage with `./gb list`. For a configured title, read its `gamebench.json` and run `./gb next <slug> --json` before choosing work. Follow the user's current mission if it changes. Use `./gb autopilot <slug>` to resume trusted checks. Investigate failures from the recorded evidence and turn open goals into repeatable checks as you implement them. Keep manual review and hardware limitations explicit. Passing automated checks never authorizes promotion or release.

## Verification & Fidelity Contract

- **Evidence Must Follow the Final Edit:** Never declare a fix "verified", "working", or "spotless" based only on a clean build, exit code `0`, or captures taken before the final code/asset edit.
- **Audio Must Be Heard (`read_file` on `.wav` + `tools/media_checks.py`):** Never declare SFX, music, DMA mixing, or voice samples verified just because bytes were written to RAM or a script exited `0`. After the final edit, capture live Hatari audio (or render the exact STe DMA output buffer), run `python3 tools/media_checks.py wav <file.wav>` (checking silence, clipping, DC offset, and L/R stereo balance), open the `.wav` with `read_file` to listen directly, and state in one concrete sentence what you actually heard.
- **Gameplay Visuals Must Check Motion, Stability & User Launcher:** Single title/menu screenshots do not verify gameplay. For rendering, VBL, scrolling, or sprite changes, verify consecutive live gameplay frames using `tools/media_checks.py` (`analyze_frame_sequence` / `check_route_burst`: playfield motion > 0, stable HUD hash, zero single-frame black/brightness flashes) and smoke-test through the user's actual launcher (`tools/run_ste.sh` or `.vhd`). For Amiga/Arcade ports, generate a side-by-side `[reference | STe capture]` contact sheet (`make_comparison_sheet`) and inspect it with `read_file`.
- **Port, Don't Invent:** When porting from `originals/` or `alt/` (Amiga ADFs, Arcade ROMs, etc.), every sprite index, palette, HUD layout, enemy wave, and audio sample must trace to a real ROM/ADF offset or disassembly address. Never substitute synthetic scenery, guessed HUD layouts, or assumed sample slots — if something cannot be found or reproduced, stop and say so.
- **Mandatory `Verified:` / `Not verified:` Footer & Review Discipline:** End every implementation summary with a concise `Verified:` / `Not verified:` ledger (honesty about untested aspects is required and preferred over bluffing). In plan-and-execute sessions, include explicit post-edit artifact checks (PNG/WAV paths, launcher smoke test) in the plan; on major visual/audio milestones, use a fresh read-only verifier subagent to inspect the final captures and WAVs before declaring done.

## Release Artifacts

### Pre-Release Hardware Check

Before packaging or releasing any game (HD, VHD, or floppy), read `.omp/skills/st-prerelease-check/SKILL.md` and verify against the real-hardware checklist (4 MB STE TOS 1.62 ACSI VHD cold boot, GEM Desktop launch, uninitialized `<$0400`/junk RAM, Blitter HOG <= 0.5 ms vs. IKBD ACIA, HAGA `$300100` 4 MB cache, triple-buffering & NFSR edge cases, Mega STE 16 KB cache hardware clear on Blitter/DMA vs. TT/Falcon 68030 256-byte I+D software flush, and Falcon 030 TOS 4.02 14 MB: ST-Low VIDEL mode, crossbar `$ff8930`, 68030 8-byte `rte` frames & `cflush`). See section I of that skill for cache/DMA/Blitter details.

### Standalone Hard-Disk Images (`.vhd`)

For every game release, always build and include a standalone, auto-booting single-game hard-disk image (`.vhd`) for MiSTer / Hatari / real Atari ST hardware in the game's `dist/` directory alongside the HD zip (and floppy image where applicable):

- Register the game in `tools/make_game_vhds.py` (`SPECS`) and wire the game's `tools/package.sh` (or release script) to invoke `python3 tools/make_game_vhds.py <slug>` so every release automatically produces the single-game `*_vhd*.zip` in `games/<done|in_progress>/<slug>/dist/`.
- Each `.vhd` is an 8 MB raw `HDDRIVER` + FAT16 BGM partition image with `DESKTOP.INF` (TOS 1.x) and `NEWDESK.INF` (TOS 2.x/3.x) configured to auto-boot straight into the game (or `C:\AUTO\` for AUTO-booting titles), packaged with a `README.TXT`.
- Verify the standalone `.vhd` by cold-booting it in Hatari with `--gemdos-drive skip --acsi 0=<game>.vhd`.

### Floppy Releases (`.st` + `.msa`)

Before packaging or releasing any floppy image, read `.omp/skills/st-floppy-packaging/SKILL.md` and run `python3 tools/check_floppy.py <floppy.zip>` (wired into the game's `tools/package.sh`):

- **Prefer standard 720 KB (`80 × 2 × 9`)** for pure GEMDOS / `AUTO\`-folder games whenever the files fit. Never ship >80 tracks (older ST drives physically stop at track 80).
- **Always pair every `.st` with an uncompressed `.msa`** (verified round-trip) and include **`WRITING_DISKS.TXT`** in every floppy zip, so ST/PC/Gotek/Greaseweazle disk writers receive explicit geometry without guessing from a non-standard BPB.
- **Valid BPB**: `bps=512`, `(spt * nsides) & 0xFFFF != 0` (avoids DOS Makedisk 16-bit Divide Error), `nsects * bps == file_size`, and `tracks <= 80` (unless an original raw/hybrid disk requires an intentional exception, documented in `WRITING_DISKS.TXT` and explicitly allowlisted in `check_floppy.py`).
- **Distinct Atari ST TOS 24-bit disk serials (`$08..$0A`)** on every disk in a multi-disk set (`mformat -N` only sets the DOS serial at `$27..$2A` and leaves `$08..$0A` identical as `"049"`, breaking TOS `Mediach()` disk-change detection). Ensure non-bootable/mformat boot sectors do not sum to `$1234`.
- **Head placement & FDC hardware safety**: for custom-FDC or HAGA-on-floppy titles, park the head on track 0 (or assert exact alignment with HAGA's TOS snapshot track), verify 16 MHz Mega STE / TOS 2.06, and never clobber YM2149 Port A drive-select bits during floppy access.

### Run Scripts (`tools/run*.sh`)

Every game project must include a standard Hatari launcher suite in `games/<stage>/<slug>/tools/` (created automatically without needing to be asked):

- **`tools/run.sh`**: dispatcher accepting `[ste|st|megaste|tt|falcon|orig] [extra hatari args...]` (default `ste`). Uses `HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"` with fallback to `$(command -v hatari)` (preserving `HATARI=echo` for dry runs). Builds the patched tree for non-`orig` targets and boots `originals/` (or extracted `work/orig/`) for `orig`.
- **Thin wrappers** delegating to `run.sh`: `tools/run_st.sh`, `tools/run_ste.sh`, `tools/run_megaste.sh`, `tools/run_tt.sh`, `tools/run_falcon.sh`, and `tools/run_orig.sh`.
- **Media launchers**: `tools/run_vhd.sh` (extracts the latest `dist/*_vhd*.zip` `.vhd` and boots with `--gemdos-drive skip --acsi 0=<vhd>`) and, for floppy releases, `tools/run_floppy.sh` (extracts the latest `dist/*_floppy*.zip` `.st` and boots with `--gemdos-drive skip --disk-a <st> --fastfdc yes`).
- Mark all scripts executable (`chmod +x`) and verify with `bash -n` plus `HATARI=echo` dry-runs (confirming valid TOS ROM filenames in `tos/` and expected flags). Document them in the game's `README.md`.

## General Rules

- Never modify anything under `originals/`.
- Keep games in `games/2-in_progress/{0-paused,1-early,2-mid,3-late}/<slug>/` until the user explicitly declares them ready to promote to `games/3-done/<slug>/` (or `games/4-released/<slug>/`).
- **Keep READMEs & Links Up to Date:** Whenever moving a game between stage or bucket folders (or materially changing its status, version, or headline features), update the root `README.md` and any affected links or relative paths in other docs/scripts (`tools/gamebench/README.md`, cross-referencing game `README.md`s, `gamebench.json`, etc.), and verify that all relative markdown links in `README.md` resolve to existing files or directories.
- Always include a discreet `enhanced by dad_prg vX.Y` credit on the title screen so patched releases are clearly distinguished from originals.
