# MAME ROM Inventory (`alt/mame/ddragon.zip`)

Fetched from `ryan@192.168.68.53:/mnt/bigdrive/Content/tmp/ST/ddragon.zip` (`2,185 KB`, git-ignored under `alt/`; earlier `doubledr.zip` Neo Geo dump removed).

This is the **merged MAME ROM set for the 1987 Technos Japan *Double Dragon* arcade beat-'em-up** (`ddragon` parent + clones `ddragonu`, `ddragonj`, `ddragona`, `ddragon6809*`, `ddragonbl*`, `ddragonm`).

## Parent `ddragon` ROMs (root of `ddragon.zip`)

| Files | Size | Likely Role (Technos `ddragon.cpp` hardware) |
|---|---:|---|
| `21a-3.24`, `21j-1.26`, `21j-2-3.25`, `21j-4.23` | 4 × 32 KB | Main / Sub HD6309 program ROMs (incl. sound/YM2151 driver in `21j-0-1` / `21j-5`) |
| `21j-0-1`, `21j-5` | 2 × 32 KB | Audio CPU (HD63701 / 6309) / **MSM5205 ADPCM** / **YM2151** sound data |
| `21jm-0.ic55` | 16 KB | MCU ROM (Sub-CPU protection/comms) |
| `21j-6` .. `21j-j` | 14 × 64 KB (896 KB) | Foreground chars, background tiles & 16×16/16×32 4bpp sprite ROMs |
| `21j-k-0.101` (256 B), `21j-l-0.16` (512 B) | 768 B | Color / priority PROMs |

*(Full merged zip has 118 files, `4,478,491` bytes unpacked.)*
