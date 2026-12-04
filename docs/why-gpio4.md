# Why RX2 is on GPIO4 instead of GPIO16

UART2 on the ESP32 is usually wired as TX2 = GPIO17 and RX2 = GPIO16. In this
project both boards use **TX2 = GPIO17 and RX2 = GPIO4**. The ESP32 GPIO matrix
can route any UART signal to almost any GPIO, so the only changes are one line
in `src/main.cpp` (`LINK_RX = 4`) and the wiring.

## What we saw

Boards: two ESP32-DevKitC-style boards, chip ESP32-D0WD-V3 (WROOM-32D module,
no PSRAM, so GPIO16/17 are free for user I/O).

1. **Cross-wired link (A17→B16, B17→A16, GND↔GND).** B→A worked: B sent `192`
   and A printed `[rx num] 192`. A→B never arrived: B's `/stats` stayed at
   `received=0 dropped=0`, so B's RX saw no bytes at all, not even bad frames.
2. **New wire, reseated.** Same result.
3. **Loopback on each board (jumper GPIO17→GPIO16 on the same board).** One
   board received its own frames (`loopA`, `42`, `dropped=0`); the other sent
   frames but received nothing. The fault followed the board (identified by
   its chip MAC), not the USB port or the USB hub.
4. **GPIO test on the failing board.** A small test sketch drove GPIO17
   HIGH/LOW and read GPIO16 through the loopback wire, with the internal
   pull-up and pull-down enabled in turn:

   | Board | GPIO16 with pull-up | GPIO16 when GPIO17 = HIGH | GPIO4 with pull-up |
   | --- | --- | --- | --- |
   | good | follows GPIO17 | 1 | 1 |
   | bad | **0** | **0** | 1 |

   On the bad board GPIO16 reads LOW even with the pull-up on and GPIO17
   driving it HIGH. The pin is stuck low (shorted or damaged), so it cannot
   act as a UART receiver. GPIO4 on the same board behaves normally.

## Decision

Move RX2 to GPIO4. We use GPIO4 on **both** boards, not only on the broken
one, so both boards run the same firmware settings and the wiring is
symmetric (A17→B4, B17→A4). GPIO4 sits right next to GPIO16 and GPIO17 on the
header and is not one of the ESP32 strapping pins (0, 2, 5, 12, 15).

The framing, the codec and the tests are unchanged; only the receive pin moved.
