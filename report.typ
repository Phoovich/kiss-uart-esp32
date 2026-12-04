// ============================================================
//  Final Project Report: KISS framing over UART between two ESP32 boards
//  Compile:  typst compile report.typ
//  Diagrams: ~/.claude/skills/typst-report/scripts/render.sh diagrams
// ============================================================

#let thai-run = regex("[\u{0E00}-\u{0E7F}]+")
#set document(title: "KISS over UART: ESP32 Link (Final Report)", author: "Phoovich Phuengphaendin")
#set text(font: ("New Computer Modern", "TH Sarabun New"), size: 11pt, lang: "th")
#show thai-run: set text(size: 1.33em, weight: "regular")
#show math.equation: set text(font: ("New Computer Modern Math", "TH Sarabun New"))

#set page(
  paper: "a4",
  margin: (x: 2cm, y: 1.8cm),
  numbering: "1",
  header: context {
    if counter(page).get().first() > 1 [
      #set text(size: 9pt, fill: luma(110))
      KISS over UART: ESP32 Link #h(1fr) Hardware Design and Implementation
      #line(length: 100%, stroke: 0.4pt + luma(170))
    ]
  },
)
#set par(justify: false, leading: 0.75em, spacing: 1.1em)
#set heading(numbering: none)
#show heading: set text(weight: "regular")
#show heading: it => block(above: 1.5em, below: 0.8em, strong(it))
#show heading.where(level: 2): set text(size: 13pt)

#show raw: set text(font: ("New Computer Modern Mono", "TH Sarabun New"))
#show raw.where(block: true): set text(size: 9pt)
#show raw.where(block: true): block.with(fill: luma(240), inset: 10pt, radius: 4pt, width: 100%)
#show raw.where(block: false): box.with(fill: luma(240), inset: (x: 2pt), outset: (y: 2pt), radius: 2pt)

#show figure: set block(above: 1.4em, below: 1.4em)
#set figure(supplement: [รูปที่], gap: 0.7em)
#show figure.where(kind: table): set figure(supplement: [ตารางที่])
#show figure.where(kind: table): set figure.caption(position: top)
#show figure.where(kind: raw): set figure(supplement: [โค้ด])
#show figure.caption: set text(size: 9.5pt)
#set table(stroke: 0.5pt + luma(150), inset: 5pt, align: left, fill: (_, y) => if y == 0 { luma(225) })
#show table: set text(size: 9.5pt)
#show table: it => block(breakable: false, it)

#let keep(body) = block(breakable: false, width: 100%, body)
#let note(body) = block(
  fill: rgb("#eef4ff"), stroke: (left: 3pt + rgb("#3b6fd8")),
  inset: 10pt, radius: 2pt, width: 100%, body,
)

// ============================================================
#align(center)[
  #text(size: 16pt)[*KISS-over-UART: ส่งข้อความระหว่าง ESP32 สองบอร์ด*] \
  #v(0.2em)
  #text(size: 10.5pt)[Hardware Design and Implementation · Final Project Report] \
  #text(size: 10.5pt)[ภูวิศ พึ่งแผ่นดิน · 6733205721 · *ผู้ร่วมงาน:* ไม่มี (individual) · 4 ธันวาคม 2569]
]
// ============================================================

== 1. ภาพรวม

โปรเจกต์นี้สร้างลิงก์อนุกรม (serial) ระหว่าง ESP32 สองบอร์ดผ่าน UART โดยห่อทุกข้อความด้วย KISS framing [1]: byte `FEND = 0xC0` คั่น frame และ byte stuffing แบบ SLIP [2] ทำให้ payload มี byte ใดก็ได้ รวมถึง `0xC0` เอง ผู้ใช้พิมพ์ข้อความที่ console ของบอร์ดหนึ่ง (ผ่าน USB) แล้วข้อความไปขึ้นที่ console ของอีกบอร์ด

*Phase 1:* ข้อความ (string) และตัวเลข (number) ที่พิมพ์ที่บอร์ด A ขึ้นที่บอร์ด B ครบทุก byte และส่งกลับทางได้

*Phase 2 (stretch):* เมื่อสั่ง `/reply on` บอร์ดผู้รับตอบกลับตามกฎแทนการแสดงผลอย่างเดียว: ตัวเลข $n$ → $n^2 + 5$ และสตริง → สตริงกลับด้าน

#figure(image("diagrams/01_block.png", width: 85%), caption: [Block diagram: TX/RX ไขว้กัน, GND ร่วม, USB ทั้งสองเส้นเข้า Mac เครื่องเดียว เป็น console ของแต่ละบอร์ด]) <fig-block>

