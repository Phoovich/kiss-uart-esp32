# KISS over UART: ESP32 link

Hardware Design and Implementation final project. Two ESP32-DevKitC boards
talk over UART2, and every message is wrapped in KISS framing
(`FEND = 0xC0`, SLIP-style byte stuffing), so a payload can hold any byte.

* **Phase 1:** a line typed on board A's console shows up on board B, and back.
* **Phase 2:** with `/reply on`, a board answers a number `n` with `n*n + 5`
  and a string with the same string reversed.

## Layout

| Path | What |
| --- | --- |
| `lib/kiss/` | KISS encoder, byte-at-a-time decoder, number/string helpers, Phase 2 rules. Plain C++, no Arduino. |
| `test/test_kiss/` | Unity tests for `lib/kiss`, run on the laptop |
| `src/main.cpp` | Firmware: console on `Serial` (USB), link on `Serial2` (RX=GPIO4, TX=GPIO17) |
| `docs/why-gpio4.md` | Why RX2 is on GPIO4 instead of GPIO16 |
| `platformio.ini` | envs `a`, `b` (ESP32) and `native` (tests) |

## Wiring

| Board A | Board B |
| --- | --- |
| GPIO17 (TX2) | GPIO4 (RX2) |
| GPIO4 (RX2) | GPIO17 (TX2) |
| GND | GND |

RX2 is remapped from the usual GPIO16 to GPIO4 on both boards, because
GPIO16 on one of our boards reads stuck low. See
[docs/why-gpio4.md](docs/why-gpio4.md).

Both boards plug into the same computer over USB for power and console.

## Frame format

```
C0 <type> <payload...> <crc hi> <crc lo> C0
0xC0 in data -> DB DC, 0xDB in data -> DB DD   (type, payload and CRC are all stuffed)
```

The CRC is CRC-16/CCITT-FALSE (poly `0x1021`, init `0xFFFF`) over type +
payload, big-endian. Plain KISS has no checksum; we add one so a byte
corrupted on the wire is dropped instead of delivered.

| type | payload |
| --- | --- |
| `0x00` | string, 0 to 255 bytes |
| `0x10` | number, int64, 8 bytes, big-endian |

Frames with a bad CRC, decoded frames (type + payload + CRC) longer than 258
bytes, bad escapes, unknown types and numbers that are not 8 bytes are dropped
and counted; the console prints `[drop: <reason>]` and `/stats` shows the
count for each reason. `/bad crc|esc|type|long|len` sends one of each.

Example, the number 192 (CRC `92 C0`): `C0 10 00 00 00 00 00 00 00 DB DC 92 DB DC C0`.

## Running

```sh
pio test -e native                 # codec tests on the laptop, no board needed
```

Both boards on one computer, two USB ports. Find the two ports first:

```sh
pio device list                    # e.g. /dev/cu.usbserial-0001 and -0002 (macOS),
                                   # /dev/ttyUSB0 and /dev/ttyUSB1 (Linux), COM3/COM4 (Windows)
pio run -e a -t upload --upload-port <port A>
pio run -e b -t upload --upload-port <port B>
```

Then open one terminal per board:

```sh
pio device monitor -e a -p <port A>
pio device monitor -e b -p <port B>
```

Type a line and press Enter. `192` is sent as a number, `hello` as a string.

### Console commands

| Command | Does |
| --- | --- |
| `/reply on` / `/reply off` | Phase 2 replies. Turn it on for **one** board only, or the two boards answer each other forever. |
| `/hex on` / `/hex off` | Print each sent frame as hex (on by default) |
| `/stats` | Frames sent, received and dropped |
| `/bad esc` `/bad type` `/bad long` `/bad len` | Send a broken frame to show the receiver dropping it |

## References

1. M. Chepponis and P. Karn, "The KISS TNC," 1987. http://www.ka9q.net/papers/kiss.html
2. J. Romkey, RFC 1055 (SLIP), 1988. https://www.rfc-editor.org/rfc/rfc1055
3. Arduino-ESP32 Serial API. https://docs.espressif.com/projects/arduino-esp32/en/latest/api/serial.html
