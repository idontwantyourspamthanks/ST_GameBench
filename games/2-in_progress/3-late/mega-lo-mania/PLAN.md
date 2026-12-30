# Mega Lo Mania — Enhancement Roadmap

## 1. Overview & Baseline Findings

- **Source**: `originals/MEGALOMA` (PP's HAGA 2-disk conversion, `d1_MLM` 142 KB unpacked 68000 binary, `"Version 1.00 30/09/91"`, entry `jmp $5ed8`).
- **Extracted Assets**: Already unpacked in `work/st_files/` (69 ST files) and `work/amiga_files/` (93 files from Amiga v1.00 ADFs).
- **Asset Formats & Key Offsets**:
  - Graphics use standard Amiga IFF ILBM (`FORM/ILBM/BMHD/CMAP/BODY`).
  - 28 island names table at `0x13fdc` (`ALOHA`, ...).
  - 34 `.SPL` speech filenames at `0x07cb6`.
  - `QWERTY` keyboard table at `0x01d46` (from password entry).
- **Profiling Baseline (`TRIAGE.md`)**:
  - ~60.5% of total CPU is spent in software masked sprite/water blits (`$004d60` + `$0053bc`), holding the main loop (`$0064e4`) to ~3.5–7.7 Hz on animated scenes.
  - Stock ST YM2149-only audio forces `SPEECH`, `MUSIC`, and `SFX` to be mutually exclusive in `OPTIONS`.
- **Hardware & Release Constraints (`AGENTS.md`)**:
  - 1 MB / 4 MB STE TOS 1.62 + Falcon 030 TOS 4.02 compatibility.
  - Discreet `enhanced by dad_prg vX.Y` credit on the title screen.
  - Release artifacts: HD zip, standalone auto-booting `.vhd` (via `tools/make_game_vhds.py`), and `.st`/`.msa` floppy images (verified via `tools/check_floppy.py` and `.omp/skills/st-prerelease-check/SKILL.md`).

---

## 2. Phase 1 — Reverse Engineering & Native HD Loader

- Disassemble and map `d1_MLM`:
  - Entry point, memory map, and BSS/heap layout.
  - Disk/file I/O routines and HAGA interface.
  - ILBM `CMAP` / `BODY` loader.
  - VBL (`$70`) and IKBD (`$118`) ISRs.
  - Software blitter (`$004d60` / `$0053bc`).
  - Sound, music, and `.SPL` speech dispatch (`$0094f2` and `$07cb6`+).
  - Main simulation loop (`$0064e4`), island/epoch data tables, and AI decision routines.
- Replace the HAGA disk-swap prompt (`INSERT DISK 2 IN DRIVE A`) with a clean GEMDOS HD / RAM-cached loader so there are zero swap prompts.

---

## 3. Phase 2 — Amiga Audio & Simultaneous Sound on STE DMA

- Port Amiga in-game ProTracker MOD (`d1_mod.music` / `d2_mod.music`, 13 KB) and intro MOD (`d1_mod.warintro`, 225 KB).
- Port the 20+ missing Amiga digitized combat/UI SFX samples (`cannon2`, `missile1d`, `machinegun`, `xplo`, `laser2b`, `spit2`, `stick1`, `throw`, `GRUNT1d`, `musk`, `orch`, `wwind2`, `tymp`, etc.) and clean 8-bit PCM Amiga speech samples from Disk 2.
- Implement a 4-channel STE DMA (`$ff8901`) audio mixer so **Music + SFX + Speech all play simultaneously**.
- Unlock `OPTIONS` menu toggles so `SPEECH ON`, `MUSIC ON`, and `SFX ON` can all be enabled at the same time (original user request).

---

## 4. Phase 3 — STE Blitter Acceleration, 12-bit Palettes & QoL

- Offload masked software sprite/water blits (`$004d60`) and preshifting (`$0053bc`) to the STE Blitter (`$ff8a00..$ff8a3c`), respecting Blitter HOG <= 0.5 ms vs. IKBD ACIA.
- Restore Amiga 12-bit RGB (4096-color) palettes onto STE palette registers (`$ff8240–$ff825e`) directly in the ILBM `CMAP` loader.
- Add IKBD mouse click latching to prevent dropped clicks at busy frame rates.
- Add optional keyboard hotkeys (`Space` pause, `+/-` speed including 2x/4x turbo mode, and panel shortcuts) plus HD save/load support.
- Add discreet `enhanced by dad_prg vX.Y` credit on the title screen.

---

## 5. Phase 4 — AI Enhancements

- Add an `AI: NORMAL / SMART / BRUTAL` (or `ORIGINAL / ENHANCED / BRUTAL`) toggle in `OPTIONS` so original 1991 behavior remains selectable.
- **Stop drip-feed suicide attacks**: Add minimum squad-size and tech-parity checks before assaulting fortified sectors.
- **Fix late-game turtling / passivity**: Actively expand into empty or weak sectors and launch border counter-attacks instead of hoarding in the home tower.
- **Smarter mining & factory upgrades**: Prioritize missing rare elements for the current epoch and switch factories to newly invented weapons.
- **Smarter nuke targeting & shield defense**: Target high-value lab, factory, or high-population sectors, and prioritize shields/repairs when a rival reaches nuclear tech.
- **Dynamic underdog alliances**: Encourage trailing AIs to gang up on a snowballing leader and evaluate alliance offers/betrayals more sensibly.
- **Distinct god personalities**: Give Scarlet, Caesar, Oberon, and Madcap tunable aggression, tech, alliance, and nuke weights.

---

## 6. Phase 5 — Custom Island Pack & Skirmish Mode

- Reverse-engineer the island definition tables (`0x13fdc`+) and ILBM map assets (`ISLANDS.MLM`, `SMALLMAP.MLM`).
- Build a Skirmish / Island & Epoch Selector allowing selection of any island, starting epoch, starting men, AI difficulty, and 1P/2P mode.
- Create an original bonus **Custom Island Pack** (in the gamebench tradition of Nebulus, Moonshine Racers, Mouse Trap, and Entombed) with new island layouts, element distributions, and artwork.

---

## 7. Phase 6 — Two-Player Null-Modem / MIDI Mode + Chat

- Implement deterministic lockstep command-queue netcode over RS-232 (`$fffa29–$fffa2f` MFP USART, 9600/19200 baud) and/or MIDI (`$fffc04/$fffc06`, 31,250 baud) with a shared PRNG seed and per-turn state checksums.
- Lock game speed to default and disable pause in 2P mode.
- Replace one AI god slot with the remote human player; both players can ally with or fight the remaining 2 AIs (or each other).
- Add an in-game **trash-talk chat overlay** reusing the built-in `QWERTY` keyboard decoder (`0x01d46`) to send short messages over the link.
- Run automated headless 2-instance Hatari soak tests using `socat` virtual null-modem PTYs (`--rs232-in`/`--rs232-out` or `--midi-in`/`--midi-out`).

---

## 8. Phase 7 — Hardware Verification & Release Packaging

- Complete the pre-release hardware checklist (`.omp/skills/st-prerelease-check/SKILL.md`):
  - 4 MB STE TOS 1.62 ACSI VHD cold boot and GEM Desktop launch.
  - Blitter HOG <= 0.5 ms vs. IKBD ACIA stability.
  - Falcon 030 TOS 4.02 (14 MB) VIDEL, crossbar (`$ff8930`), and 68030 (`rte` / `cflush`) verification.
- Package HD zip, standalone auto-booting `.vhd` (via `tools/make_game_vhds.py`), and `.st`/`.msa` floppy set (verified via `tools/check_floppy.py`).

---

## 9. Evaluated & Declined — STinG (TCP/IP)

Direct STinG UDP/TCP support is **not worth implementing** for Mega Lo Mania due to low-RAM and TOS conflicts:

- `STING.PRG` and its `.STX` drivers load into low TPA RAM (`~$018000..$050000`) and rely on TOS's 200 Hz Timer C (`$114` / `etv_timer`) chain to poll network hardware (EtherNEC, NetUSBee, SLIP/PPP).
- Mega Lo Mania is a non-relocatable bare-metal binary hard-wired to `$004000..$0a5fff` that kills TOS and swaps TOS low RAM (including `STING.PRG`) out to `$180000` during gameplay via `tos_in`/`tos_out`.
- Swapping 100+ KB of RAM back and forth during gameplay to poll STinG would take ~10–15 ms per swap, stalling 12.5 kHz STE DMA audio and tanking FPS.
- If LAN/Internet play is ever desired for Mega Lo Mania, use an **external MIDI-over-UDP bridge** (leaving the existing 31,250 baud MIDI Ring code unchanged) or a **bare-metal RS-232 WiFi-modem driver** instead.
