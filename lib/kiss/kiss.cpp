#include "kiss.h"

namespace kiss {

// ---- Encoder ---------------------------------------------------------------

namespace {

// Writes one byte, stuffing it if needed. Returns false when out of room.
bool put_stuffed(uint8_t b, uint8_t* out, size_t cap, size_t* n) {
  if (b == FEND || b == FESC) {
    if (*n + 2 > cap) return false;
    out[(*n)++] = FESC;
    out[(*n)++] = (b == FEND) ? TFEND : TFESC;
  } else {
    if (*n + 1 > cap) return false;
    out[(*n)++] = b;
  }
  return true;
}

}  // namespace

uint16_t crc16(const uint8_t* data, size_t len, uint16_t crc) {
  for (size_t i = 0; i < len; ++i) {
    crc ^= static_cast<uint16_t>(data[i]) << 8;
    for (int k = 0; k < 8; ++k) {
      crc = (crc & 0x8000) ? static_cast<uint16_t>((crc << 1) ^ 0x1021)
                           : static_cast<uint16_t>(crc << 1);
    }
  }
  return crc;
}

size_t encode(uint8_t type, const uint8_t* payload, size_t len, uint8_t* out,
              size_t out_cap) {
  if (len > MAX_PAYLOAD) return 0;
  if (len > 0 && payload == nullptr) return 0;
  size_t n = 0;
  if (out_cap < 1) return 0;
  out[n++] = FEND;
  if (!put_stuffed(type, out, out_cap, &n)) return 0;
  for (size_t i = 0; i < len; ++i) {
    if (!put_stuffed(payload[i], out, out_cap, &n)) return 0;
  }
  const uint16_t crc = crc16(payload, len, crc16(&type, 1));
  if (!put_stuffed(static_cast<uint8_t>(crc >> 8), out, out_cap, &n)) return 0;
  if (!put_stuffed(static_cast<uint8_t>(crc & 0xFF), out, out_cap, &n)) return 0;
  if (n + 1 > out_cap) return 0;
  out[n++] = FEND;
  return n;
}

// ---- Decoder ---------------------------------------------------------------

const char* drop_reason(Drop d) {
  switch (d) {
    case Drop::None: return "none";
    case Drop::BadEscape: return "bad escape";
    case Drop::TooLong: return "too long";
    case Drop::UnknownType: return "unknown type";
    case Drop::BadLength: return "bad number length";
    case Drop::BadCrc: return "bad crc";
  }
  return "?";
}

void Decoder::reset() {
  state_ = State::Hunt;
  len_ = 0;
  pending_ = Drop::None;
  last_drop_ = Drop::None;
  last_was_frame_ = false;
}

void Decoder::append(uint8_t b) {
  if (len_ >= MAX_FRAME) {
    pending_ = Drop::TooLong;
    state_ = State::Discard;
    return;
  }
  buf_[len_++] = b;
}

Event Decoder::drop(Drop why) {
  last_drop_ = why;
  ++errors_;
  ++drops_[static_cast<size_t>(why)];
  len_ = 0;
  pending_ = Drop::None;
  state_ = State::Data;  // the FEND that ended this frame opens the next one
  return Event::Dropped;
}

Event Decoder::finish() {
  if (len_ == 0) return Event::None;  // FEND FEND: idle fill, not an error
  // Check the CRC first: if a byte was corrupted, the type and length checks
  // below would be judging garbage.
  if (len_ < 1 + CRC_LEN) return drop(Drop::BadCrc);
  const size_t body = len_ - CRC_LEN;
  const uint16_t got = static_cast<uint16_t>((buf_[body] << 8) | buf_[body + 1]);
  if (crc16(buf_, body) != got) return drop(Drop::BadCrc);
  const uint8_t t = buf_[0];
  if (t != TYPE_STRING && t != TYPE_NUMBER) return drop(Drop::UnknownType);
  if (t == TYPE_NUMBER && body - 1 != NUMBER_LEN) return drop(Drop::BadLength);
  ++frames_;
  // Keep buf_/len_ readable for the caller; feed() clears them next time.
  state_ = State::Data;
  return Event::Frame;
}

Event Decoder::feed(uint8_t b) {
  // A frame handed out by the previous call is consumed now.
  if (last_was_frame_) len_ = 0;
  last_was_frame_ = false;

  switch (state_) {
    case State::Hunt:
      if (b == FEND) {
        len_ = 0;
        state_ = State::Data;
      }
      return Event::None;

    case State::Data:
      if (b == FEND) {
        Event e = finish();
        if (e == Event::Frame) last_was_frame_ = true;
        else len_ = 0;
        return e;
      }
      if (b == FESC) {
        state_ = State::Esc;
        return Event::None;
      }
      append(b);
      return Event::None;

    case State::Esc:
      if (b == TFEND || b == TFESC) {
        state_ = State::Data;
        append(b == TFEND ? FEND : FESC);
        return Event::None;
      }
      if (b == FEND) return drop(Drop::BadEscape);
      pending_ = Drop::BadEscape;
      state_ = State::Discard;
      return Event::None;

    case State::Discard:
      if (b == FEND) return drop(pending_);
      return Event::None;
  }
  return Event::None;
}

// ---- Message helpers -------------------------------------------------------

void put_i64_be(int64_t v, uint8_t out[NUMBER_LEN]) {
  uint64_t u = static_cast<uint64_t>(v);
  for (int i = NUMBER_LEN - 1; i >= 0; --i) {
    out[i] = static_cast<uint8_t>(u & 0xFF);
    u >>= 8;
  }
}

int64_t get_i64_be(const uint8_t in[NUMBER_LEN]) {
  uint64_t u = 0;
  for (size_t i = 0; i < NUMBER_LEN; ++i) u = (u << 8) | in[i];
  return static_cast<int64_t>(u);
}

size_t encode_number(int64_t v, uint8_t* out, size_t out_cap) {
  uint8_t be[NUMBER_LEN];
  put_i64_be(v, be);
  return encode(TYPE_NUMBER, be, NUMBER_LEN, out, out_cap);
}

size_t encode_string(const char* s, size_t len, uint8_t* out, size_t out_cap) {
  return encode(TYPE_STRING, reinterpret_cast<const uint8_t*>(s), len, out,
                out_cap);
}

bool parse_int64(const char* s, size_t len, int64_t* out) {
  if (s == nullptr || len == 0) return false;
  size_t i = 0;
  bool neg = false;
  if (s[0] == '+' || s[0] == '-') {
    neg = (s[0] == '-');
    i = 1;
  }
  if (i == len) return false;
  // Largest magnitude allowed: 2^63 - 1, or 2^63 for a negative number.
  const uint64_t limit =
      neg ? (static_cast<uint64_t>(INT64_MAX) + 1) : static_cast<uint64_t>(INT64_MAX);
  uint64_t mag = 0;
  for (; i < len; ++i) {
    const char c = s[i];
    if (c < '0' || c > '9') return false;
    const uint64_t d = static_cast<uint64_t>(c - '0');
    if (mag > (limit - d) / 10) return false;
    mag = mag * 10 + d;
  }
  if (neg) {
    *out = (mag == static_cast<uint64_t>(INT64_MAX) + 1)
               ? INT64_MIN
               : -static_cast<int64_t>(mag);
  } else {
    *out = static_cast<int64_t>(mag);
  }
  return true;
}

// ---- Phase 2 reply rules ---------------------------------------------------

bool square_plus_five(int64_t n, int64_t* out) {
  int64_t sq;
  if (__builtin_mul_overflow(n, n, &sq)) return false;
  int64_t r;
  if (__builtin_add_overflow(sq, static_cast<int64_t>(5), &r)) return false;
  *out = r;
  return true;
}

namespace {

// Length of the UTF-8 sequence starting at in[i], or 1 if it is not valid.
size_t utf8_len(const uint8_t* in, size_t len, size_t i) {
  const uint8_t c = in[i];
  size_t n;
  if (c < 0x80) return 1;
  else if ((c & 0xE0) == 0xC0) n = 2;
  else if ((c & 0xF0) == 0xE0) n = 3;
  else if ((c & 0xF8) == 0xF0) n = 4;
  else return 1;
  if (i + n > len) return 1;
  for (size_t k = 1; k < n; ++k) {
    if ((in[i + k] & 0xC0) != 0x80) return 1;
  }
  return n;
}

}  // namespace

void reverse_utf8(const uint8_t* in, size_t len, uint8_t* out) {
  size_t i = 0;
  while (i < len) {
    const size_t n = utf8_len(in, len, i);
    for (size_t k = 0; k < n; ++k) out[len - i - n + k] = in[i + k];
    i += n;
  }
}

}  // namespace kiss
