# Kick Off 2 v1.1.0 soak notes

## Scope

Hatari 2.6.1, 8 MHz 68000 STe, TOS 1.62, 1 MB, sound enabled. Each series cold boots a private copy of the compact floppy with normal FDC timing, no hard drive and host fast-forward. A return to the Single Game menu is required after the second result screen. Repeated matches share the running machine and the floppy.

## Results

18 completed 1 MB matches covered 186.88 minutes of emulated match samples and 540,402 frame publications. Both four-match series returned to the menu every time. The alternating rerun completed three matches in one boot, starting with radar off, turning it on in the second match and verifying the default was restored in the third.

| Build | Completed matches | Frames | VBLs | Average fps |
| --- | ---: | ---: | ---: | ---: |
| 1 MB default, 50 Hz | 11 | 333,822 | 338,401 | 49.32 |
| 1 MB with radar, 50 Hz | 7 | 206,580 | 222,239 | 46.48 |
| Main 2 MB with radar, 60 Hz | 1 | 31,900 | 38,472 | 49.75 |

The first alternating series received a termination signal in the third match. The last recorded frames and camera coordinates were still advancing. The cause of termination is unknown. Only the first two menu returns count toward the totals.

The counter measures completed frame publications. For each setting the rate is the selected refresh multiplied by total completed frames divided by total VBLs over the sampled halves. The match scripts also report moving-camera windows separately, excluding walkout, corner and stats flags. Camera movement cannot identify every moment of player control. Match events and stoppages vary between runs.

## What changed during testing

- The 1 MB match setup now initializes both the D-key flag and the radar drawing state to off. D uses the game's native enable path. X cycled through all five scales in live play. The main edition keeps its original radar default.
- A debugger trace showed a D key in the BIOS buffer while KO2 received a previously queued Space. The fast keyboard check saw the BIOS queue empty and stopped checking GEMDOS. Both editions now poll GEMDOS on entry to play and after key input until it reports empty. A follow-up trace returned D on each of four presses and the two radar buffers alternated between visible and clear.
- An injury can block the original keyboard loop until a substitute is chosen. A second prompt can continue drawing a static field until Space confirms the change. The earlier test sent an extra substitution key after play had resumed. Two exploratory runs exceeded the test's half-length bound after waiting on this prompt. Space allowed play to continue. These runs are excluded from the timing figures. The updated test checks frame progress before sending a key and watches the substitution state when the camera stays still.

## Other checks

- Normal, Wet, Soggy and Artificial pitches each completed both halves. The three alternate conditions were selected by a debugger write to the game's condition field at kit load. The loader's selected asset index was checked independently. This does not verify the options menu.
- Practice covered both axes, a corner, clearing the overlay, leaving with Escape and restarting. A separate cold boot prefilled $380 through $3ff with alternating $a5 and $5a bytes and passed the same exercise.
- Both 720 KB floppy archives passed geometry and ST/MSA round-trip checks. Strict PSG checks reported zero warnings and zero violations on ST, STe and Mega STe. Traces included 2,857, 1,071 and 1,317 FDC commands respectively.
- The main floppy completed a two-half match at 2 MB with 60 Hz selected. The standalone ACSI VHD cold booted to Classic on a 1 MB STe and enhanced Practice on a 4 MB STe. The 4 MB HAGA cache pointer was $300100.

## Performance leads

Three Hatari instruction profiles sampled different stretches of the same match. The numbers below include waiting and Blitter stalls charged to the initiating instructions. Scene differences limit comparisons. Replaying the same sequence would give a better estimate of potential savings.

| Approximate share of cycles | Default off | On | Off again |
| --- | ---: | ---: | ---: |
| Sprite draw and restore | 14.9% | 13.9% | 13.2% |
| HUD draw and restore | 12.5% | 11.3% | 12.3% |
| Radar lines, dots and shared underline restore | — | 14.5% | — |
| Vertical blank wait loop | 14.2% | 3.7% | 23.5% |

Start with the HUD. Measure per-box widths and masked Blitter writes, then test trimming empty edge words. Preserve the save-under data for each buffer. Compare against the same captured play sequence across all 16 horizontal shifts, wrapped rows, player names, score changes, corners and messages. A second candidate is the cost of restoring sprites when players cluster. Measure late frames during these events separately from walkouts and waiting for input. The wait loop reflects spare time on some frames, so reducing it alone would not demonstrate a gain.

## Outstanding review

Real machines, physical floppy changes and saves, long competition modes, four-player hardware, desktop launches, TT and Falcon compatibility, exact Blitter bus occupancy, audible glitches and display tearing still need review. The measurements count published frames per emulated VBL. They cannot certify unique scanouts or real hardware timing.