// ============================================================
== 2. ฮาร์ดแวร์และการต่อสาย

#figure(
  table(
    columns: (auto, 1fr, 1fr),
    [*หัวข้อ*], [*ที่ใช้*], [*เหตุผล*],
    [บอร์ด], [2× ESP32-DevKitC 38 ขา (โมดูล WROOM-32D, USB-UART CP2102) [3, 4]],
      [UART0 ผูกกับ USB console อยู่แล้ว จึงใช้ UART2 เป็นลิงก์ระหว่างบอร์ด],
    [ขา UART2], [TX = GPIO17, RX = GPIO4 ทั้งสองบอร์ด],
      [GPIO16 ของบอร์ด B เสีย (หัวข้อ 6) ESP32 route สัญญาณ UART ไปขาอื่นผ่าน GPIO matrix ได้ [3]],
    [รูปแบบสัญญาณ], [115200 baud, 8N1, ระดับ 3.3 V ทั้งสองฝั่ง], [ไม่ต้องมี level shifter เพราะเป็นชิปเดียวกัน],
    [สาย], [DuPont เมีย–เมีย 3 เส้น: TX→RX, RX←TX, GND–GND], [GND ร่วมเป็นแรงดันอ้างอิงของสัญญาณ],
    [ไฟเลี้ยง], [แต่ละบอร์ดใช้ USB ของตัวเองจาก Mac เครื่องเดียว], [ไม่ต่อ 3V3/5V ข้ามบอร์ด กันไฟชนกัน],
  ),
  caption: [ฮาร์ดแวร์ที่ใช้และเหตุผล],
)

#figure(image("diagrams/wiring/03_wiring.png", width: 66%), caption: [การต่อสายจริง: A GPIO17 → B GPIO4, B GPIO17 → A GPIO4, GND–GND]) <fig-wiring>

// ============================================================
== 3. รูปแบบ frame (KISS)

#let fe(body) = table.cell(fill: rgb("#ffe6cc"), body)
#let ty(body) = table.cell(fill: rgb("#dbe8ff"), body)
#let cr(body) = table.cell(fill: rgb("#dcfce7"), body)
#figure(
  table(
    columns: (auto, auto, 1fr, auto, auto),
    align: center,
    fill: none,
    fe[`C0` (FEND)], ty[type 1 byte], [payload 0–255 byte], cr[CRC-16 2 byte], fe[`C0` (FEND)],
  ),
  caption: [โครงสร้าง 1 frame (ส้ม = ตัวคั่น, ฟ้า = type, เขียว = checksum) ทุก byte ระหว่าง FEND ถูก stuff],
)

- *Byte stuffing*: `C0` ใน data ส่งเป็น `DB DC` และ `DB` ใน data ส่งเป็น `DB DD` ผู้รับจึงเห็น `C0` เฉพาะตอนเริ่มหรือจบ frame เท่านั้น ตัวอย่าง number frame (CRC ถูก stuff ด้วยเช่นกัน):
  - 192 (`0xC0`, CRC `92 C0`): `C0 10 00 00 00 00 00 00 00 DB DC 92 DB DC C0`
  - 219 (`0xDB`, CRC `31 9A`): `C0 10 00 00 00 00 00 00 00 DB DD 31 9A C0`
- *Type byte*: `0x00` = string, `0x10` = number (int64 big-endian 8 byte) ใช้ nibble บนซึ่งเป็น "port" ของ KISS [1] (nibble ล่าง 0 = data frame) ตัวอย่าง:
  - string `"a"`: `C0 00 61 61 88 C0` (type `00` = port 0, payload `61`, CRC `61 88`)
  - number 12: `C0 10 00 00 00 00 00 00 00 0C 8A 00 C0` (type `10` = port 1, CRC `8A 00`)
- *Checksum*: KISS เดิมไม่มี checksum จึงเพิ่ม CRC-16/CCITT-FALSE (poly `0x1021`, init `0xFFFF`) [8] คำนวณจาก type + payload ต่อท้ายแบบ big-endian ก่อน stuffing CRC จับ error 1 bit และ burst ไม่เกิน 16 bit ได้ทุกกรณี (การบวกเลขจับ byte สลับที่ไม่ได้) และ 16 bit ลดโอกาสหลุดจาก 1/256 เหลือ 1/65536 แลกกับ 2 byte
- *Frame เสีย*: CRC ไม่ตรง, escape ผิด, ยาวเกิน 258 byte, type ไม่รู้จัก, number ไม่ใช่ 8 byte จะถูกทิ้ง นับแยกตามสาเหตุ และพิมพ์ `[drop: <reason>]` (ตรวจ CRC ก่อนเสมอ)

