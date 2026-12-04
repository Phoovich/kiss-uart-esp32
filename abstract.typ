// ============================================================
//  Final Project Abstract: KISS framing over UART between two ESP32 boards
//  Compile:  typst compile abstract.typ
//  Diagrams: ~/.claude/skills/typst-report/scripts/render.sh diagrams
// ============================================================

#let thai-run = regex("[\u{0E00}-\u{0E7F}]+")
#set document(title: "KISS over UART: ESP32 Link", author: "Phoovich Phuengphaendin")
#set text(font: ("New Computer Modern", "TH Sarabun New"), size: 10.5pt, lang: "th")
#show thai-run: set text(size: 1.33em, weight: "regular")
#show math.equation: set text(font: ("New Computer Modern Math", "TH Sarabun New"))

#set page(paper: "a4", margin: (x: 1.8cm, y: 1.5cm))
#set par(justify: false, leading: 0.75em, spacing: 1.1em)
#set heading(numbering: none)
#show heading: set text(weight: "regular")
#show heading: it => block(above: 1.5em, below: 0.8em, strong(it))
#show heading.where(level: 2): set text(size: 12.5pt)

#show raw: set text(font: ("New Computer Modern Mono", "TH Sarabun New"))
#show raw.where(block: false): box.with(fill: luma(240), inset: (x: 2pt), outset: (y: 2pt), radius: 2pt)

// Breathing room around every figure and table, and between body and caption.
#show figure: set block(above: 1.4em, below: 1.4em)
#set figure(supplement: [รูปที่], gap: 0.7em)
#show figure.where(kind: table): set figure(supplement: [ตารางที่])
#show figure.where(kind: table): set figure.caption(position: top)
#show figure.caption: set text(size: 9.5pt)
#set table(stroke: 0.5pt + luma(150), inset: 5pt, align: left, fill: (_, y) => if y == 0 { luma(225) })
#show table: set text(size: 9.5pt)
#show table: it => block(breakable: false, it)

// ============================================================
#align(center)[
  #text(size: 15pt)[*KISS-over-UART: ส่งข้อความระหว่าง ESP32 สองบอร์ด*] \
  #v(0.2em)
  #text(size: 10pt)[Hardware Design and Implementation · Final Project Abstract] \
  #text(size: 10pt)[ภูวิศ พึ่งแผ่นดิน · 6733205721 · *ผู้ร่วมงาน:* ไม่มี (individual) · *สาธิต 7 ธันวาคม 2569 (7 Dec 2026)*]
]
// ============================================================

== 1. สิ่งที่สร้าง

ลิงก์อนุกรม (serial) ระหว่าง ESP32 สองบอร์ดผ่าน UART ที่ห่อทุกข้อความด้วย KISS framing [1]: `FEND = 0xC0` คั่น frame และ byte stuffing แบบ SLIP [2] ทำให้ payload มี byte ใดก็ได้

*Phase 1:* ข้อความที่พิมพ์ใน console ของบอร์ด A ขึ้นที่ console ของบอร์ด B ครบทุก byte และกลับทางได้ \
*Phase 2 (stretch):* B ตอบตามกฎแทนการ echo: ตัวเลข $n$ → $n^2 + 5$, สตริง → สตริงกลับด้าน

#figure(image("diagrams/01_block.png", width: 88%), caption: [Block diagram: TX/RX ไขว้กัน, GND ร่วม, USB เข้า PC เป็น console]) <fig-block>

== 2. รายละเอียดทางเทคนิค

#figure(
  table(
    columns: (auto, 1fr, 1fr),
    [*หัวข้อ*], [*ที่เลือก*], [*เหตุผล*],
    [บอร์ด], [2× ESP32-DevKitC 38 ขา (WROOM-32D, CP2102) [3, 4]],
      [UART0 ใช้กับ USB console เหลือ UART2 ว่างสำหรับลิงก์ (TX=GPIO17, RX ย้ายจาก GPIO16 มา GPIO4 เพราะ GPIO16 ของบอร์ดหนึ่งเสีย)],
    [การต่อสาย], [ตาม @fig-block, `Serial2` 115200 8N1 [5]],
      [TX ต้องเข้า RX อีกฝั่ง, GND ร่วมเป็นแรงดันอ้างอิง],
    [อุปกรณ์], [2× สาย micro-USB แบบ data, logic analyzer 8 ch 24 MHz (แถมสาย DuPont เมีย–เมีย 10 เส้น)],
      [ใช้ DuPont 3 เส้นต่อลิงก์ที่ header ตรง, logic analyzer โชว์ byte stuffing ตอน demo],
    [Toolchain], [PlatformIO CLI, env `a` / `b` / `native` [6]],
      [`pio test -e native` ทดสอบ KISS codec บน laptop ได้ ซึ่ง arduino-cli ทำไม่ได้],
    [Number / string], [type byte `0x10` = number (int64, 8 byte), `0x00` = string],
      [ใช้ port nibble ที่ KISS มีอยู่แล้ว [1] และความยาวคงที่ตรวจได้ง่าย],
    [Bad frame], [escape ผิด, ยาวเกิน 256 byte, type ไม่รู้จัก: drop, `err++`, พิมพ์ `[drop: <reason>]`],
      [KISS ไม่มี checksum: ทิ้งดีกว่าส่งข้อมูลเสีย (spec เดิมประกอบ frame ต่อ [1])],
  ),
  caption: [การตัดสินใจหลักและเหตุผล],
)

*ตัวอย่าง:* ตัวเลข 192 ส่งเป็น `C0 10 00 00 00 00 00 00 00 DB DC C0` (byte `C0` ใน payload ถูก stuff)

#figure(image("diagrams/02_parser.png", width: 78%), caption: [State machine ของ KISS frame parser ฝั่งผู้รับ]) <fig-parser>

== 3. อ้างอิง

#set text(size: 8.5pt)
#set par(spacing: 0.55em)
[1] M. Chepponis and P. Karn, "The KISS TNC: A Simple Host-to-TNC Communications Protocol," _ARRL 6th Computer Networking Conf._, 1987. http://www.ka9q.net/papers/kiss.html \
[2] J. Romkey, "A Nonstandard for Transmission of IP Datagrams over Serial Lines: SLIP," RFC 1055, IETF, 1988. https://www.rfc-editor.org/rfc/rfc1055 \
[3] Espressif Systems, _ESP32 Technical Reference Manual_, ch. "UART Controller." https://www.espressif.com/sites/default/files/documentation/esp32_technical_reference_manual_en.pdf \
[4] Espressif Systems, _ESP32-DevKitC V4 User Guide_. https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html \
[5] Espressif Systems, _Arduino-ESP32: Serial (UART)_. https://docs.espressif.com/projects/arduino-esp32/en/latest/api/serial.html \
[6] PlatformIO, _Unit Testing_. https://docs.platformio.org/en/latest/advanced/unit-testing/index.html
