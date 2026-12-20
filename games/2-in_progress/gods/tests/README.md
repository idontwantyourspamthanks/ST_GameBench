# Gods pilot regression

Run `./gb test gods` from the repository root. The test uses the existing Gods harness and a clean build. The installed development build is left alone.

## STE loader returns to the desktop

**Reproduction.** Cold boot the pre-fix game from an ACSI image under STE TOS 1.62. Advance through the Gamex screen. On both 1 MB and 4 MB configurations the game returned to GEM. The failure also reproduced with the host GEMDOS drive disabled.

**Evidence.** In the 4 MB trace, the GEMDOS read into $a2200 at PC $23022 was followed by a bus error at PC $c8 and Pterm(-1). A trace breakpoint before the trap at $23020 showed the code immediately after it had changed. The assembled bytes beginning at text offset $820e included the displacement 000c for LEA 12(a7),a7 and the file close sequence. In memory the bytes at $23024 instead began 00 00 00 02 f2 00 00 03 70 00 00 07 80 00. The writer was not traced.

**Fix.** Leave padding through text offset $824f and use word branches to reach the relocated file reader. The builder asserts that the region stays clear. The original game files are unchanged.

**Control.** Running the same player test with the previous 4 MB build failed on Pterm(-1). With the relocated reader the 1 MB and 4 MB checks both reached GDPO at $84004 and moved right and left using the joystick. The X coordinate at $35e is documented in patches/ste_gameplay.s. Exact distances vary with input timing.

These checks don't validate other machines, disk formats, level completion or frame pacing.

## Inventory and pickups

Run `./gb autopilot gods` for outstanding work or `./gb test gods` for fresh runs. The `inventory` and `inventory-4mb` checks run from independent ACSI cold boots on TOS 1.62. The player walks clear of the entrance, crouches and taps Fire to open the inventory, closes it and walks right to the wall. The second inventory check also cycles selection and closes the panel. No game memory is written by the test.

The route uses the following observations from the game and its patches.

| Observation | Evidence |
|---|---|
| First corridor | Hero X/Y at $35e/$360 starts at (64,944). The right wall stops X at 288. Camera X at $4d6 must advance at least 100 pixels. See patches/ste_gameplay.s. |
| Fully visible inventory | The route samples $43e equal to 12 while $4fa is zero. The renderer uses four 24×24 rectangles starting at (96,159) with a pitch of 32 pixels. See patches/ste_scroll.s. |
| Slot contents and selection | The drawing code at $56fc reads four words at $48a through $490. All are $ffff for this corridor. The selection at $44a starts at 3 and moves to 0 after another Fire press. |
| Ordinary pickup | $4a14 writes an object ID to $430. The path at $4a4a clears the consumed object. The question mark in this corridor gives ID $45 (69). |
| Weapon pickup | The separate path at $4bc2 clears the weapon object, subtracts $c0 from its ID and stores the result at $430. At $4bd4 the first weapon has ID 0. |

Both debugger tracepoints log $430 at the consumption event. Waiting until the end and reading $430 would lose the earlier pickup. The score is also unsuitable because a falling crystal can be picked up separately. The ordinary and weapon pickups do not fill a carrying slot. A retained key or other carried object needs its own route.

The local run folder printed by `./gb status gods` contains `out/route.jsonl`, `out/hatari.log`, and five named PNGs. Compare `before.png` with `after.png` for the scrolling check. The two held samples must also match their respective opening captures. In `wrapped.png` the first slot must match the former fourth slot, with the other three matching unselected slots. These checks sample specific frames and cannot exclude all intermittent flicker.

Run the negative controls without game data using `python3 -m unittest discover -s games/2-in_progress/gods/tests`. The shared controls are exercised by `python3 -m unittest discover -s tests`.
