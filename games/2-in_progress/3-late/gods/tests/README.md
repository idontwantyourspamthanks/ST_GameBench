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

Both debugger tracepoints log $430 at the consumption event. Waiting until the end and reading $430 would lose the earlier pickup. The score is also unsuitable because a falling crystal can be picked up separately. The ordinary and weapon pickups do not fill a carrying slot.

The local run folder printed by `./gb status gods` contains `out/route.jsonl`, `out/hatari.log`, and five named PNGs. Compare `before.png` with `after.png` for the scrolling check. The two held samples must also match their respective opening captures. In `wrapped.png` the first slot must match the former fourth slot, with the other three matching unselected slots. These checks sample specific frames and cannot exclude all intermittent flicker.

Run the negative controls without game data using `python3 -m unittest discover -s games/2-in_progress/3-late/gods/tests`. The shared controls are exercised by `python3 -m unittest discover -s tests`.

## Treasure key and upper gallery

The `treasure-key` and `treasure-key-4mb` checks run [progression.py](progression.py) and [gallery.py](gallery.py) from separate STE cold boots. Run `./gb autopilot gods` from the repository root and generate the evidence page with `python3 tools/route_report.py gods`. The debugger only reads game state. All travel, combat and inventory actions use normal controls.

1. Reach the lower corridor and turn the first lever with Up and Fire. Check the type word at offset 4 of the lever record ($1af8a) for 25 and both spike records ($1b072 and $1b07a) for $ffff.
2. Climb the second ladder and cross to the western checkpoint. The approach allows up to five attempts, including retries after a natural respawn. Inspect the lives counter at $3a2 and health at $394 in the trace. Turn the second lever ($1afd2) and verify the third spike ($1b0aa) is disabled.
3. Start with empty slots at (32,704). Hold Down and tap Fire to collect treasure key $13 in slot four. Tap Fire again to select empty slot zero before releasing Down. Releasing Down with the key selected drops it.
4. Require the key after closing, walking away, scrolling, reopening and closing again. Compare the four slots with the same selection before and after travel. Each capture has a second sample because the display can lag the panel state. Slot four must differ from the two unselected empty slots.
5. Jump east, climb ladder three and verify the hero stands at Y 608 with the key and the patch still active.

The treasure key differs from the gold world key ($14). The next route continues from this point in the same emulator session.

## First world exit

The `world-key` and `world-key-4mb` checks replay the full treasure-key route from independent cold boots, then call [finish_world](world.py). No snapshots are required. Use `./gb autopilot gods` for outstanding checks, or `./gb test gods` to replay everything.

* Fight the gallery wave. If it costs a life, require a natural respawn at (160,784) with the treasure key. Repeat the ascent once. A death during the third ladder climb also permits one retry from that same checkpoint with the treasure key. The test permits deaths.
* Leave the outer levers alone. Turn the middle lever ($1af62) and verify both spike records ($1b062 and $1b06a) are disabled. Climb the west ladder and release the diagonal jump early to avoid catching the ladder above the treasure room.
* Turn the treasure lock ($1b01a). Require empty slots, enter the room and pick up $14 in the first slot. Select the second slot before releasing Down. Check the icon and verify $14 survives the climb back to the exit.
* Turn the exit lever ($1afe2) and require empty hands. Walk right to (304,416). The reviewed RGB digest covers only the WORLD ONE COMPLETED heading at (240,86) with size 360×88 in the 2× screenshot. The search permits horizontal shifts of up to 24 screenshot pixels in steps of two. Two captures differed by four pixels in position and matched exactly after translation. The bonus varies. The mode word at $4fa can remain zero on the tally screen.
* Require live movement beyond the exit to X 336–352 at Y 416 and the GDPO marker. Inspect the completion and world-two frames in the route report. This covers the first world of level one. The remaining worlds and boss still need separate routes.

## World Two trapdoor

`trapdoor` and `trapdoor-4mb` each start from a fresh ACSI boot and play through World One before calling [world_two.explore](world_two.py). The runner needs no model, prompt or recorded snapshot. It uses the shared [checkpoint helper](../../../../../tools/checkpoints.py) to retry the balcony once, including the fight on the lower ledge, if the hero returns to (320,416) with one fewer life and empty hands.

1. Climb the ladder at X 352, jump west and clear the balcony. Drop to the lower ledge and approach the silver key near X 60.
2. Check that the inventory starts empty. Hold Down and press Fire to pick up $7f in the second slot. Select the third slot, verify the silver icon against both empty slots, then close and check the stored ID.
3. Run under the arch and turn to fire at the wave approaching from behind. On a confirmed respawn with the silver key, climb the balcony ladder again and jump east. Climb the step, cross the lower corridor and jump over the spike from X 636.
4. Verify the key at the east lever ($1afc2). Up and Fire can turn the lever even without a key. Require key consumption and a live landing below the trapdoor at (768,448). The next ladder is at X 800.

## Stores and World Two exit

The `stores` and `stores-4mb` checks continue from the trapdoor in the same cold boot. [stores.py](stores.py) uses the shared waypoint, checkpoint and visual comparison helpers. No saved games, model calls or memory writes are required. Rebuild the local evidence page with `python3 tools/route_report.py gods`.

1. Descend at X 800 and fight the guards. Jump over the shaft to turn the east lever ($1af82), jump back and turn the west lever ($1afda). Walk into the teleporter and collect the vase ($4c) from the alcove.
2. Return through the teleporter, drop down the shaft and pick up the room key ($80). Require both items after closing the inventory. Descend the ladder past the statues and fight the guard at the foot.
3. Turn the room lock ($1b03a) and require that only the vase remains. Enter the stores, turn the lever ($1b002) and walk to the far wall. The vase leaves the inventory as the player crosses the room. Check for empty hands before collecting the World Key ($14). If the other pot ($63) is picked up first, stow it and collect the key in the next slot.
4. Jump back to the doorway and verify the World Key outside. On the last life, wait at the step until the game clock ($f8c) passes the 240-second Help Bonus threshold. Jump over the last ambush. Allow one retry after a natural respawn at (1056,624) with the key. The player can collect a spare life during the jump.
5. Require the key at the exit lever ($1afaa), consumption of only the key afterwards, an exact match for the WORLD TWO COMPLETED heading and live movement right to X 1440–1456 at Y 944 with GDPO intact. The shop and the rest of World Three are separate goals.
