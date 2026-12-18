---
name: st-midi-multiplayer
description: Atari ST 2-4P MIDI Ring multiplayer implementation and testing (6850 MIDI ACIA $fffffc04/$fffffc06, shared MFP GPIP4 $118 ISR with 68030 frame safety, ring packet framing & forwarding, zero-config host-discovery lobby, host-authoritative state + rolling self-heal, flicker-free double-buffered chat UI + IKBD key FIFO, and multi-instance Hatari FIFO testing). Use whenever adding, debugging, or testing MIDI multiplayer on Atari ST/STE/Mega STE/Falcon games.
---

# Atari ST MIDI Ring Multiplayer (2–4+ Players)

This skill captures the architecture, hardware pitfalls, UI patterns, and automated multi-instance Hatari testing proven in **Mega Lo Mania Enhanced** (`games/2-in_progress/mega-lo-mania/`).

Reference implementations:
- Hardware MIDI ring, lobby, host-authoritative sync: `games/2-in_progress/mega-lo-mania/src/mlm_res.s`
- Flicker-free chat UI & IKBD FIFO: `games/2-in_progress/mega-lo-mania/src/mlm_chat.s`
- Interactive runners: `tools/run_2p.sh`, `tools/run_4p.sh`
- Full 2P/3P/4P automated suite: `tools/test_mp_midi.py`

---

## 1. Hardware Layer: 6850 MIDI ACIA & Shared MFP GPIP4 (`$118`) ISR

Atari ST/STE/Mega STE/Falcon all expose the 6850 MIDI ACIA at `$fffffc04` (control/status) and `$fffffc06` (data) at a fixed **31,250 baud** (3,125 B/s):

```asm
midi_init:
        move.b  #$03,$fffffc04.w        ; master reset
        move.b  #$95,$fffffc04.w        ; /16 (31250 baud), 8N1, RX IRQ enabled
.md_dr: btst    #0,$fffffc04.w          ; drain stale RX bytes
        beq.s   .md_ok
        move.b  $fffffc06.w,d0
        bra.s   .md_dr
.md_ok: ; reset ring indices / RX parser state, then install $0118.w
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        move.l  $0118.w,NET_OLD_V118.l
        lea     midi_rx_isr(pc),a0
        move.l  a0,$0118.w
        move.w  (a7)+,sr
        rts

midi_tx_byte:
.mt_w:  btst    #1,$fffffc04.w          ; TDRE ready?
        beq.s   .mt_w
        move.b  d0,$fffffc06.w
        rts
```

### Critical Trap: Wired-OR MFP GPIP4 IRQ Wedge

Both the **MIDI ACIA** (`$fffffc04`) and the **IKBD ACIA** (`$fffffc00`) share the **active-low wired-OR GPIP4 line** on the MFP (`$fffffa01`, bit 4, vector `$118`, ISRB bit 6 at `$fffffa11`).

- If you service MIDI once and execute `rte` while IKBD (or another MIDI byte) is still pulling GPIP4 low, GPIP4 never sees a rising edge — **silently wedging both mouse/keyboard and MIDI forever**.
- On **68010+/68030 (TT/Falcon, `_longframe` at `$059e.w != 0`)**, `rte` expects an **8-byte exception frame** (with a trailing format-0 vector-offset word), not a 6-byte 68000 frame.

**Safe ISR pattern:**

```asm
midi_rx_isr:
.mri_top:
        btst    #7,$fffffc04.w          ; MIDI ACIA IRQ?
        beq.s   .mri_ik
        movem.l d0-d1/a0,-(a7)
.mri_l: move.b  $fffffc06.w,d0
        moveq   #0,d1
        move.b  NET_UART_W.l,d1         ; 0..255 wraps naturally with .b
        lea     NET_UART_BUF.l,a0       ; 256-byte ring buffer
        move.b  d0,0(a0,d1.w)
        addq.b  #1,NET_UART_W.l
        btst    #7,$fffffc04.w
        bne.s   .mri_l
        movem.l (a7)+,d0-d1/a0
.mri_ik:
        btst    #7,$fffffc00.w          ; IKBD ACIA IRQ?
        beq.s   .mri_chk
        tst.b   IS_030.l                ; captured from $059e.w before killing TOS
        beq.s   .mri_68k
        clr.w   -(a7)                   ; 68010+ format-0 frame word
.mri_68k:
        pea     .mri_chk(pc)
        move.w  sr,-(a7)
        move.l  NET_OLD_V118.l,-(a7)
        rts
.mri_chk:
        btst    #4,$fffffa01.w          ; GPIP4 still low? Loop!
        beq.s   .mri_top
        bclr    #6,$fffffa11.w          ; clear MFP ISRB bit 6
        rte
```

