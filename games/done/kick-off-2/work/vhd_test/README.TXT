Kick Off 2 + World Cup 90 v1.0 (enhanced by dad_prg) - Bootable Hard-Disk Image (.vhd)
Built 2026-12-01

Contents:
  KickOff2_v1.0.vhd   8 MB bootable Atari ST hard-disk image (HDDRIVER + FAT16 BGM partition).
  Auto-boots straight into Kick Off 2 + World Cup 90 via C:\KICKOFF2\RUNME.TOS.
  Saves persist directly inside the .vhd image.

How to use:
  Hatari (important: disable GEMDOS hard-drive emulation so C: boots from the VHD):
    hatari --machine ste --tos TOS_1_62.img --memsize 4096 --gemdos-drive skip --acsi 0=KickOff2_v1.0.vhd
    (Also works with --machine st/megast/megaste/tt and TOS 1.04 - 3.06; on Falcon use --ide-master KickOff2_v1.0.vhd.)

  MiSTer (Atari ST core):
    Copy KickOff2_v1.0.vhd into games/ATARI_ST/ and mount it as the ACSI hard disk.

  Real Atari ST/STE/Mega STE/TT (UltraSatan, ACSI2STM, SCSI2SD, etc.):
    Write the raw image directly to an SD card or mount it as an ACSI disk image:
      dd if=KickOff2_v1.0.vhd of=/dev/sdX bs=1M conv=fsync

Note:
  2 MB+ Atari STE / Mega STE runs the 50 FPS triple-buffered Amiga pitch & STE DMA audio engine; 1 MB or plain ST auto-falls back to Classic ST mode.

For the full patch list and controls, see README.TXT / PATCHES.TXT inside the game folder on C:.
