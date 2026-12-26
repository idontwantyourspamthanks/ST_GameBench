# Fire and Ice — Amiga Resource Inventory & Extraction Pipeline

Fetched from `ryan@192.168.68.53:/mnt/bigdrive/Content/tmp/ST/Fire and Ice (Graftgold + Renegade).zip` into git-ignored `alt/amiga/` (never committed, never modified).

| File | Bytes | MD5 | Format |
|---|---:|---|---|
| `Fire and Ice (Graftgold + Renegade) A.adf` | `901,120` | `5f747ef1e47f3fa5520e9d4cafae92ab` | Custom K2/FAT16-like disk (`fat_sec=439, root_sec=442`) with PP20-packed files + raw resident Paula player (`0x334a4..0x33fe6`) & `TE01` map bank (`0x3258c..0x334a4`) |
| `Fire and Ice (Graftgold + Renegade) B.adf` | `901,120` | `0d1e757680d235d36872c5dacff51c24` | Custom K2/FAT16-like disk (`fat_sec=2, root_sec=6`) containing PP20-packed world banks `/C/0.BIN..7.BIN` |

---

## Extraction Pipeline (`tools/amiga_assets.py`)

`tools/fipatch.py` invokes `tools/amiga_assets.py` read-only during every build to unpack PowerPacker (`PP20`) assets directly from `alt/amiga/` into `build/game/FILES/`:

### 1. Relocated Amiga Jason Page Paula Player — `FILES/FIAU`
- Source: Disk A raw bytes `0x334a4..0x33fe6` (`AM_BASE = $029aa4`), relocated by `+$07855c` to ST RAM **`$0cc100`** (`2,882 B`).
- Hardware Paula calls are patched to jump into `fi_ste.s` Virtual Paula stubs (`JT_VPAULA_SILENCE`, `JT_VPAULA_UPDATE`, `JT_VPAULA_START`, `JT_VPAULA_STOP`), verified via Capstone disassembly.
- Entry points: `AM_TICK (+$00e2)`, `AM_INIT_MOD (+$0100)`, `AM_START_SONG (+$01b6)`, `AM_STOP_ALL (+$02ae)`, `AM_SET_FADE (+$030e)`, `AM_SFX_4CH (+$033a)`, `AM_SFX_1CH (+$036a)`.

### 2. Per-World Amiga Audio + Copper Banks — `FILES/FA0..FA7` & `FILES/FAT` (`325,636 B` total)
Packed with a 28-byte big-endian `FIAU` header (`>4sIIIIHHHH`: magic, `samp_off`, `song_off`, `sky_off`, `ocn_off`, `sky_len_w`, `ocn_len_w`, `num_songs`, `flags`). Sample chunk lengths (`offs[8]`) are asserted equal to the 32-entry song sample-length table sum (`sum(longs) == len(samples)`). `offs[4]` and `offs[5]` carry the Amiga 12-bit copper sky/ocean tables (with `FA0` setting `flags=1` for Title `TI01` 80-band copper bars).

| File | Bytes | Source | ST RAM Window | Role |
|---|---:|---|---|---|
| `FILES/FA0` | `116,130` | Disk B `/C/0.BIN` | `$043400..$06b746` | Title (`TI01`) audio + copper bars (`flags=1`) |
| `FILES/FA1` | `24,296` | Disk B `/C/1.BIN` | `$0ccd00..$0d4bff` | World 1 (`SN01`) samples + song + sky/ocean |
| `FILES/FA2` | `26,128` | Disk B `/C/2.BIN` | `$0ccd00..$0d4bff` | World 2 (`CA01`) samples + song + sky/ocean |
| `FILES/FA3` | `25,786` | Disk B `/C/3.BIN` | `$0ccd00..$0d4bff` | World 3 samples + song + sky/ocean |
| `FILES/FA4` | `30,784` | Disk B `/C/4.BIN` | `$0ccd00..$0d4bff` | World 4 samples + song + sky/ocean *(largest world bank)* |
| `FILES/FA5` | `26,828` | Disk B `/C/5.BIN` | `$0ccd00..$0d4bff` | World 5 samples + song + sky/ocean |
| `FILES/FA6` | `25,396` | Disk B `/C/6.BIN` | `$0ccd00..$0d4bff` | World 6 samples + song + sky/ocean |
| `FILES/FA7` | `29,354` | Disk B `/C/7.BIN` | `$0ccd00..$0d4bff` | World 7 samples + song + sky/ocean |
| `FILES/FAT` | `20,934` | Disk A `0x3258c..0x334a4` (`TE01`) + W1 samples | `$0ccd00..$0d4bff` | World Map (`TE01`) song paired with W1 sample bank |

### 3. Cool Coyote Splash Screen — `FILES/FI0` (`32,128 B`)
- Source: Disk A `/I/COYOTE.NAM` (`32,128 B`), converted from Amiga line-interleaved 4-plane to Atari ST word-interleaved 4-plane NEO format.
- Palette: `pal[0] = $000`, `pal[1..15] = (am12 >> 1) & 0x0777` so stock `FIRA1 $006766` (`lsl.w (a1)+`) reconstructs exact 12-bit Amiga RGB on STE and clean 9-bit RGB on STfm.
