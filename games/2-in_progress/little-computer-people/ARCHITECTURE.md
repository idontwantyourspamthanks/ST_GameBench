# Little Computer People — Reverse-Engineering & Architecture Notes

- **Binary**: `LCP.PRG` (`123,352` bytes; DRI/Alcyon C relocatable PRG: `text=$196dc`, `data=$2fe4`, `bss=$2dc3a`).
- **RAM Relocation**: In 1 MB STE Hatari triage (`TRIAGE.md`), `TEXT` loads at `$012576` (`RAM = PRG_OFFSET + $012576`). All addresses below are **PRG-relative** (`0x00000` = start of `TEXT`).

## 1. Timing & `Super()` Hotspot
- **`sub_15138`** (`RAM $0276ae`): Called in a tight loop by `sub_158e4` (`RAM $027e5a`, frame/delay wait) and main loop.
  - Calls GEMDOS `Super(0)` / `Super(old_ssp)` via `jsr $11a.l` on *every* poll just to read `_hz_200` (`$4bc.w`) and `_vbclock` (`$462.l`).
  - Checks `(uint16_t)(_hz_200 - $401b4) >= 0x19` (25 ticks = 8 Hz logic tick) and `_vbclock != $4a2f6 && _vbclock != $4a2f6 + 1`.
  - **Fix**: Install a tiny VBL/Timer-C mirror (or `Supexec`-installed VBL deferred routine) that writes `$4bc.w` and `$462.l` to two user-readable BSS words, eliminating ~60% of total CPU + ROM cycles.
- **`sub_412c`**: 8 Hz character/house logic tick called from `sub_15138`.

## 2. Graphics & 8-Slot Sprite Compositor
- **Palette**: `$19b44` (`16` Atari ST 9-bit RGB words).
- **`sub_52ca(src, dst, 0x3e80)`**: `.SCN` nibble-dictionary decompressor (15-word dict at `$1c6ce`, `0xf` = 4-nibble literal).
- **`sub_524a` / `sub_528a`**: Load `OBJECTS` (`56` entries -> `$446f6`) and `SPRITES` (`50` entries -> `$34770`).
- **`sub_6428`**: Load `BODY.LCP` (`98` frames -> `$2f8b0`) and `PE?.LCP` (`66` frames -> `$3d2da`).
- **`sub_167b0`**: Pre-computes transparency masks for `BODY.LCP` (`$2d23c`) and `PE?.LCP` (`$3b9d2`).
- **`sub_154bc`** (`RAM $027a32`): Frame compositor:
  - Copies clean `HOUSE.SCN` background (`$17310`, `1000 * 32` bytes).
  - Loops over **8 sprite slots** (`0..7`), checking dirty flags at `$19b86[i]`:
    - Slot `3` (`$19b8c`): LCP Body (`sub_16244`, shifted buffer `$2cd82`, X=`$44134.w`, Y=`$44136.w`, frame=`$40080.w`).
    - Slot `4` (`$19b8e`): LCP Head (`sub_16690`, shifted buffer `$2ca76`).
  - Calls `sub_1605c(i)` to draw each active slot.
  - **2nd LCP hook**: Use unused slots or expand the compositor loop (`8 -> 10` slots) for Person #2's Body + Head, with separate shifted buffers and state block.

## 3. Parser & Mini-Game Dispatcher
- **`sub_171ae(char *word)`**: Scans NULL-terminated vocabulary pointer table at `$1bb74` (`PLEASE`, `PIANO`, etc.), returns token ID or `-1`.
- **`sub_1721c()`**: Tokenizes input line into up to `10` token IDs in `$2f6f8[0..9]` (`$2ca74` = count).
- **`0x11970..0x11bc0`**: Mini-game menu (`1. Anagrams  2. War  3. Poker  4. Blackjack  5. Word Puzzles`), checks keys `'1'..'5'` (`$31..$35`) and dispatches to the card-table games.
