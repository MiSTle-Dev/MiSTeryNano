# Mega STE support

The chipset option `Mega STE` turns the STE into a Mega STE: the 68000 can
run at 16 MHz, with or without the Mega STE's 16 KB cache. Everything else
(GSTMCU, Shifter, DMA, Blitter, MFP, sound) still runs at 8 MHz like on the
real machine.

## Using it

* Select `Chipset: Mega STE` in the OSD. The Mega STE uses the same TOS as
  the STE, so put TOS 2.06 into the STE TOS slot. TOS 2.06 then reports a
  Mega STE (`_MCH` cookie `$00010010`).
* The machine starts at 8 MHz with the cache off, like the real one. TOS
  never changes that by itself. Use the `GENERAL.CPX` module of XControl or
  any other Mega STE speed tool, or set `$FFFF8E21` from your own code:
  * bit 1: 16 MHz
  * bit 0: cache. It only works together with bit 1, so `$01` reads back as `$00`.

## What is implemented

* **SCU registers** `$FF8E01`-`$FF8E0F` (odd bytes, word access works too)
  and the CPU/cache control register `$FF8E21`. TOS uses `$FF8E09` to
  detect the Mega STE.
* **SCC** at `$FF8C80`-`$FF8C87`, registers only. TOS 2.06 sets it up at
  boot and hangs if it isn't there. There are no serial or LAN ports behind it.
* **Bus errors**: Hatari's bus error test programs (`tests/buserror` in the
  Hatari sources) give exactly the same `$FF8000`-`$FFFFFF` map, byte and
  word accesses, as the dumps taken on a real Mega STE.
* **16 MHz CPU**
  * The speed only changes between bus cycles.
  * A bus cycle that leaves the CPU waits for the next 8 MHz bus slot: the
    CPU's AS is synchronized to the 8 MHz clock before the GSTMCU sees it,
    and DTACK is synchronized back to 16 MHz. A RAM or I/O access therefore
    takes 8 to 15 CPU clocks, and a loop that only waits for the bus runs
    exactly as fast as at 8 MHz.
  * Code that spends time inside the CPU (multiplications, divisions,
    shifts, address calculations) runs twice as fast.
* **Cache**: 16 KB, direct mapped, 8192 lines of one word (line = A13..A1,
  tag = A23..A14), write-through.
  * What is cached: ST-RAM below 4 MB, and the ROM at `$E00000`-`$EFFFFF`
    for reads.
  * A read hit is a zero wait state bus cycle (4 CPU clocks) that never
    reaches the GSTMCU.
  * Misses and all writes go to the bus as above.
  * Word reads and word writes fill the cache. A byte read fills the whole
    word. A byte write only updates a word that is already in the cache.
  * The whole cache is cleared on reset, on a bus error, whenever DMA or the
    Blitter take the bus (BGACK), and when the cache is switched off. There
    is no bus snooping.

## Accuracy

CoreMark (the Atari port by Christian Zietz, started from the desktop) on a
Tang Nano 20K, compared with a real Mega STE:

| Mode            | MiSTeryNano | Real Mega STE |
|-----------------|------------:|--------------:|
| 8 MHz           | 1.932       | 1.92          |
| 16 MHz          | 2.133       | 2.12          |
| 16 MHz + cache  | 3.647       | 3.62          |

MiSTeryNano is 0.5 to 0.75% faster than the real machine in all three
modes, which already shows at 8 MHz. The step from 8 to 16 MHz and from no
cache to cache matches the real machine to within 0.5%.

## Limitations

* The ROM is read from SPI flash, which needs about 300 ns for a random
  read. On the real machine the GSTMCU acknowledges ROM accesses at once, so
  a 16 MHz ROM cycle ends at the next 8 MHz bus slot like any other bus
  cycle. To get there, the Tang Nano 20K flash controller reads ahead at
  16 MHz: after each random read it fetches the next 15 words, which then
  arrive every 80 ns. It keeps two such streams, so that code and data read
  from ROM in turn each have their own. Only the random reads, when ROM code
  jumps far or starts reading data elsewhere, take longer than on the real
  machine. In simulation, ROM code at 16 MHz without the cache (a TOS boot,
  loops that read code or data from ROM) runs within 1% of a zero wait
  state ROM, against up to 1.6 times as long without read ahead. Other
  boards don't read ahead (yet): there, at 16 MHz without the cache, ROM
  code is slightly slower than at 8 MHz. With the cache on, ROM code runs
  from the cache and this hardly matters.
  The read ahead can be left out of a Tang Nano 20K build by uncommenting
  `` `define DISABLE_ROM_READAHEAD`` in its top level (`top.sv`, `top_lcd.sv`
  or `top_parport.sv`). ROM cycles then wait for a random read every time.
* SCU interrupt masking is not implemented: all interrupts get through, as on
  the STE. TOS enables the same ones anyway.
* There is no VME bus.
* The real cache clears its tags all at once. Here a clear is instant too,
  but if the cache is cleared more than about 60 times within a few
  milliseconds (e.g. by the Blitter in shared bus mode, which takes the bus
  again and again), it pauses until it has invalidated all its lines one by
  one, which takes a few milliseconds.
* Cartridge accesses are not cached. One report from a real Mega STE
  suggests that they may be.
* Only tested on the Tang Nano 20K. It also builds for the Tang Primer 25K
  and Tang Console 60K, but hasn't been tried on them. The cache needs 16
  more block RAMs.
* High density floppies (1.44 MB) aren't supported: the Mega STE's floppy
  density register at `$FF860E` isn't implemented.