*ตัวอย่างคำนวณ CRC* ของ string `"a"` (ข้อมูล `00 61`): เริ่ม `crc = 0xFFFF` ทุก byte ให้ XOR เข้า byte บนของ crc แล้ววน 8 รอบ แต่ละรอบ shift ซ้ายหนึ่ง bit ถ้า bit ที่หลุดออก (MSB) เป็น 1 ให้ XOR `0x1021` (ค่าที่มี \* ใน @tab-crc)

#figure(
  table(
    columns: (auto, auto, 1fr, auto),
    [*byte*], [*XOR เข้า byte บน*], [*8 รอบ shift (\* = MSB เป็น 1, XOR `0x1021`)*], [*crc*],
    [`00`], [`FFFF ^ 0000 = FFFF`], [`EFDF* CF9F* 8F1F* 0E1F* 1C3E 387C 70F8 E1F0`], [`E1F0`],
    [`61`], [`E1F0 ^ 6100 = 80F0`], [`11C1* 2382 4704 8E08 0C31* 1862 30C4 6188`], [`6188`],
  ),
  caption: [ขั้นตอนคำนวณ CRC-16/CCITT-FALSE ของ `00 61`],
) <tab-crc>

ได้ CRC = `0x6188` ต่อท้ายแบบ big-endian เป็น `61 88` (ไม่มี `C0`/`DB` จึงไม่ต้อง stuff) frame จึงเป็น `C0 00 61 61 88 C0` ฝั่งรับคำนวณ CRC ของ `00 61` ซ้ำแล้วเทียบกับ `61 88` ที่ได้รับ

ฝั่งผู้รับถอดรหัสทีละ byte ด้วย state machine ตาม @fig-parser ซึ่งรับ byte ที่มาไม่ครบหรือหลาย frame ติดกันได้โดยไม่ต้องรู้ความยาวล่วงหน้า

#figure(image("diagrams/02_parser.png", width: 80%), caption: [State machine ของ KISS decoder (`lib/kiss`)]) <fig-parser>

// ============================================================
== 4. Firmware

โค้ดแบ่งเป็นสองส่วน: `lib/kiss` เป็น C++ ล้วน (encoder, decoder, กฎ Phase 2) ไม่พึ่ง Arduino จึงทดสอบบน laptop ได้ และ `src/main.cpp` ที่ต่อ codec เข้ากับ `Serial` (UART0, console) และ `Serial2` (UART2, ลิงก์) ใช้ Arduino-ESP32 [5] บน PlatformIO [7] โดยมี env `a`, `b`, `native`

#figure(
```cpp
void setup() {
  Serial.begin(115200);                                     // UART0: USB console
  Serial2.begin(115200, SERIAL_8N1, /*RX=*/4, /*TX=*/17);   // UART2: link
  Serial2.onReceive(on_link_rx);   // called when the UART RX interrupt fires
}
void loop() {
  poll_console();   // Serial: collect a line, on Enter encode and Serial2.write()
}
void on_link_rx() {  // runs in the UART event task, woken by the RX interrupt
  while (Serial2.available() > 0) {
    switch (decoder.feed(Serial2.read())) {
      case kiss::Event::Frame:   on_frame(); break;   // print, maybe reply
      case kiss::Event::Dropped: /* print [drop: reason] */ break;
      case kiss::Event::None:    break;
    }
  }
}
```,
  caption: [โครงหลักของ `src/main.cpp` (ย่อ)],
)

- `poll_console()` เก็บตัวอักษรจาก USB จนเจอ Enter ถ้าทั้งบรรทัดเป็นเลขฐานสิบที่อยู่ในช่วง int64 จะส่งเป็น number frame ไม่อย่างนั้นส่งเป็น string frame
- `on_frame()` พิมพ์ `[rx num]` หรือ `[rx str]` ถ้าเปิด `/reply on` จะคำนวณ $n^2 + 5$ (ถ้า overflow ตอบ `"overflow"`) หรือกลับสตริงทีละตัวอักษร UTF-8 แล้วส่งกลับ
- คำสั่ง console: `/reply on|off`, `/hex on|off` (แสดง frame ที่ส่งเป็น hex), `/stats` (sent / received / dropped แยกสาเหตุ), `/bad crc|esc|type|long|len` (ส่ง frame เสียโดยตั้งใจเพื่อสาธิตการ drop เช่น `/bad crc` ส่ง `hello` ที่พลิก 1 bit ให้ `h` เป็น `H`)

