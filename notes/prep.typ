// ============================================================
//  สรุปก่อน present: concept และคำถามที่น่าจะโดนถาม
//  Compile:  typst compile notes/prep.typ
// ============================================================

#set document(title: "KISS over UART: สรุปก่อน present", author: "Phoovich Phuengphaendin")
#set text(font: ("Sarabun", "TH Sarabun New"), size: 10.5pt, lang: "th")
#set page(paper: "a4", margin: (x: 1.8cm, y: 1.6cm), numbering: "1")
#set par(leading: 0.7em, spacing: 0.9em)
#show raw: set text(font: ("JetBrains Mono", "Menlo", "Sarabun", "TH Sarabun New"), size: 0.9em)
#show raw.where(block: false): box.with(fill: luma(238), inset: (x: 3pt), outset: (y: 2pt), radius: 2pt)
#show raw.where(block: true): block.with(fill: luma(240), inset: 8pt, radius: 4pt, width: 100%)
#show heading.where(level: 1): it => block(above: 1.4em, below: 0.7em, text(size: 14pt, fill: rgb("#A9520A"), it.body))
#show heading.where(level: 2): it => block(above: 1em, below: 0.5em, text(size: 11.5pt, it.body))

#let qa(q, a) = block(
  width: 100%, inset: (left: 8pt, y: 4pt), stroke: (left: 2pt + rgb("#2F6FA8")),
  breakable: true,
)[*ถาม:* #q \ #a]

#let note(body) = block(width: 100%, fill: rgb("#FFF4E5"), inset: 8pt, radius: 4pt, body)

#align(center)[
  #text(size: 18pt, weight: "bold")[KISS over UART: สรุปก่อน present] \
  #text(fill: luma(90))[ภูวิศ พึ่งแผ่นดิน · Hardware Design and Implementation · demo 7 ธ.ค. 2569]
]

#note[
  *พูดสั้น ๆ 30 วินาที:* ESP32 สองบอร์ดคุยกันผ่าน UART2 (TX GPIO17, RX GPIO4, 115200 8N1)
  ทุกข้อความถูกห่อด้วย KISS framing ใช้ `C0` คั่นหัวท้ายและ escape byte ที่ชนกัน
  เราเพิ่ม CRC-16 เพื่อทิ้ง frame ที่เพี้ยน ฝั่งรับใช้ interrupt ปลุก callback
  ให้ถอด frame ทีละ byte ด้วย state machine ส่งได้ทั้งข้อความและตัวเลข int64
  และ Phase 2 ตอบ $n -> n^2 + 5$ กับกลับด้านสตริง ทดสอบด้วย unit test 31 ตัว
]

= 1. คำศัพท์พื้นฐาน

#table(
  columns: (auto, 1fr), stroke: 0.4pt + luma(180), inset: 6pt,
  [*คำ*], [*ความหมาย*],
  [bit / byte], [bit คือ 0 หรือ 1 ส่วน byte คือ 8 bit มีค่า 0–255 (`00`–`FF`)],
  [nibble], [ครึ่ง byte = 4 bit = เลขฐานสิบหก 1 หลัก เช่น `0x10` มี nibble บน = `1` และ nibble ล่าง = `0`],
  [hex (ฐาน 16)], [`0x` นำหน้า ใช้เลข 0–9 และ A–F เช่น `0xC0` = 192 และ `0xDB` = 219],
  [big-endian], [ส่ง byte ที่มีค่ามากสุดก่อน เลข 12 แบบ int64 จึงเป็น `00 00 00 00 00 00 00 0C`],
  [int64], [จำนวนเต็มมีเครื่องหมาย 64 bit (8 byte) ช่วงประมาณ ±9.2 × 10#super[18]],
  [UART], [ส่งข้อมูลอนุกรมทีละ bit แบบไม่มีสาย clock ทั้งสองฝั่งต้องตั้ง baud ให้ตรงกัน],
  [8N1], [data 8 bit, no parity, stop 1 bit รวม start bit แล้วเป็น 10 bit ต่อ byte],
  [115200 baud], [115200 bit/s ≈ 11,520 byte/s โดย 1 bit ยาวประมาณ 8.7 µs],
  [TX / RX], [TX คือขาส่ง และ RX คือขารับ ต้องต่อไขว้ (TX ของ A → RX ของ B) และต้องต่อ GND ร่วมกัน],
  [FIFO], [คิวในฮาร์ดแวร์ UART ที่ byte เข้าก่อนก็ออกก่อน],
  [ring buffer], [buffer วงกลมใน RAM ที่ driver ใช้พักข้อมูลจาก FIFO รอให้โปรแกรมมาอ่าน],
)

