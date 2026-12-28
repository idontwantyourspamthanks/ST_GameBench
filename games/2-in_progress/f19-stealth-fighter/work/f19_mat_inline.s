
        lea     $020424.l,a4            ; 6B (a4 immediately overwritten right after block)
        move.w  d3,$12(a4)              ; 4B -> $20436
        add.w   d0,d0                   ; 2B
        add.w   d1,d1                   ; 2B
        add.w   d2,d2                   ; 2B
        move.w  d0,d4                   ; 2B
        move.w  d1,d5                   ; 2B
        move.w  d2,d6                   ; 2B
        muls.w  0(a4),d0                ; 4B -> $20424
        muls.w  6(a4),d1                ; 4B -> $2042a
        muls.w  12(a4),d2               ; 4B -> $20430
        add.l   d1,d0                   ; 2B
        add.l   d2,d0                   ; 2B
        move.l  d0,$2a(a4)              ; 4B -> $2044e
        movea.l d0,a1                   ; 2B
        move.w  d4,d0                   ; 2B
        move.w  d5,d1                   ; 2B
        move.w  d6,d2                   ; 2B
        muls.w  2(a4),d0                ; 4B -> $20426
        muls.w  8(a4),d1                ; 4B -> $2042c
        muls.w  14(a4),d2               ; 4B -> $20432
        add.l   d1,d0                   ; 2B
        add.l   d2,d0                   ; 2B
        move.l  d0,$2e(a4)              ; 4B -> $20452
        movea.l d0,a2                   ; 2B
        muls.w  4(a4),d4                ; 4B -> $20428
        muls.w  10(a4),d5               ; 4B -> $2042e
        muls.w  16(a4),d6               ; 4B -> $20434
        add.l   d5,d4                   ; 2B
        add.l   d6,d4                   ; 2B
        move.l  d4,$32(a4)              ; 4B -> $20456
        movea.l d4,a3                   ; 2B
