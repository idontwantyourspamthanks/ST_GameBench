# Castle Master (M3) — Technical Notes

## Original Disk Images & MD5s (`originals/`, untouched)
- `Castle Master (1990)(Domark)(M3).st` — **368,640 B**, MD5 `d437249201bd701d6909add0b38d3642` (**chosen base**: clean multilingual FAT12 original, single-sided `720 × 512`, `9 spt`, `1 head`)
- `Castle Master (1990)(Domark)(M3)[cr Empire].st` — 819,200 B, MD5 `bb9051e51de5c5d2c30d958765fb1e8e` (non-FAT / corrupt BPB)
- `Castle Master (1990)(Domark)[cr Replicants].st` — 839,680 B, MD5 `97c9ca1b3e99305c8d3212e11ad5edcb` (compilation disk with Kid Gloves + Castle Master, JEK-packed)
- `Castle Master II - The Crypt (1990)(New Dimensions).st` — 368,640 B, MD5 `11c461d7c1fd116a8e84c76942c74a22` (sequel)

## Unpacking (`tools/extract_original.py`)
`Castle Master (1990)(Domark)(M3).st` contains 6 root files: `I.PRG` (562 B), `J.PRG` (58,514 B), `M.PRG` (266,234 B), `W` (30,168 B), `CMASTER.DSK` (0 B), `DAZ.POS` (0 B).
Both `J.PRG` and `M.PRG` use Incentive Software's Huffman + RLE packer:
- Depacked `J.PRG`: **113,376 B** (`T=112,724 D=0 B=32,974 S=0`, 192 relocs, NUL-terminated).
- Depacked `M.PRG`: **413,196 B** (`T=408,412 D=0 B=0 S=0`, 3,496 relocs, NUL-terminated).
- **No copy protection** hit on hard-disk boot (`C:\I.PRG`); boots cleanly on 1 MB STE TOS 1.62 straight through `J.PRG` → portcullis intro → `WILDERNESS`.

## Runtime Memory Map (1 MB STE TOS 1.62)
- `text_base`: **`$012886`** (BSS ends at `TEXT+$63b5c` = `$0763e2`)
- Physical screen (`TEXT+$001a0`, `$001a4`): **`$076400`** (allocated right after `M.PRG` BSS, 256-byte aligned)
- Offscreen backbuffer (`TEXT+$001a8`, `$001ac`): **`$05cbce`** (`TEXT+$4a348`, 32 KB inside `M.PRG`)
- Interrupt vectors:
  - `$70` VBL (portcullis intro): `TEXT+$10ddc` (`$023662`)
  - `$70` VBL (gameplay): `TEXT+$01022` (`$0138a8`)
  - `$118` IKBD: `TEXT+$26362` (`$038be8`)
  - `$120` Timer B (HUD split-screen raster): `TEXT+$032be` (`$015b44`) — always valid in both intro & gameplay (`text_base = peekl($120) - $32be`)
  - `$134` Timer A (intro/death 4-ch YM music): `TEXT+$0c42e` (`$01ecb4`)
  - `$134` Timer A (gameplay SFX): `TEXT+$029fe` (`$015284`)
- `trap #9` (`TEXT+$00056`): `bchg.b #5,(a7); rte` supervisor-mode toggle.
- Key gameplay variables (relative to `text_base`):
  - `TEXT+$26b80` (word): player X (changes `-722` / `-1900` on `Down`)
  - `TEXT+$26b84` (word): player Z (changes `+874` / `+2300` on `Down`)
  - `TEXT+$26b8a` (word): step / head-bob phase
  - `TEXT+$26bba` (word): camera pitch (`0..71`)
  - `TEXT+$26bbc` (word): camera yaw (`0..71`, 5°/step)
  - `TEXT+$26bcc` (word): VBL frame counter (increments +1/VBL)
  - `TEXT+$26c2a` (word) / `TEXT+$26c2c` (long): active area object count / variable-stride object list ptr
  - `TEXT+$26c60` (word) vs `TEXT+$00f54` (word): target vs current HUD spirit-level bubble position
  - `TEXT+$27144` (word): visible polygon count for Z-sort (`$29b1c`)

## Static Hardware Scan (`tools/hwscan.py` → `work/hwscan_m.txt`)
- `J.PRG`: **0 criticals**, 2 warnings (`$70` VBL vector write/restore).
- `M.PRG`: **1 critical**, 156 total accesses/vector writes:
  - **CRITICAL `YM_MIRROR` at `TEXT+$0c496`**: `movep.l d0, $0(a0)` (`a0=$ffff8800`) inside the 4-channel YM sample player — will **bus error on Falcon 030**. Fix by splitting into two `movep.w` stores.
  - 33 `MFP_IRQ`, 21 `MFP_TIMER`, 13 `VECTOR` (`$60`, `$70`, `$118`, `$120`, `$134`).
  - `VIDEO_COUNTER` (`$ff8209`) at `TEXT+$032da` inside Timer B raster split.
  - Self-modifying code in Timer A SFX player: `TEXT+$02978: move.l a0, $2a62.l` patches loop start inside `TEXT+$02a60: move.l #$12345678, $2888.l`.
  - `$26c2c` object list pointer is written at `$2d160` (area load) and adjusted at `$2e872`, `$2eb30`, `$2ec6a`.

## Harness Notes
- Hatari debugger `m` command takes `m $start-$end` (or decimal byte count); `$` on the length arg returns `Invalid count 0!`. Fixed in `tools/cm_harness.py`.