// ============================================================
== 5. การตอบข้อกำหนดของรายวิชา

โจทย์กำหนดให้ระบบจริงที่ต่อสายและสาธิตได้ มีคุณสมบัติ (1) มี input และ output และ (2) ตอบสนองต่อโลกภายนอกโดยใช้ interrupt ได้ปรึกษาอาจารย์แล้วว่าโปรเจกต์นี้ตรงตามข้อกำหนด และจะสาธิตในคลาสวันที่ 7 ธันวาคม 2569

#figure(
  table(
    columns: (auto, 1fr),
    [*ข้อกำหนด*], [*สิ่งที่โปรเจกต์ทำ*],
    [(1) Input],
      [ข้อความจากผู้ใช้ทาง USB console (UART0) และ byte จากอีกบอร์ดทางขา RX ของ UART2 (GPIO4) ที่ decoder แปลงกลับเป็น frame],
    [(1) Output],
      [byte บนสาย TX (GPIO17) ที่ encode แล้ว และข้อความ `[rx num]`, `[rx str]`, `[drop: ...]`, `[stats]` บน console ของแต่ละบอร์ด],
    [(2) ตอบสนองโลกภายนอกด้วย interrupt],
      [การรับข้อมูลจากอีกบอร์ดเป็น interrupt-driven: UART RX interrupt ปลุก callback `on_link_rx()` ผ่าน `Serial2.onReceive()` โดย `loop()` ไม่ต้องคอยถามว่ามีข้อมูลหรือยัง],
  ),
  caption: [การจับคู่กับข้อกำหนด],
)

*Interrupt ในระบบนี้:* `Serial2.begin()` ติดตั้ง UART driver ของ ESP-IDF [5, 6] ซึ่งเปิด interrupt ของ UART controller [3] เมื่อ RX FIFO (128 byte) เต็มถึง threshold หรือสายเงียบเกิน RX timeout (ราว 2 ช่วงตัวอักษร) ISR จะย้าย byte ไปไว้ใน ring buffer แล้วส่ง event `UART_DATA` ไปปลุก task ของ driver ซึ่งเรียก `on_link_rx()` ที่ลงทะเบียนด้วย `Serial2.onReceive()` [5] ทันที callback นี้ป้อน byte ให้ decoder พิมพ์ผล และส่งคำตอบ Phase 2 ทั้งหมด ส่วน `loop()` ดูแลเฉพาะ console ฝั่ง USB ระบบจึงตอบสนองต่อข้อมูลที่เข้ามาจากภายนอกตามจังหวะของ interrupt ไม่ใช่การวนถาม

// ============================================================
== 6. ปัญหาที่พบ: GPIO16 ของบอร์ด B เสีย

ตอนใช้ขามาตรฐาน RX2 = GPIO16 ข้อมูลทาง B→A ผ่าน แต่ A→B ไม่มาเลย (`/stats` ของ B: `received=0 dropped=0`) เปลี่ยนสายแล้วอาการเดิม จึงทำ *loopback* (จั๊มป์ GPIO17 → GPIO16 บนบอร์ดเดียวกัน) พบว่าบอร์ด A รับได้แต่บอร์ด B รับไม่ได้ ปัญหาจึงตามบอร์ด ไม่ใช่สายหรือพอร์ต USB จากนั้น *ทดสอบ GPIO*: เปิด pull-up ภายในแล้วให้ GPIO17 ขับ HIGH บอร์ด B อ่าน GPIO16 ได้ 0 ตลอด ขณะที่ GPIO4 อ่านได้ 1 ตามปกติ แปลว่า GPIO16 ค้าง LOW

*การแก้:* ย้าย RX2 ไป GPIO4 บน #strong[ทั้งสองบอร์ด] (แก้หนึ่งบรรทัด `LINK_RX = 4`) เพื่อให้ firmware และการต่อสายสมมาตรกัน GPIO4 อยู่ติดกับ GPIO16/17 บน header และไม่ใช่ strapping pin (0, 2, 5, 12, 15) [4]

