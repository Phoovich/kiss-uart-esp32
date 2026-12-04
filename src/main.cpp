// KISS-over-UART link between two ESP32-DevKitC boards.
//
//   Serial  (UART0, USB)        console: type a line, press Enter
//   Serial2 (UART2, RX=GPIO4 TX=GPIO17)  the link to the other board, 115200 8N1
//
// A line that is a whole decimal number is sent as a number frame (type 0x10,
// int64 big-endian), anything else as a string frame (type 0x00). Every frame
// ends with a CRC-16; a frame whose CRC does not match is dropped.
//
// Console commands:
//   /reply on|off   Phase 2: answer numbers with n*n+5, strings reversed
//   /hex on|off     print every frame sent as hex (default on)
//   /stats          frames received and dropped, by reason
//   /bad crc|esc|type|long|len   send a deliberately broken frame (demo of drops)
//   /help
#include <Arduino.h>

#include "kiss.h"

#ifndef BOARD_NAME
#define BOARD_NAME "?"
#endif

namespace {

constexpr int LINK_RX = 4;   // RX2 (remapped from GPIO16, which reads stuck low on one board), wired to the other board's TX2
constexpr int LINK_TX = 17;  // TX2, wired to the other board's RX2
constexpr uint32_t BAUD = 115200;

kiss::Decoder decoder;
char line[kiss::MAX_PAYLOAD + 1];
size_t line_len = 0;
bool line_overflow = false;
bool reply_mode = false;
bool show_hex = true;
uint32_t sent = 0;

void print_hex(const char* tag, const uint8_t* b, size_t n) {
  Serial.printf("[%s %u B]", tag, static_cast<unsigned>(n));
  for (size_t i = 0; i < n; ++i) Serial.printf(" %02X", b[i]);
  Serial.println();
}

void send_wire(const uint8_t* wire, size_t n) {
  if (n == 0) {
    Serial.println("[tx error: frame too long]");
    return;
  }
  Serial2.write(wire, n);
  ++sent;
  if (show_hex) print_hex("tx", wire, n);
}

void send_number(int64_t v) {
  uint8_t wire[kiss::MAX_ENCODED];
  send_wire(wire, kiss::encode_number(v, wire, sizeof wire));
}

void send_string(const uint8_t* s, size_t n) {
  uint8_t wire[kiss::MAX_ENCODED];
  send_wire(wire, kiss::encode(kiss::TYPE_STRING, s, n, wire, sizeof wire));
}

// Raw bytes straight onto the wire, bypassing the encoder.
void send_raw(const uint8_t* b, size_t n) {
  Serial2.write(b, n);
  if (show_hex) print_hex("tx raw", b, n);
}

// Encodes a frame with any type byte and a correct CRC, then sends it raw.
void send_encoded_raw(uint8_t type, const uint8_t* p, size_t n) {
  uint8_t wire[32];
  send_raw(wire, kiss::encode(type, p, n, wire, sizeof wire));
}

void send_bad(const char* kind) {
  if (strcmp(kind, "crc") == 0) {
    // A valid "hello" frame with one bit flipped on the way: 'h' -> 'H'.
    uint8_t wire[32];
    const size_t n = kiss::encode_string("hello", 5, wire, sizeof wire);
    wire[2] ^= 0x20;
    send_raw(wire, n);
  } else if (strcmp(kind, "esc") == 0) {
    const uint8_t f[] = {0xC0, 0x00, 'x', 0xDB, 0x41, 'y', 0xC0};
    send_raw(f, sizeof f);
  } else if (strcmp(kind, "type") == 0) {
    const uint8_t p[] = {'x'};
    send_encoded_raw(0x20, p, sizeof p);
  } else if (strcmp(kind, "len") == 0) {
    const uint8_t p[] = {0x00, 0x01};  // number frame with 2 bytes, not 8
    send_encoded_raw(kiss::TYPE_NUMBER, p, sizeof p);
  } else if (strcmp(kind, "long") == 0) {
    Serial2.write(kiss::FEND);
    Serial2.write(kiss::TYPE_STRING);
    for (size_t i = 0; i < kiss::MAX_FRAME + 10; ++i) Serial2.write('L');
    Serial2.write(kiss::FEND);
    Serial.printf("[tx raw] C0 00 + %u x 'L' + C0\n",
                  static_cast<unsigned>(kiss::MAX_FRAME + 10));
  } else {
    Serial.println("usage: /bad crc|esc|type|long|len");
  }
}

void print_help() {
  Serial.println("Type a line and press Enter to send it.");
  Serial.println("  /reply on|off  answer numbers with n*n+5, strings reversed");
  Serial.println("  /hex on|off    show sent frames as hex");
  Serial.println("  /stats         counters");
  Serial.println("  /bad crc|esc|type|long|len  send a broken frame");
}

bool on_off(const char* arg, bool* flag, const char* name) {
  if (strcmp(arg, "on") == 0) *flag = true;
  else if (strcmp(arg, "off") == 0) *flag = false;
  else return false;
  Serial.printf("[%s %s]\n", name, *flag ? "on" : "off");
  return true;
}

void handle_command(const char* cmd) {
  if (strncmp(cmd, "/reply ", 7) == 0 && on_off(cmd + 7, &reply_mode, "reply")) return;
  if (strncmp(cmd, "/hex ", 5) == 0 && on_off(cmd + 5, &show_hex, "hex")) return;
  if (strcmp(cmd, "/stats") == 0) {
    auto n = [](kiss::Drop d) { return static_cast<unsigned>(decoder.drops(d)); };
    Serial.printf("[stats] sent=%u received=%u dropped=%u (crc=%u esc=%u long=%u type=%u len=%u)\n",
                  static_cast<unsigned>(sent), static_cast<unsigned>(decoder.frames()),
                  static_cast<unsigned>(decoder.errors()), n(kiss::Drop::BadCrc),
                  n(kiss::Drop::BadEscape), n(kiss::Drop::TooLong),
                  n(kiss::Drop::UnknownType), n(kiss::Drop::BadLength));
    return;
  }
  if (strncmp(cmd, "/bad ", 5) == 0) {
    send_bad(cmd + 5);
    return;
  }
  print_help();
}

void handle_line(const char* s, size_t n) {
  if (n == 0) return;
  if (s[0] == '/') {
    handle_command(s);
    return;
  }
  int64_t v;
  if (kiss::parse_int64(s, n, &v)) {
    send_number(v);
  } else {
    send_string(reinterpret_cast<const uint8_t*>(s), n);
  }
}

void poll_console() {
  while (Serial.available() > 0) {
    const int c = Serial.read();
    if (c == '\r' || c == '\n') {
      if (line_overflow) {
        Serial.printf("[line too long, max %u bytes]\n",
                      static_cast<unsigned>(kiss::MAX_PAYLOAD));
      } else {
        line[line_len] = '\0';
        handle_line(line, line_len);
      }
      line_len = 0;
      line_overflow = false;
    } else if (line_len < kiss::MAX_PAYLOAD) {
      line[line_len++] = static_cast<char>(c);
    } else {
      line_overflow = true;
    }
  }
}

void on_frame() {
  const uint8_t* p = decoder.payload();
  const size_t n = decoder.length();

  if (decoder.type() == kiss::TYPE_NUMBER) {
    const int64_t v = kiss::get_i64_be(p);
    Serial.printf("[rx num] %lld\n", static_cast<long long>(v));
    if (reply_mode) {
      int64_t r;
      if (kiss::square_plus_five(v, &r)) {
        send_number(r);
      } else {
        const char msg[] = "overflow";
        send_string(reinterpret_cast<const uint8_t*>(msg), sizeof msg - 1);
      }
    }
    return;
  }

  // String: copy out first, because sending a reply does not touch the
  // decoder but printing needs a terminated buffer.
  char text[kiss::MAX_PAYLOAD + 1];
  memcpy(text, p, n);
  text[n] = '\0';
  Serial.printf("[rx str] %s\n", text);
  if (reply_mode) {
    uint8_t rev[kiss::MAX_PAYLOAD];
    kiss::reverse_utf8(p, n, rev);
    send_string(rev, n);
  }
}

// Serial2 receive callback. The UART interrupt (RX FIFO full or RX timeout)
// moves bytes into the driver's ring buffer and wakes the driver's event task,
// which calls this function. It runs in that task, not in loop().
void on_link_rx() {
  while (Serial2.available() > 0) {
    switch (decoder.feed(static_cast<uint8_t>(Serial2.read()))) {
      case kiss::Event::Frame:
        on_frame();
        break;
      case kiss::Event::Dropped:
        Serial.printf("[drop: %s] err=%u\n", kiss::drop_reason(decoder.last_drop()),
                      static_cast<unsigned>(decoder.errors()));
        break;
      case kiss::Event::None:
        break;
    }
  }
}

}  // namespace

void setup() {
  Serial.begin(BAUD);
  Serial2.begin(BAUD, SERIAL_8N1, LINK_RX, LINK_TX);
  Serial2.onReceive(on_link_rx);
  delay(200);
  Serial.printf("\nKISS-over-UART board %s ready (UART2 RX=%d TX=%d, %u 8N1)\n",
                BOARD_NAME, LINK_RX, LINK_TX, static_cast<unsigned>(BAUD));
  print_help();
}

void loop() {
  poll_console();
}