---

## 2. Ring Topology & Packet Framing

Wire **N** machines in a unidirectional ring using standard MIDI cables (no extra hardware):

```
Node 0 MIDI OUT -> Node 1 MIDI IN
Node 1 MIDI OUT -> Node 2 MIDI IN
...
Node N-1 MIDI OUT -> Node 0 MIDI IN
```

### Frame Format

```
[$A5][$5A][SRC_NODE][TYPE][LEN][PAYLOAD...][XOR]
```

- `XOR = SRC_NODE ^ TYPE ^ LEN ^ payload[0..LEN-1]`
- Keep a small state machine (`NET_RX_ST = 0..6`) draining `NET_UART_BUF` each tick.
- **Forwarding rule**:
  - If `SRC_NODE == NET_NODE_ID`: drop (packet completed the ring).
  - If `SRC_NODE != NET_NODE_ID`: **forward verbatim** to MIDI OUT (`midi_fwd_pkt`) and process locally.
  - Note: in `SCANNING` state (`NET_NODE_ID == $ff`), still forward beacons/joins around the ring while matching your own `JOIN_REQ` by random `NET_NONCE`.

---

## 3. Zero-Config Host-Discovery Lobby & Selection

1. **Enter Lobby as `SCANNING` (`NET_NODE_ID = $ff`)**:
   - Generate a random `NET_NONCE` mixed with MFP Timer C (`$fffffa23.w`) so identical simultaneous boots don't collide.
   - Listen for Host beacons (`PKT_BEACON`); display **BECOME HOST** only if no host is heard (enforces 1 host per ring).
2. **Host Role (`NET_NODE_ID = 0`)**:
   - Periodically transmit `PKT_BEACON` using a **dedicated RAM counter** (`NET_TX_DIV`), never a callee/caller register like `d6`.
   - Maintain joined Client nonces (`NET_CL_NONCE`, 3 words for Clients 1–3) to **deduplicate retransmitted `PKT_JOIN_REQ`** and avoid redundant screen redraws.
   - Assign sequential `NET_NODE_ID = 1..3` in `PKT_JOIN_ACK`, update `NET_NUM_PL`, and only the Host triggers `START GAME`.
3. **Character & Map Selection**:
   - Track claimed player slots in a 4-bit `NET_HUMAN_MASK` (reject clicks on already-taken characters).
   - Resolve simultaneous identical picks deterministically: **lower `NET_NODE_ID` keeps the slot**; the other re-picks.
   - Filter available modes/maps by `NET_NUM_PL` (e.g. disable 2P-only campaigns or 2/3-spawn maps when 3 or 4 humans are joined).

---

## 4. Sync Architecture: Host-Authoritative + Rolling Self-Heal

**Do not rely on pure P2P lockstep** on retro RTS/sim titles unless the entire engine is bit-exact and deterministic with zero unhooked PRNG/timer calls. Minor PRNG/frame-timing drift causes silent divergence (AI taking over human units, mismatched alliances, conflicting maps).

Instead, use **Host-as-Server**:
- **Host (`NET_IS_HOST = $ff`)**:
  - Runs AI, combat resolution, tower/state transitions, and win/elimination checks.
  - Broadcasts authoritative deltas (placements, AI moves, combat results, alliances, eliminations) immediately on change.
  - Sends a **low-bandwidth rolling state sync** (e.g. 1 sector/entity per tick round-robin, plus diplomacy flags) so any dropped MIDI byte **self-heals automatically** within seconds.
- **Clients (`NET_IS_HOST = 0`)**:
  - Skip AI, combat, and elimination logic.
  - Execute local player actions optimistically and send `PKT_CMD` to the Host.
  - Apply short holdoff timers (`NET_LOCAL_HOLD` / `NET_ALLY_HOLD`) so an in-flight rolling sync packet does not briefly revert a command the client just sent.
- **Synchronized Screen Transitions**:
  - Use explicit packets (`PKT_START`, `PKT_PLAY`, `PKT_NEXT`, `PKT_SKIP`, `PKT_SETUP`) so one player advancing pulls all peers through cleanly (never leaving a losing/waiting peer stuck).
- **Speed & Pause Lock**:
  - Lock gameplay speed to default and block pause keys in multiplayer to avoid timing skew.

