# Austerlitz — Usability Suite (v4)

Implemented all four usability features in `patches/austerlitz_ui.s` (included in `patches/austerlitz_fast.s`, wired into `tools/austerlitz_patch.py`, 24 sites patched, payload = 13,458 bytes, `--no-ui` opt-out supported).

## 1. Architecture & Integration

- **AES `evnt_multi` Hook (`hook_3ce4e` at `0x03ce4e` / `PRG+0x2a8d8`):**
  - Intercepts the human command loop (`sub_03ce00`) without altering the simulation or parser.
  - Draws a 1-line **Hotkey Hint Bar** at `y = 192..199`: `F1:Help  F2:Map  F3:OOB  F4:Order  F5/F6:Turn  Click:ID`.
  - Injects synthesized English commands one character per `evnt_multi` call (`cmd_inject_buf`, `MU_KEYBD` into `-$2(a6)`) directly into the native `Order:` editor and parser.
- **Zero-Redraw Screen Save/Restore (`ui_save_bss`):**
  - Reserves 32,000 bytes in `$601a` `BSS` (`bss_len = 64256` total for terrain cache + UI save buffer, 0 extra bytes on disk).
  - Every modal overlay saves `real_scr_base` on open and restores it in ~1 VBL on close without re-running the 3D renderer.
- **Embedded 4×6 Bitmap Font (`font_4x6`):**
  - Renders crisp 64-col text directly in ST Low 4-plane video RAM using Austerlitz's live 16-color palette (`hw 0=0xeee` white, `hw 13=0xee0` yellow, `hw 9=0x0ee` cyan, `hw 2=0x0d0` green, `hw 1=0xe00` red, `hw 15=0x000` black).

## 2. Features Implemented & Verified

1. **Click-to-Identify on the 3D Battlefield (`hook_362f6` + `ui_try_click_unit`):**
   - During Pass 2 (`sub_0361cc` at `0x0362f6`), records up to 128 visible unit bounding boxes (`hit_tbl`: `x0, y0, x1, y1, unit_id, cell_x, cell_y`) — 49 units recorded on the initial 7 am view.
   - Left-clicking any unit on the 3D viewport opens a top **Unit Inspector Banner** showing the commander's name (resolved from `ZLEX.TAB` at `$6c28e`) with quick actions: `[I] Insert`, `[L] Look From`, `[O] Order`, `[Esc] Close`.
2. **Toggleable 2D Tactical Map Overlay (`F2` / `Tab` → `ui_show_map`):**
   - Renders the full `80×130` battlefield grid (`$4517c`, `byte 1 & 0xf`) at 2×2 px/cell in ~2 VBLs, color-coded by terrain, with live French (cyan) and Allied (red) unit markers (`$59bf4`) and a white camera crosshair (`$64a50`).
   - Arrow keys move the map cursor; the footer live-displays the nearest landmark (`ZLEX.TAB` classes `23`/`25`). Press `L` to `LOOK FROM <Landmark>`, `O` to open the Order Builder, or `Esc`/`F2`/`Tab` to close.
3. **Live Order of Battle Roster (`F3` → `ui_show_oob`):**
   - Scrollable roster of all French (`40`) and Allied (`54`) commanders from `$59bf4` + `$6c28e`, showing `Name`, `Arm` (`INF`/`CAV`/`ART`), and `Rank` (`HQ`/`CORPS`/`DIV`).
   - `S` toggles French/Allied army; `I` inserts the commander's name into `Order:`, `L` runs `LOOK FROM <Name>`, `O` opens the Order Builder pre-selected with that commander.