= 2. KISS framing และ SLIP

- UART ส่งได้แค่ทีละ byte และ *ไม่มีขอบเขตข้อความ* จึงต้องมีวิธีบอกว่า frame เริ่มและจบตรงไหน
- *KISS* (Keep It Simple, Stupid) เป็นโปรโตคอลจากวงการวิทยุสมัครเล่นปี 1987 ใช้ `C0` (FEND) คั่นหัวและท้าย frame
- *SLIP* (Serial Line IP, RFC 1055, ปี 1988) คือวิธีส่ง IP packet ผ่านสาย serial KISS ยืมวิธี escape มาจาก SLIP

#table(
  columns: (auto, auto, 1fr), stroke: 0.4pt + luma(180), inset: 6pt,
  [*ชื่อ*], [*ค่า*], [*หน้าที่*],
  [FEND], [`C0`], [ตัวคั่นหัว/ท้าย frame],
  [FESC], [`DB`], [ตัว escape บอกว่า byte ถัดไปต้องแปลก่อน],
  [TFEND], [`DC`], [หลัง `DB` แปลว่าข้อมูลจริงคือ `C0`],
  [TFESC], [`DD`], [หลัง `DB` แปลว่าข้อมูลจริงคือ `DB`],
)

*Byte stuffing:* ถ้าข้อมูลมี `C0` จะส่งเป็น `DB DC` และถ้ามี `DB` จะส่งเป็น `DB DD`
ผู้รับจึงเห็น `C0` เฉพาะตอนเริ่มหรือจบ frame เท่านั้น ทั้ง type, payload และ CRC ถูก stuff ทั้งหมด

```
C0 <type> <payload...> <crc hi> <crc lo> C0
192 → C0 10 00 00 00 00 00 00 00 DB DC 92 DB DC C0   (CRC 0x92C0 มี C0 จึงถูก stuff ด้วย)
219 → C0 10 00 00 00 00 00 00 00 DB DD 31 9A C0
"a" → C0 00 61 61 88 C0
12  → C0 10 00 00 00 00 00 00 00 0C 8A 00 C0
```

= 3. Type byte (port และ command)

- byte แรกหลัง `C0` แบ่งเป็นสองครึ่ง *nibble บน (bit 7–4) = port* และ *nibble ล่าง (bit 3–0) = command*
- port มี 4 bit จึงเป็นได้ 0–15 (KISS เดิมไว้ให้ TNC ตัวเดียวมีได้หลายช่องวิทยุ) *เราใช้แค่ port 0 และ 1*
- command 0 = data frame ส่วน command อื่นใน KISS เดิมใช้ตั้งค่าวิทยุ เช่น 1 = TXDELAY เราส่งแต่ข้อมูล *bit 3–0 จึงเป็น 0 ตลอด*
- ใช้ช่อง port ที่ KISS มีอยู่แล้ว จึงไม่ต้องเพิ่ม byte ใหม่ในโปรโตคอล

#table(
  columns: (auto, auto, 1fr), stroke: 0.4pt + luma(180), inset: 6pt,
  [*type*], [*port*], [*payload*],
  [`0x00`], [0], [string 0–255 byte (UTF-8 ภาษาไทยก็ได้)],
  [`0x10`], [1], [number int64, 8 byte, big-endian],
)

= 4. CRC-16/CCITT-FALSE

== ทำไมต้องมี
KISS เดิมไม่มีการตรวจความถูกต้อง ถ้า bit พลิกบนสาย ผู้รับก็จะรับข้อมูลผิดไปเลย
เราจึงต่อท้าย CRC 2 byte โดยคำนวณบน type + payload *ก่อน stuff*
ผู้รับ unstuff แล้วคำนวณ CRC ซ้ำ ถ้าไม่ตรงก็ทิ้ง frame และพิมพ์ `[drop: bad crc]`
โอกาสที่ข้อมูลเสียแบบสุ่มแล้วหลุดไปได้มีแค่ประมาณ 1/65536 แลกกับข้อมูลเพิ่มแค่ 2 byte

== ทำงานยังไง (แนวคิด)
มองข้อมูลทั้งก้อนเป็นเลขฐานสองยาว ๆ แล้ว *หารด้วย polynomial* แบบไม่มีการทด (ใช้ XOR แทนการลบ)
*เศษ 16 bit* ที่เหลือคือ CRC ถ้าข้อมูลเปลี่ยนแม้แต่ bit เดียว เศษก็จะเปลี่ยน