---

## 5. In-Game Chat UI (Targeted + Broadcast `ALL`, Flicker-Free)

### Wire Protocol
```
PKT_CHAT payload: [sender_id.b (0..3)][target_mask.b][ASCII text...]
```
- `target_mask` bits `0..3` = recipient slots; bit `7` (`$80`) = public `ALL` broadcast flag.
- **Always clear the sender's own bit** (`bclr local_id, target_mask`) before TX so broadcasts reach all other humans without echoing back as a remote message.
- On RX, check `btst local_id, target_mask` — if 0, silently ignore (private whisper for another player).
- Format `ALL` as `<NAME>: <TEXT>` and private whispers as `<SHORT>(PM): <TEXT>`.

### Flicker-Free Double-Buffered Rendering
Retro games commonly double-buffer via a page-flip pointer (e.g. `move.l back_desc, active_desc`). Drawing chat directly onto the front buffer every tick races the CRT beam (flicker), and drawing a dropdown onto only one buffer makes it flash on/off every flip.

1. **Hook the game's back-buffer page flip submitter** to draw the chat icon, active banner, and open dropdown onto the off-screen back buffer before every flip.
2. **Update the front buffer ONLY on discrete events** (menu open/close, keypress, packet RX, banner expiry), waiting 1 VBL before drawing.
3. **Clear banners with 16px-aligned `clr.l` loops**, not per-pixel `bclr`.
4. **Hide/restore the software mouse cursor** around background save/restore (`save_menu_bg` / `restore_menu_bg`) when toggling dropdowns.

### Zero Dropped Keystrokes
Many ST games store only the latest IKBD ASCII byte in a single word/byte variable, polled once per game frame (often 5–10 Hz). Fast typing overwrites keys before the main loop reads them.

- **Hook the game's IKBD ASCII write inside the keyboard ISR**: when `CHAT_TYPING != 0`, push the byte into a **16-byte ring FIFO** instead of writing the single-key slot, and drain the FIFO in the main tick.

---

## 6. Multi-Instance Hatari Testing & Runners

Hatari supports MIDI rings cleanly via named pipes (`mkfifo`) with `--midi-in` / `--midi-out`.

### Interactive Runners (`run_2p.sh` / `run_4p.sh`)
Open every FIFO read-write in the shell (`exec 3<>"$F0" 4<>"$F1"`) **before** launching Hatari so neither end blocks waiting for a reader/writer:

```bash
TMP="$(mktemp -d /tmp/mp_2p.XXXXXX)"
F0="$TMP/m0.fifo"; F1="$TMP/m1.fifo"
mkfifo "$F0" "$F1"
exec 3<>"$F0" 4<>"$F1"
trap 'kill "${P1:-}" "${P2:-}" 2>/dev/null || true; exec 3>&- 4>&- || true; rm -rf "$TMP"' EXIT

hatari "${COMMON[@]}" --midi-in "$F1" --midi-out "$F0" & P1=$!
hatari "${COMMON[@]}" --midi-in "$F0" --midi-out "$F1" & P2=$!
wait "$P1" "$P2"
```

### Automated Python Test Suite (`test_mp_*.py`)
Pre-open each FIFO with `os.open(f, os.O_RDWR | os.O_NONBLOCK)` and close in `finally`. Always cover:
1. **2P**: Lobby discovery/join, `TAKEN` character rejection, 2P mode enabled, launch to gameplay.
2. **3P**: Mode/map filtering by player count, live state sync across all 3 nodes, **injected desync self-heal** (corrupt owner/flag on Clients and verify Host heals both), **chat UI** (`ALL` broadcast reaches both remote peers; private PM reaches ONLY the target and never leaks to the 3rd player; rapid typing drops zero keys), elimination & return to setup.
3. **4P**: Full 4-node ring join, 3P-only map rejection, 4-player launch.

---

## 7. 8 MHz 68000 Performance Notes

Measured on cycle-exact 8 MHz STE (`160,256` cycles/VBL, 50 Hz):
- **`midi_rx_isr` + ring polling**: **~0.9–1.2%** CPU per VBL (negligible impact on frame rate).
- **Pixel-by-pixel HUD icon drawing** on every flip can easily cost **~6–8%** CPU in multiplayer — prefer pre-baked 16px-aligned 4-plane stamps over `plot_px` loops if VBL headroom is tight.
- Always profile **1P vs MP Host vs MP Client** in steady-state gameplay (`stharness.fps` + `stharness.profile`) before and after adding networking.
