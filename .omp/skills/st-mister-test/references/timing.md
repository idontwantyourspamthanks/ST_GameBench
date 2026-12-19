# Isolate stutters, tearing and dropouts

Choose a repeatable passage with constant motion and a visible landmark. Include a stationary HUD and a scrolling background if possible. Keep identical route, input duration, starting state and warm-up. Measure a quiet baseline and the problem scene without SSH polling, screenshots or OSD. Add instrumentation in a separate run.

## Measure presentation

- Record losslessly at the actual output refresh with audio and timestamp information. Log source and HDMI rates, capture-card resampling and dropped frames. Check timestamps rather than trusting a nominal FPS label. For example, inspect the clip with:
  ```bash
  ffprobe -v error -select_streams v:0 -show_entries stream=width,height,avg_frame_rate,r_frame_rate:frame=best_effort_timestamp_time -of compact "$run/clip.mkv" > "$run/frames.txt"
  ```
- Track a fixed feature or compare consecutive frames in a moving region. Measure the HUD separately. Report hold-length histogram, longest hold, count above the intended cadence, affected timestamps and movement per second. Compression noise can defeat hashes. Repeated scenery or idle sprites can hide updates. Sparse PNGs can confirm gross shifts but cannot exclude one-frame glitches.
- At 50 Hz one refresh is 20 ms. A 25 Hz game normally holds two refreshes per update. A 50-to-60 Hz conversion can add periodic repeats. Compare a display and capture chain that accept the native rate when available. Distinguish a skipped render with steady simulation from slowed game logic. Compare raw core images to output for crop, horizontal shift, tear line and border changes.

## Measure the guest

Use bounded counters or a small preallocated event ring. Record VBL number, logic tick, render completion, requested and applied screen base, buffer ownership, I/O begin/end and audio producer/consumer indices. Keep VBL code short. Avoid printing and disk activity in timing-critical code. Export after the scene or freeze the last records visibly. Compare with counters disabled.

- VBL progresses but logic stops → mark each wait entry/exit, interrupt mask and last serviced IRQ. Test disk activity, semaphore ownership and missed wakeups. If VBL also stops, use a main-loop heartbeat independent of VBL.
- Logic stable but presentation slips → compare ready/display/free transitions, missed deadlines and actual Shifter latch timing. Check high/mid/low screen base writes, fine scroll, line width, Timer B split and register preservation. Compare Blitter and CPU paths if supported. Inspect NFSR edge fetches and HOG duration against the repository's 0.5 ms target.
- Sound breaks → locate gaps in recorded audio against frame timestamps. Compare PSG and STE DMA paths, mixer fill margin, ring wrap, sample count, missed refill interrupts and repetitive stale blocks. Compare alternate outputs if available. Muting output alone leaves mixer work running.
- Input stalls → compare a wired controller with the same mapping, verify joystick port and autofire, inspect existing host USB events and guest IKBD ACIA overrun/recovery. Isolate long masked sections and Blitter stalls.
- Load stalls → compare local disposable media against the failing storage path. Check read result, requested sector/count, retries, disk serial and change detection. On floppy check YM register 7 direction and port A drive/side bits. Replay with actual disk images and streamed PSG/FDC checks in Hatari. A faster storage device can mask timing bugs.

Correlate the first divergence with a single controlled change. Record counts, duration and confidence. A host event near a hitch warrants a repeat test before assigning cause.