```
crc = 0xFFFF                      // init
for each byte b:
    crc ^= b << 8                 // XOR byte เข้าครึ่งบน
    repeat 8:
        if MSB == 1: crc = (crc << 1) ^ 0x1021   // MSB หลุด → XOR ตัวหาร
        else:        crc = crc << 1              // เลื่อนอย่างเดียว
```

#table(
  columns: (auto, 1fr), stroke: 0.4pt + luma(180), inset: 6pt,
  [*พารามิเตอร์*], [*ค่า*],
  [poly], [`0x1021` = $x^16 + x^12 + x^5 + 1$ (เขียนเป็น 1 0001 0000 0010 0001 แล้วไม่เก็บ bit $x^16$)],
  [init], [`0xFFFF` (ถ้าเริ่มที่ 0 ข้อมูลที่ขึ้นต้นด้วย `00` หลายตัวจะได้ CRC เท่ากัน)],
  [ไม่ reflect / ไม่ XOR ตอนจบ], [คำว่า "FALSE" ในชื่อหมายถึงรุ่นนี้],
  [check value], [`"123456789"` → `0x29B1` (ใช้ตรวจว่าโค้ดเราถูก และมีอยู่ใน unit test)],
)

== ทำไมต้อง 0x1021
- เป็นมาตรฐานของ CCITT (ปัจจุบันคือ ITU-T) ใช้กันมานานใน X.25, HDLC, Bluetooth, SD card จึงตรวจกับเครื่องมืออื่นได้
- ตรวจจับได้แน่นอน: error 1 bit, error 2 bit, error ที่มีจำนวน bit เสียเป็นเลขคี่ (เพราะมีตัวประกอบ $x + 1$) และ burst error ที่ยาวไม่เกิน 16 bit
- มีแค่ 4 พจน์ คำนวณในฮาร์ดแวร์หรือโค้ดได้ถูก

== ตัวอย่าง "a" (type `00`, payload `61`)
- byte `00`: `FFFF` → EFDF → CF9F → 8F1F → 0E1F → 1C3E → 387C → 70F8 → *E1F0*
  (4 รอบแรก MSB = 1 จึง XOR 1021 และ 4 รอบหลัง MSB = 0 จึงเลื่อนอย่างเดียว)
- XOR byte `61` เข้าครึ่งบน: E1F0 ^ 6100 = *80F0*
- byte `61`: 80F0 → 11C1 → 2382 → 4704 → 8E08 → 0C31 → 1862 → 30C4 → *6188*
- CRC = `61 88` จึงได้ frame `C0 00 61 61 88 C0` ซึ่งตรงกับที่เห็นบนบอร์ดจริง

= 5. Parser (ฝั่งรับ) เป็น state machine 4 สถานะ

#table(
  columns: (auto, 1fr), stroke: 0.4pt + luma(180), inset: 6pt,
  [*state*], [*ทำอะไร*],
  [HUNT], [ข้ามทุก byte จนเจอ `C0` แรก (ทิ้งขยะก่อนเริ่ม frame)],
  [DATA], [เก็บ byte ลง buffer ถ้าเจอ `C0` แปลว่าจบ frame ให้ตรวจ CRC/type/ความยาวแล้วส่งต่อ และถ้าเจอ `DB` ให้ไป ESC],
  [ESC], [เพิ่งเจอ `DB` จึงรอดู byte ถัดไป: `DC` → เก็บ `C0`, `DD` → เก็บ `DB` แล้วกลับ DATA ส่วนค่าอื่นแปลว่า frame เสีย ให้ไป DISCARD],
  [DISCARD], [frame เสีย ทิ้งจนถึง `C0` ถัดไป แล้วนับ err++],
)
frame ที่ถูกทิ้ง ได้แก่ CRC ไม่ตรง, escape ผิด, ยาวเกิน (มากกว่า 258 byte หลังถอด), type ไม่รู้จัก และ number ไม่ครบ 8 byte
ระบบจึง *ฟื้นตัวเองได้* เพราะ `C0` ตัวถัดไปคือจุดเริ่มใหม่เสมอ

= 6. Interrupt, ISR และ callback