4. **Guided Order Builder (`F4` → `ui_show_order_builder`) + Reference Card (`F1`/`Help`) + Arrow Camera Turn:**
   - **4-Step Wizard:** Select Commander → Select Action (`attack`, `defend`, `move to`, `shell`, `support`, `retreat to`, `go into reserve`, `change strategy to attack/defend`, `LOOK FROM`) → Select Target Landmark (all 55 places from `ZLEX.TAB`) → Confirm & Send (auto-types e.g. `Napoleon attack Augezd.` into `Order:`).
   - **`F1` / `Help`:** Modal Command & Syntax Reference Card listing all hotkeys, order verbs, example sentences, queries (`LOOK FROM`, `WHERE`, `WHO`, `REPORTS`, `POINTS`), and system commands (`PAUSE`, `SAVE`, `QUIT`).
   - **`F5` / `F6` Keys:** Directly rotates the 3D battlefield camera 90° left/right across the 4 cardinal directions (`0=N, 2=E, 4=S, 6=W` in `$64a58`) by calling `sub_036a42(vx, vy, dir)` while saving/restoring the `Order:` box (`y=146..199`), leaving `Left`/`Right` arrows free for native `Order:` cursor editing and never injecting text.

## 3. Verification Screenshots (1 MB STE, TOS 1.62)

- Hint bar: `work/shots/ui_hintbar.png`
- `F6` 90° camera rotation (preserving `Order:SOULT` + cursor): `work/shots/ui_f6_rotate.png`
- `F1` Help Card: `work/shots/ui_help.png`
- `F2` 2D Tactical Map: `work/shots/ui_map.png`
- `F3` Live OOB Roster: `work/shots/ui_oob.png`
- 3D Click-to-Identify Banner: `work/shots/ui_click.png`
- `F4` Guided Order Builder: `work/shots/ui_order.png`
- Injected Order (`Order:Napoleon attack Augezd.`): `work/shots/ui_order_sent.png`
- `LOOK FROM DISABLED` modal (when setup "other than from your own eyes" is `N`): `work/shots/ui_look_disabled.png`
- `LOOK E FROM Girschkowitz.` executed after clearing `GARBAGE`: `work/shots/ui_look_enabled.png`

## 4. Machine Gates & v4.1 / v4.2 / v4.3 Fixes

- **1 MB STE (TOS 1.62):** Passed (`task-1296` + v4.1 `task-1845` + v4.2 `task-1907`/`task-1948` + v4.3 `task-2016`), zero Bus Errors / Illegal Instructions:
  - v4.1: `Left`/`Right` cursor editing, `F5`/`F6` cardinal 3D rotation, `Return` order submission, `F4` Order Builder single-submit, `Esc` turn-end.
  - v4.2: `LOOK FROM DISABLED` modal when `$5241a[side] == 0`, `LOOK E FROM <place/gen>` syntax fix when enabled, `ui_clear_order_line` before pasting full commands.
  - v4.3: VDI mouse cursor hide/show wrappers (`ui_mouse_hide` / `ui_mouse_show` via `ORIG_MOUSE_HIDE_OFF = $2b230` and `ORIG_MOUSE_SHOW_OFF = $2b21a`) around `ui_save_screen`, `ui_restore_screen`, `ui_clear_order_line`, the hint bar draw, and `F5`/`F6` rotation so VBL mouse save-under never stamps stale 32×16 rectangles onto popups or the 3D view.
  - v4.4 (`task-2062`): Fixed `ui_show_oob` stack offset (`2(sp)` instead of `4(sp)` after `movem.l d3-d4, -(sp)`) so selected rows show their real commander/arm/rank instead of Napoleon/`INF HQ`, and wired `Return` to open Order Builder; kept the VDI mouse cursor live on the `F2` 2D Map (`evnt_multi` `MU_KEYBD|MU_BUTTON|MU_TIMER`), added a reversible 7×7 XOR crosshair that tracks both mouse movement and arrow keys, and wired left-click on the map to `LOOK E FROM <nearest place>`.
- **1 MB plain ST (TOS 1.04):** `work/shots/ui_st_help.png`.
- **4 MB STE (TOS 1.62):** `work/shots/ui_4mb_help.png`.