*Stack overflow หลังย้ายไปใช้ `onReceive()`:* ตอนทดสอบ Phase 2 แบบ string บอร์ดผู้ตอบ reboot ด้วย `Stack canary watchpoint triggered (uart_event_task)` เพราะ callback ทำงานใน task ของ driver ที่มี stack เริ่มต้นแค่ 2048 byte แต่ทางตอบสตริงใช้ buffer บน stack ราว 1 KB แก้โดยตั้ง `-DARDUINO_SERIAL_EVENT_TASK_STACK_SIZE=8192` ใน `platformio.ini`

// ============================================================
== 7. ผลการทดสอบ

#figure(
  table(
    columns: (auto, 1fr, auto),
    [*การทดสอบ*], [*ผลที่ได้*], [*สถานะ*],
    [Phase 1: string ทั้งสองทาง], [ข้อความที่พิมพ์ที่ A ขึ้นที่ B เป็น `[rx str]` และกลับทางได้], [ผ่าน],
    [Phase 1: number ทั้งสองทาง], [A→B `192` ขึ้นเป็น `[rx num] 192` (frame ตรงกับที่คำนวณ), B→A `-7` ขึ้นเป็น `[rx num] -7`], [ผ่าน],
    [Phase 2: number], [เปิด `/reply on` ที่บอร์ดหนึ่ง ส่ง `12` ได้คำตอบ `149` ($12^2 + 5$)], [ผ่าน],
    [Phase 2: string], [ส่ง `abc` ได้คำตอบ `cba`, ส่ง `สวัสดี` (UTF-8 18 byte) ได้คำตอบกลับด้านทีละตัวอักษร], [ผ่าน],
    [Frame เสีย / CRC], [`/bad crc|esc|type|len|long` (long = 268 byte, ยาวกว่า FIFO) ถูก B ทิ้งด้วยเหตุผลที่ถูกต้องทุกแบบ แล้วรับ frame ต่อไปได้ปกติ, frame ปกติ `dropped=0`], [ผ่าน],
    [Unit test (`pio test -e native`)], [31 test cases ของ `lib/kiss`: CRC ตรงค่าอ้างอิง (`0x29B1`), พลิกทุก bit ใน frame ทีละ bit ต้องถูกจับได้, round-trip ทุกค่า byte, stuffing, frame ติดกัน, frame ยาวพอดี/เกิน, frame เสียทุกแบบ, $n^2+5$, กลับสตริง UTF-8], [31/31 ผ่าน],
    [CI (GitHub Actions)], [ทุก push รัน unit test และ build firmware env `a` และ `b`], [ผ่าน],
  ),
  caption: [ผลการทดสอบบนบอร์ดจริงและบน laptop],
)

// ============================================================
== 8. สรุป

ลิงก์ KISS-over-UART ระหว่าง ESP32 สองบอร์ดทำงานครบทั้ง Phase 1 และ Phase 2 บนฮาร์ดแวร์จริง โดยทุก frame มี CRC-16 ตรวจความถูกต้อง (ส่วนที่ KISS เดิมไม่มี) codec ผ่าน unit test 31 กรณีบน laptop และการรับข้อมูลทำงานแบบ interrupt-driven ผ่าน `Serial2.onReceive()`

// ============================================================
== อ้างอิง

#set text(size: 8.5pt)
#set par(spacing: 0.6em)
[1] M. Chepponis and P. Karn, "The KISS TNC: A Simple Host-to-TNC Communications Protocol," _ARRL 6th Computer Networking Conf._, 1987. http://www.ka9q.net/papers/kiss.html \
[2] J. Romkey, "A Nonstandard for Transmission of IP Datagrams over Serial Lines: SLIP," RFC 1055, IETF, 1988. https://www.rfc-editor.org/rfc/rfc1055 \
[3] Espressif Systems, _ESP32 Technical Reference Manual_, ch. "UART Controller" and "IO_MUX and GPIO Matrix." https://www.espressif.com/sites/default/files/documentation/esp32_technical_reference_manual_en.pdf \
[4] Espressif Systems, _ESP32-DevKitC V4 User Guide_. https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html \
[5] Espressif Systems, _Arduino-ESP32: Serial (UART)_. https://docs.espressif.com/projects/arduino-esp32/en/latest/api/serial.html \
[6] Espressif Systems, _ESP-IDF Programming Guide: UART_. https://docs.espressif.com/projects/esp-idf/en/stable/esp32/api-reference/peripherals/uart.html \
[7] PlatformIO, _Unit Testing_. https://docs.platformio.org/en/latest/advanced/unit-testing/index.html \
[8] G. Cook, _Catalogue of Parametrised CRC Algorithms_. https://reveng.sourceforge.io/crc-catalogue/16.htm