- *Polling:* วนถาม `Serial2.available()` ใน `loop()` ตลอดเวลา ซึ่งเปลือง CPU และถ้า loop ช้า ข้อมูลอาจล้น
- *Interrupt:* ฮาร์ดแวร์ส่งสัญญาณขัดจังหวะ CPU ทันทีเมื่อมีเหตุการณ์
- *ISR (Interrupt Service Routine):* ฟังก์ชันสั้น ๆ ที่ CPU กระโดดไปทำทันทีเมื่อเกิด interrupt ทำเสร็จแล้วกลับไปทำงานเดิมต่อ ต้องทำงานให้เสร็จเร็วที่สุด
- *Callback:* ฟังก์ชันที่เราเขียนเองแล้วฝากไว้กับระบบ ให้ระบบ "เรียกกลับ" เมื่อเกิดเหตุการณ์ (เหมือนฝากเบอร์ไว้กับร้านอาหาร พออาหารเสร็จ ร้านจะโทรมาบอก)

*เส้นทางของ byte ในโปรเจกต์เรา:*
+ อีกบอร์ดส่ง bit เข้าขา GPIO4 แล้วฮาร์ดแวร์ UART ประกอบเป็น byte ลง RX FIFO
+ เมื่อ FIFO ถึง threshold หรือสายเงียบไปช่วงหนึ่ง (timeout) จะเกิด UART interrupt แล้ว *ISR ของ ESP-IDF driver* ย้าย byte ลง ring buffer
+ ISR ส่ง event `UART_DATA` ไปปลุก task ของ driver
+ task นั้นเรียก *callback `on_link_rx()`* ที่ลงทะเบียนไว้ด้วย `Serial2.onReceive(on_link_rx)` แล้ว callback ป้อน byte เข้า parser, แสดงผล และตอบ Phase 2

`loop()` เหลือแค่ `poll_console()` ซึ่งอ่านคีย์บอร์ดจาก USB อย่างเดียว

#note[
  *ถ้าโดนถามว่าเขียน ISR เองไหม:* ไม่ได้เขียนเอง ISR ตัวจริงเป็นของ driver ESP-IDF
  โค้ดของเราเป็น callback ที่ interrupt ปลุกขึ้นมา และไม่ได้ parse ใน ISR โดยตรง
  เพราะงานอย่างตรวจ CRC และ `printf` ช้าเกินกว่าจะทำใน ISR
]

*บทเรียนเรื่อง stack overflow:* task ที่เรียก callback มี stack แค่ 2048 byte แต่ตอนตอบสตริง
ใช้ buffer บน stack ราว 1 KB บอร์ดจึง reboot และขึ้น `Stack canary watchpoint triggered`
แก้ด้วยการตั้ง `-DARDUINO_SERIAL_EVENT_TASK_STACK_SIZE=8192` ใน `platformio.ini`

= 7. ปัญหา GPIO16 (เรื่องเล่าการ debug)

+ ต่อไขว้ปกติ (RX = GPIO16) พบว่า B→A ได้ แต่ A→B เงียบ (received = 0, dropped = 0)
+ เปลี่ยนสายแล้วอาการยังเหมือนเดิม
+ ทำ loopback บนบอร์ดเดียว (17→16) พบว่าบอร์ดหนึ่งรับได้ อีกบอร์ดไม่ได้ ปัญหาจึงตามบอร์ด ไม่ตามพอร์ต USB
+ เปิด pull-up แล้วอ่านค่า GPIO16 ของบอร์ดเสียยังได้ 0 (ค้าง LOW) ส่วน GPIO4 อ่านได้ 1

*ทางแก้:* ย้าย RX2 ไป GPIO4 ทั้งสองบอร์ด ESP32 มี *GPIO matrix* ที่ย้ายสัญญาณ UART ไปขาไหนก็ได้
จึงแก้โค้ดแค่บรรทัดเดียว (`LINK_RX = 4`) firmware ทั้งสองบอร์ดยังเหมือนกัน และ GPIO4 ไม่ใช่ strapping pin ที่มีผลตอน boot

= 8. Phase 2 และการทดสอบ

- `/reply on` (เปิด *บอร์ดเดียว* ไม่งั้นสองบอร์ดจะตอบกันไปมาไม่หยุด)
- ตัวเลข $n -> n^2 + 5$ เช่น 12 → 149 ถ้าผลเกิน int64 (overflow) จะตอบเป็นสตริง `overflow` แทน
- สตริงกลับด้านทีละตัวอักษร UTF-8 เช่น `abc` → `cba` และภาษาไทยก็ไม่เพี้ยน
- *31 unit tests* (Unity) ของ `lib/kiss` รันบน laptop ด้วย `pio test -e native` ครอบคลุม CRC, encoder, round-trip ทุก byte 0x00–0xFF, decoder กรณีผิดพลาด และ Phase 2
- `lib/kiss` เป็น C++ ล้วน ไม่พึ่ง Arduino จึงใช้โค้ดเดียวกันได้ทั้งบน ESP32 และบน laptop
- GitHub Actions รัน tests และ build firmware บอร์ด A/B ทุกครั้งที่ push

