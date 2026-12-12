
        org     $014c
        moveq   #0,d3
        move.b  -1(a2),d3               ; tested phystop ($42e.w) >> 19 (1=512K, 2=1M, 4=2M, 8=4M)
        move.b  d3,4(a2)                ; always trust TOS phystop, never $424.w (MiSTer TOS 2.06 safe!)
