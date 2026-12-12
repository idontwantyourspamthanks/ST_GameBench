# Damocles Atari Jaguar Port — Known Issues

1. **Benson Message Ticker Sound (`jerry_ym.s` / `$052402`)**
   - Engine sound (Channel C) sounds good at speed, but the Benson text message sound (Channel A, written at `$052432`/`$052446`) currently plays as a low beep rather than the Atari ST's high-pitched burbling sound.
   - Deferred so we can focus on Stage 2 (Tom GPU/Blitter 3D graphics offload); revisit when tuning Jerry DSP audio.

2. **Engine Noise at Slow / Normal Pace (`jerry_ym.s`)**
   - When slowing down to normal pace, the engine sound is supposed to be a white-noise hiss, but currently sounds garbled/harsh (likely Jerry DSP YM2149 noise LFSR period/clocking).
   - Deferred to the Jerry DSP audio tuning pass alongside #1.

3. **Occasional Stray Road Artifact During Flight (`tom_rast.s` / `jag_emit_line` / `jag_emit_poly`)**
   - During part of the flight, a stray bit of road occasionally appears where it shouldn't.