= 9. คำถามที่น่าจะโดนถาม

#qa[ทำไมไม่ส่งข้อความตรง ๆ ขึ้นบรรทัดใหม่ด้วย `\n`?][
  ถ้าข้อมูลมี `\n` หรือเป็น binary (เช่นตัวเลข 8 byte) จะแยกขอบเขตไม่ได้ KISS ส่ง byte ได้ทุกค่าเพราะมี escape]
#qa[ถ้า `C0` หายไประหว่างทางจะเกิดอะไร?][
  สอง frame จะติดกันเป็นก้อนเดียว CRC จึงไม่ตรงหรือยาวเกิน frame นั้นถูกทิ้ง แล้ว `C0` ถัดไปจะเริ่ม frame ใหม่ตามปกติ]
#qa[CRC ต่างจาก checksum แบบบวกกันยังไง?][
  การบวกจะไม่เห็นการสลับลำดับ byte และ error บางแบบหักล้างกันได้ CRC คือเศษจากการหาร polynomial จึงไวต่อตำแหน่งของ bit และจับ burst error ได้ดีกว่ามาก]
#qa[ทำไมคำนวณ CRC ก่อน stuff?][
  CRC ต้องคุ้มครองข้อมูลจริง ผู้รับ unstuff ก่อนแล้วจึงตรวจ ตัว CRC เองก็อาจมี `C0`/`DB` จึงต้อง stuff ด้วย (เช่นกรณี 192)]
#qa[CRC ผ่านแล้วข้อมูลถูกแน่นอนไหม?][
  ไม่แน่นอน 100% แต่โอกาสพลาดของ error สุ่มประมาณ 1/65536 และ error 1–2 bit หรือ burst ไม่เกิน 16 bit จับได้แน่นอน]
#qa[ทำไมใช้ interrupt แทน polling?][
  CPU ไม่ต้องเสียเวลาวนถาม และตอบสนองทันทีที่มีข้อมูล ข้อกำหนดของวิชาให้ตอบสนองโลกภายนอกด้วย interrupt]
#qa[ทำไมใช้ UART2 ไม่ใช้ UART0?][UART0 ต่อกับ USB (CP2102) ใช้เป็น console และ flash firmware อยู่แล้ว]
#qa[ทำไมต้องต่อ GND ร่วม?][ระดับสัญญาณ 0/1 วัดเทียบกับ GND ถ้าไม่มี ground ร่วม ผู้รับจะอ่านแรงดันผิด]
#qa[ส่งได้ยาวสุดเท่าไร?][string ได้ 255 byte และ frame หลังถอด (type + payload + CRC) ยาวได้ไม่เกิน 258 byte ถ้าเกินจะถูกทิ้งเป็น too long]
#qa[ทำไม 115200?][เป็นค่ามาตรฐานที่ ESP32 และ USB-serial ทำได้เสถียร และเร็วพอสำหรับข้อความ (ราว 11.5 KB/s)]
#qa[ถ้าพิมพ์ `192` จะรู้ได้ยังไงว่าเป็นตัวเลขไม่ใช่ข้อความ?][
  ฝั่งส่ง: ถ้าทั้งบรรทัดเป็นตัวเลขจะส่งเป็น type `0x10` ส่วนอย่างอื่นส่งเป็น `0x00` ฝั่งรับ: ดูจาก type byte]

= 10. เช็กลิสต์ก่อนเข้าห้อง

- flash ทั้งสองบอร์ด ทดลองหนึ่งรอบ และเปิด monitor สองหน้าต่างค้างไว้
- ลำดับ demo: hello → 192 (ชี้ `DB DC`) → 219 (ชี้ `DB DD`) → `/reply on` ที่ B → 12 → 149, abc → cba → `/bad crc` → ดึงสาย A→B แล้วเสียบกลับ → `/stats`
- อย่าเปิด `/reply on` ทั้งสองบอร์ดพร้อมกัน
- ถ้าเวลาน้อยให้ข้ามขั้นดึงสาย
