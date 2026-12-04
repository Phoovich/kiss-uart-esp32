// KISS framing (Chepponis & Karn, 1987) with SLIP-style byte stuffing (RFC 1055).
//
// Pure C++, no Arduino headers, so the same code runs on the ESP32 and in
// `pio test -e native` on a laptop.
//
// Wire format of one frame:
//
//   FEND  <type>  <payload...>  <crc hi>  <crc lo>  FEND
//
// <crc> is CRC-16/CCITT-FALSE over <type> and <payload>, big-endian. Plain
// KISS has no checksum; we add one so a byte corrupted on the wire is caught
// instead of delivered. Every 0xC0 inside <type>, <payload> or <crc> is sent
// as FESC TFEND (DB DC) and every 0xDB as FESC TFESC (DB DD).
#pragma once

#include <stddef.h>
#include <stdint.h>

namespace kiss {

constexpr uint8_t FEND = 0xC0;
constexpr uint8_t FESC = 0xDB;
constexpr uint8_t TFEND = 0xDC;
constexpr uint8_t TFESC = 0xDD;

constexpr size_t MAX_PAYLOAD = 255;
constexpr size_t CRC_LEN = 2;
// Largest decoded frame (type + payload + CRC) the receiver accepts.
constexpr size_t MAX_FRAME = 1 + MAX_PAYLOAD + CRC_LEN;

// Worst case on the wire: two FENDs plus every byte stuffed to two bytes.
constexpr size_t MAX_ENCODED = 2 + 2 * MAX_FRAME;

// Type byte. The high nibble is the KISS "port" field, the low nibble 0 means
// a data frame.
constexpr uint8_t TYPE_STRING = 0x00;
constexpr uint8_t TYPE_NUMBER = 0x10;  // payload: int64, 8 bytes, big-endian
constexpr size_t NUMBER_LEN = 8;

// CRC-16/CCITT-FALSE: poly 0x1021, init 0xFFFF, no reflection, no final XOR.
// crc16("123456789") == 0x29B1.
uint16_t crc16(const uint8_t* data, size_t len, uint16_t crc = 0xFFFF);

// Encodes one frame into `out`. Returns the number of bytes written, or 0 if
// the frame does not fit in `out_cap` or the payload is longer than
// MAX_PAYLOAD.
size_t encode(uint8_t type, const uint8_t* payload, size_t len, uint8_t* out,
              size_t out_cap);

// Why the decoder threw a frame away.
enum class Drop : uint8_t {
  None = 0,
  BadEscape,    // FESC followed by something other than TFEND / TFESC
  TooLong,      // more than MAX_FRAME decoded bytes before the closing FEND
  UnknownType,  // type byte is not TYPE_STRING or TYPE_NUMBER
  BadLength,    // number frame whose payload is not exactly 8 bytes
  BadCrc,       // CRC does not match, or frame too short to hold one
};
constexpr size_t DROP_KINDS = 6;

const char* drop_reason(Drop d);

// What feed() produced for the byte it was given.
enum class Event : uint8_t {
  None,     // nothing finished yet
  Frame,    // a valid frame is ready: type(), payload(), length()
  Dropped,  // a frame was thrown away: last_drop() says why
};

// Byte-at-a-time receiver. State machine (see diagrams/02_parser):
//
//   HUNT    : ignore everything until the first FEND
//   DATA    : append bytes; FEND ends the frame (empty frames are skipped)
//   ESC     : after FESC; TFEND -> C0, TFESC -> DB, FEND -> drop,
//             anything else -> DISCARD
//   DISCARD : ignore bytes until FEND, then report the drop
class Decoder {
 public:
  Decoder() { reset(); }

  void reset();
  Event feed(uint8_t b);

  // Valid after feed() returned Event::Frame, until the next feed().
  uint8_t type() const { return buf_[0]; }
  const uint8_t* payload() const { return buf_ + 1; }
  size_t length() const { return len_ - 1 - CRC_LEN; }

  Drop last_drop() const { return last_drop_; }
  uint32_t errors() const { return errors_; }
  uint32_t frames() const { return frames_; }
  uint32_t drops(Drop d) const { return drops_[static_cast<size_t>(d)]; }

 private:
  enum class State : uint8_t { Hunt, Data, Esc, Discard };

  void append(uint8_t b);
  Event finish();
  Event drop(Drop why);

  State state_;
  uint8_t buf_[MAX_FRAME];
  size_t len_;
  Drop pending_;  // reason to report when DISCARD reaches FEND
  Drop last_drop_;
  bool last_was_frame_ = false;  // buf_ still holds the frame just delivered
  uint32_t errors_ = 0;
  uint32_t frames_ = 0;
  uint32_t drops_[DROP_KINDS] = {};
};

// ---- Message helpers -------------------------------------------------------

void put_i64_be(int64_t v, uint8_t out[NUMBER_LEN]);
int64_t get_i64_be(const uint8_t in[NUMBER_LEN]);

// Encodes a number frame. Returns bytes written, 0 if out_cap is too small.
size_t encode_number(int64_t v, uint8_t* out, size_t out_cap);

// Encodes a string frame. Returns bytes written, 0 if too long / too small.
size_t encode_string(const char* s, size_t len, uint8_t* out, size_t out_cap);

// Parses a console line as a whole decimal int64 ("-42", "+7", "192").
// Returns false for anything else (empty, spaces, letters, overflow), which
// the sender then treats as a string.
bool parse_int64(const char* s, size_t len, int64_t* out);

// ---- Phase 2 reply rules ---------------------------------------------------

// n -> n*n + 5. Returns false if the result does not fit in int64.
bool square_plus_five(int64_t n, int64_t* out);

// Reverses a string by UTF-8 code point, so Thai or other multi-byte text
// stays readable. `out` must have room for `len` bytes. Bytes that are not
// valid UTF-8 are treated as single characters.
void reverse_utf8(const uint8_t* in, size_t len, uint8_t* out);

}  // namespace kiss
