# Recover guest state

A stock host shell has no assumed 68000 debugger. Use evidence from the guest. Run commands from the repository root with `S=.omp/skills/st-mister-test`. PNG decoding needs Pillow.

## Existing crash

Classic TOS bomb counts suggest vectors 2 (bus), 3 (address), 4 (illegal instruction), 5 (divide by zero), 8 (privilege), 10/11 (line A/F). Verify the handler and distinguish sequential failures. A corrupted vector, stack or screen can obscure the original fault.

If the guest returned to GEM, an existing trusted supervisor-mode dump tool can copy $380–$3FF immediately into its own buffer before saving it to scratch media. Use a raw block or flat RAM from address zero. Avoid resetting to get a dump. A subsequent crash can replace it and some games own these cells. Verify the magic, freshness, vector and frame against the actual TOS. See [Atari BIOS error handling, pp. 40–41](https://info-coach.fr/atari/documents/_mydoc/Hitchhikers-Guide-V1.1.pdf#page=40).

```bash
python3 "$S/scripts/decode.py" tos "$run/lowmem.bin"
```

For a 68000 ordinary exception read SR and PC at frame offsets 0 and 2. For vectors 2/3 inspect special status word, access address, instruction register, SR and PC at offsets 0, 2, 6, 8 and 10. Retain all high bytes and also map bus addresses through $FFFFFF. A stacked PC can be ahead of the offending instruction. Check nearby instructions, IR, access direction, alignment and effective address, including postincrement. Subtract the actual relocated TEXT base, check segment bounds, then match the exact build's listing and symbols. Include overlays, unpacked or self-modifying code where relevant. Check both ends of every transfer including alignment padding, decoder lookahead and staging space against physical RAM and allocated regions.

## Reproduce with a visible crash record

When authorized to instrument, use [crash.s](crash.s) as an include in a disposable, writable, relocated 68000 build. It halts on the first intercepted exception and draws three bands of bits. This is a template, not a bootable program. It assumes ST-low, working video, a readable supervisor stack, and no competing display DMA writes. A double bus fault may prevent entry.

1. Link outside normal fall-through. Ensure the loader relocates **all** absolute label references, especially if the game normally imports a flat patch. Reserve a private 256-byte-aligned 32,000-byte ST-RAM screen, write its address into `st_screen` and the runtime TEXT base into `st_text`. Remove the three indicated STE register writes on ST. Verify no overlap with game, stack, DMA or HAGA memory.
2. In supervisor mode after game vector setup, save prior vectors, briefly mask interrupts, install relocated addresses of `st_bus`, `st_addr`, `st_ill`, `st_linef` at $08, $0C, $10, $2C respectively, then restore SR. Hook only unexpected exceptions, respecting intentional probes and game handlers. Restore old vectors before normal exit or unloading. The fault path consumes the frame and never returns.
3. First verify with a deliberate illegal instruction in a scratch Hatari run. Confirm vector 4 and known PC. Remove the trigger, reproduce and capture a raw PNG. Locate the top-left active pixel excluding borders. Each band has 320 monochrome pixels repeated on eight lines, MSB first. Use actual x and y. For an exactly pixel-doubled Hatari screenshot add `--scale 2` and specify the origin in screenshot pixels.

```bash
python3 "$S/scripts/decode.py" screen "$run/fault.png" --xy 28 20
```

Record offsets in bytes are signature ST1 at 0, vector at 3, entry SSP at 4, D0–D7/A0–A6 at 8, raw frame at 68 padded to 16 bytes, USP at 84 and TEXT at 88. Extra space starts at 92. For hangs, use that space for last phase, frame counts, wait reason, buffer pointers and disk or mixer indices. Mirror progress to a visible strip during normal execution. A hang may never raise an exception. Avoid OS calls or unsafe device reads in a handler. Reserve memory carefully and compare with the uninstrumented build because placement and timing may shift.

## Legacy Flood diagnostic

For the earlier Flood diagnostic only, offsets 0 and 4 were the original init pointer and a saved stack pointer. No vector was encoded. Inspect words first, then test a frame hypothesis with `--vector 2` or `--vector 3`. Both have the same layout.

```bash
python3 "$S/scripts/decode.py" flood games/4-released/flood/work/dumps/mister/20261219_102050-d4.png --xy 28 20 --vector 2
```

This local fixture may be absent on another machine. The anchor $233E8 minus init offset $85D2 gives TEXT $1AE16. D2=$458F, A0=$FF400001, A3=$FF3F8000. The long-frame interpretation yields access $FF400000, IR $1018 and stacked PC $1D418. The bus address $400000 is the first byte past 4 MiB. Compare the nearby MOVE.B (A0)+,D0 instructions and the packed stream placement. Never infer the exact vector from these pixels alone.
