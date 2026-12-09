
    move.l  4(sp),a5
    move.l  $c(a5),d0
    add.l   $14(a5),d0
    add.l   $1c(a5),d0
    add.l   #$1000,d0
    move.l  d0,-(sp)
    move.l  a5,-(sp)
    clr.w   -(sp)
    move.w  #$4a,-(sp)
    trap    #1
    lea     12(sp),sp

    ; appl_init
    move.w  #10,control
    clr.w   control+2
    move.w  #1,control+4
    clr.w   control+6
    clr.w   control+8
    move.l  #aespb,d1
    move.w  #200,d0
    trap    #2

    clr.w   -(sp)
    trap    #1

aespb:
    dc.l control, global, intin, intout, addrin, addrout
control: ds.w 5
global:  ds.w 15
intin:   ds.w 16
intout:  ds.w 16
addrin:  ds.l 4
addrout: ds.l 4
