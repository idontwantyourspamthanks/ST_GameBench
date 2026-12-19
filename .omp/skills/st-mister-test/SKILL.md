---
name: st-mister-test
description: Test Atari ST and STE games on a MiSTer FPGA AtariST core. Reproduce bombs, freezes, resets, loading faults, scrolling judder, audio dropouts and input loss, collect host and guest evidence, decode crash screenshots and isolate differences from Hatari.
---

# Atari ST on MiSTer

**If the fault is still visible, capture it first.** Leave the core and media in place. Record video with audio, take a raw screenshot, note time and last inputs, and collect the host snapshot below if available. Only then try F12. A surviving OSD tells us something about MiSTer Main, very little about 68000 progress.

## Set up a reproducible run

- Find the actual game directory under `games/*/<slug>`. Read its findings, build notes and test routes. Look in its ignored `work/dumps/mister/` for prior captures. Never modify `originals/`. Use existing test images or private copies. Follow AGENTS.md if packaging.
- Use the user's identified box and established access. Prefer local evidence and physical controls when SSH is unavailable. Never guess credentials, scan for machines, weaken host verification or replay old session commands. Keep test media, traces and captures private. No host configuration changes, process restarts or core updates as part of evidence collection.
- Record git revision and local changes, patch version, hashes of actual **extracted** media and executable, core RBF filename/date, Main version, TOS version/hash, chipset, RAM, CPU setting, Blitter, video standard, active INI, scaler/sync, audio route, storage, controllers and all attached disks. Photograph OSD settings. Distinguish observed values from defaults. The [core README](https://github.com/MiSTer-devel/AtariST_MiSTer) includes inherited MiST notes. Check options against the installed build.
- Use the reported setup first. A useful gamebench baseline is STE, 4 MB, 8 MHz, TOS 1.62, colour ST-low PAL, normal disk timing. With F12 select the AtariST core, set machine and TOS, mount a disposable VHD in the first ACSI slot with floppies ejected, then cold boot. For floppy tests detach conflicting HD media, use A: and the intended B: or swap sequence. Check write protection and save requirements. Record actual boot path, including AUTO, desktop autostart or manual GEM launch. Distinguish cold reset, core reload, power cycle and warm reset.
- Use existing media if available. For authorized staging use a unique new test directory on the actual games volume, verify free space and hash after copying, and never overwrite a mounted image. Local `local_deploy_mister.py` can delete destination files even for a single slug. Avoid it for diagnostic staging. Its usual per-game root is `/media/fat/games/AtariST/ai-upgrades/me/`.
- Reproduce with a timed input script or written cues from a visible landmark. Include attract, start, sustained scrolling, load, death, last life, high scores, restart and return to title as applicable. Compare idle and active input. Count failures per attempts and time to failure. Stop after enough evidence for the next decision or on risk to saves or storage. Restore previous mounts and settings after the session when safe.

## Capture each layer

From the repo root, set `BOX` to the authorized SSH alias. Use a fresh local directory per run. These host probes only read data. Skip SSH when working offline.

```bash
S=.omp/skills/st-mister-test
mkdir -p work/dumps/mister
run=$(mktemp -d work/dumps/mister/run.XXXXXXXX)
probe() {
    date -u
    ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=yes \
        "${BOX:?set the known SSH alias}" sh -s -- "$1" < "$S/scripts/host.sh"
}
probe snapshot > "$run/before.log" 2>&1
# Optional in a separate pass, once per second for one minute
probe sample > "$run/samples.log" 2>&1 &
sampler=$!
# Reproduce here. Take the next snapshot immediately at the symptom.
probe snapshot > "$run/fault.log" 2>&1
wait "$sampler"
```

Check exit status and logs. If authentication or identity fails, stop remote attempts. Compare uptime, boot ID, Main PID/start time, memory, device counter deltas and new kernel events (MMC, USB, I/O, filesystem, OOM). Align kernel times to uptime and video landmarks. Missing tools, log rollover and SSH loss are evidence gaps. Inspect existing Main or [serial console](https://mister-devel.github.io/MkDocs_MiSTer/advanced/console/) output if available. Keep an external recording for full lockups. Host load and diskstats cannot measure guest FPS, registers or individual ACSI transactions.

With OSD closed use **Shift+Win+Print Screen** for raw output, Win+Print Screen for scaled. See the [MiSTer FAQ](https://mister-devel.github.io/MkDocs_MiSTer/basics/faq/). For an authorized screenshot on compatible [Main builds](https://github.com/MiSTer-devel/Main_MiSTer/blob/61378e4bd003eb9827ca513c6fcc21ae58c302a3/input.cpp#L6269-L6286), the following optional command requests one PNG on the box. Check the active core first. Skip this during timing measurements or suspected storage failure.

```bash
ssh -o BatchMode=yes -o StrictHostKeyChecking=yes "$BOX" \
  'test -p /dev/MiSTer_cmd && timeout 3 sh -c "echo screenshot stfault > /dev/MiSTer_cmd"'
```

Locate the new timestamped PNG under the active `screenshots/<core>/` folder, usually below `/media/fat`. Wait for completion, transfer only the selected file via SFTP or SCP to `$run`, open and confirm it. A successful FIFO write alone proves nothing about the image. If no frame appears, photograph the screen. Capture HDMI separately for processing artifacts.

## Decide what to measure next

| Symptom | Discriminating evidence |
|---|---|
| Bombs, reset, corrupt screen | Preserve the first and subsequent screens separately. Count bombs, record transition and buffer parity. Use [guest diagnostics](references/guest.md) for TOS records, private exception builds and PC mapping. |
| Frozen scene | Check independent progress of audio, animation, input, disk activity and OSD. A repeating DMA sample can persist after CPU failure. Use phase markers and separate main-loop and VBL counters. |
| Jerky motion, tearing, audio gaps | Use [timing tests](references/timing.md) to distinguish missed updates, late flips, raster shifts, mixer starvation and output cadence. |
| Disk stall or lost controls | Check media hashes and writable state, ACSI vs floppy, disk-change path, PSG port A, ACIA overruns and Blitter blocking. Correlate host errors and guest phase markers. |

Change one variable per comparison. Start with a known-good build on the same box and fresh copies of the same starting state. Match the failing media and boot path in [st-hatari-harness](../st-hatari-harness/SKILL.md) with sound enabled. Use the [hardware checklist](../st-prerelease-check/SKILL.md) for dirty RAM, interrupt and DMA hazards. A passing emulator run leaves a MiSTer failure open. MiSTer results alone cannot certify a physical STE.

Report the exact repro, expected and observed results, configuration, run counts, timeline, artifact paths, measured values, strongest supported cause, competing explanations and smallest next test. Label observations by source. Retest fixes on the same MiSTer route with diagnostics removed and include remaining gaps. If only offline analysis was possible, say so.
