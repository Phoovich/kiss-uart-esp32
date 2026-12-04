// Native unit tests for the KISS codec:  pio test -e native
#include <stdio.h>
#include <string.h>
#include <unity.h>

#include "kiss.h"

using namespace kiss;

void setUp() {}
void tearDown() {}

// Feeds a whole buffer; returns the event of the last byte and counts frames.
static Event feed_all(Decoder& d, const uint8_t* b, size_t n, int* frames = nullptr) {
  Event last = Event::None;
  for (size_t i = 0; i < n; ++i) {
    last = d.feed(b[i]);
    if (last == Event::Frame && frames) ++*frames;
  }
  return last;
}

static void feed_stuffed(Decoder& d, uint8_t b) {
  if (b == FEND) { d.feed(FESC); d.feed(TFEND); }
  else if (b == FESC) { d.feed(FESC); d.feed(TFESC); }
  else d.feed(b);
}

// Feeds FEND <body> <CRC of body> FEND without going through encode(), so
// bodies longer than MAX_PAYLOAD or with any type byte can be built.
// Returns the event of the closing FEND.
static Event feed_body(Decoder& d, const uint8_t* body, size_t n) {
  d.feed(FEND);
  for (size_t i = 0; i < n; ++i) feed_stuffed(d, body[i]);
  const uint16_t crc = crc16(body, n);
  feed_stuffed(d, static_cast<uint8_t>(crc >> 8));
  feed_stuffed(d, static_cast<uint8_t>(crc & 0xFF));
  return d.feed(FEND);
}

// ---- CRC -------------------------------------------------------------------

void test_crc16_check_value() {
  const uint8_t s[] = {'1', '2', '3', '4', '5', '6', '7', '8', '9'};
  TEST_ASSERT_EQUAL_HEX16(0x29B1, crc16(s, sizeof s));
  TEST_ASSERT_EQUAL_HEX16(0xFFFF, crc16(s, 0));
}

void test_corrupted_byte_is_dropped_as_bad_crc_and_recovers() {
  uint8_t wire[MAX_ENCODED];
  size_t n = encode_string("hello", 5, wire, sizeof wire);
  wire[2] ^= 0x20;  // 'h' -> 'H' on the wire
  Decoder d;
  TEST_ASSERT_EQUAL(Event::Dropped, feed_all(d, wire, n));
  TEST_ASSERT_EQUAL(Drop::BadCrc, d.last_drop());
  TEST_ASSERT_EQUAL_UINT32(1, d.drops(Drop::BadCrc));

  n = encode_string("ok", 2, wire, sizeof wire);
  TEST_ASSERT_EQUAL(Event::Frame, feed_all(d, wire + 1, n - 1));
  TEST_ASSERT_EQUAL_UINT(2, d.length());
  TEST_ASSERT_EQUAL_MEMORY("ok", d.payload(), 2);
}

void test_every_single_bit_flip_is_caught() {
  // Flip each bit of type + payload + CRC in turn; CRC-16 catches all of them.
  const uint8_t payload[] = {'K', 'I', 'S', 'S', 0xC0, 0xDB, 0x00, 0xFF};
  uint8_t body[1 + sizeof payload + CRC_LEN];
  body[0] = TYPE_STRING;
  memcpy(body + 1, payload, sizeof payload);
  const uint16_t crc = crc16(body, 1 + sizeof payload);
  body[1 + sizeof payload] = static_cast<uint8_t>(crc >> 8);
  body[2 + sizeof payload] = static_cast<uint8_t>(crc & 0xFF);

  Decoder d;
  for (size_t i = 0; i < sizeof body; ++i) {
    for (int bit = 0; bit < 8; ++bit) {
      d.feed(FEND);
      for (size_t k = 0; k < sizeof body; ++k) {
        feed_stuffed(d, k == i ? static_cast<uint8_t>(body[k] ^ (1u << bit)) : body[k]);
      }
      TEST_ASSERT_EQUAL(Event::Dropped, d.feed(FEND));
      TEST_ASSERT_EQUAL(Drop::BadCrc, d.last_drop());
    }
  }
  TEST_ASSERT_EQUAL_UINT32(sizeof body * 8, d.drops(Drop::BadCrc));
  TEST_ASSERT_EQUAL_UINT32(0, d.frames());
}

void test_frame_too_short_for_crc_is_dropped() {
  const uint8_t wire[] = {0xC0, 0x00, 'x', 0xC0};  // pre-CRC format
  Decoder d;
  TEST_ASSERT_EQUAL(Event::Dropped, feed_all(d, wire, sizeof wire));
  TEST_ASSERT_EQUAL(Drop::BadCrc, d.last_drop());
}

// ---- Encoder ---------------------------------------------------------------

// The worked example from the abstract: 192 as a number frame.
void test_encode_number_192_matches_abstract() {
  // CRC is 0x92C0, so its low byte is stuffed as well.
  const uint8_t expect[] = {0xC0, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                            0x00, 0xDB, 0xDC, 0x92, 0xDB, 0xDC, 0xC0};
  uint8_t out[MAX_ENCODED];
  size_t n = encode_number(192, out, sizeof out);
  TEST_ASSERT_EQUAL_UINT(sizeof expect, n);
  TEST_ASSERT_EQUAL_HEX8_ARRAY(expect, out, n);
}

void test_encode_string_plain() {
  const uint8_t expect[] = {0xC0, 0x00, 'h', 'i', 0xB3, 0x90, 0xC0};
  uint8_t out[16];
  size_t n = encode_string("hi", 2, out, sizeof out);
  TEST_ASSERT_EQUAL_UINT(sizeof expect, n);
  TEST_ASSERT_EQUAL_HEX8_ARRAY(expect, out, n);
}

void test_encode_stuffs_fend_and_fesc() {
  const uint8_t payload[] = {0xC0, 0xDB, 0xDC, 0xDD};
  const uint8_t expect[] = {0xC0, 0x00, 0xDB, 0xDC, 0xDB, 0xDD,
                            0xDC, 0xDD, 0x7D, 0x57, 0xC0};
  uint8_t out[16];
  size_t n = encode(TYPE_STRING, payload, sizeof payload, out, sizeof out);
  TEST_ASSERT_EQUAL_UINT(sizeof expect, n);
  TEST_ASSERT_EQUAL_HEX8_ARRAY(expect, out, n);
}

void test_encode_empty_string() {
  const uint8_t expect[] = {0xC0, 0x00, 0xE1, 0xF0, 0xC0};
  uint8_t out[8];
  size_t n = encode_string("", 0, out, sizeof out);
  TEST_ASSERT_EQUAL_UINT(5, n);
  TEST_ASSERT_EQUAL_HEX8_ARRAY(expect, out, n);
}

void test_encode_rejects_too_long_payload() {
  static uint8_t payload[MAX_PAYLOAD + 1];
  static uint8_t out[MAX_ENCODED + 8];
  TEST_ASSERT_EQUAL_UINT(0, encode(TYPE_STRING, payload, MAX_PAYLOAD + 1, out, sizeof out));
  TEST_ASSERT_NOT_EQUAL(0, encode(TYPE_STRING, payload, MAX_PAYLOAD, out, sizeof out));
}

void test_encode_rejects_small_buffer() {
  const uint8_t payload[] = {0xC0};  // needs 7 bytes: C0 00 DB DC C4 43 C0
  uint8_t out[7];
  TEST_ASSERT_EQUAL_UINT(0, encode(TYPE_STRING, payload, 1, out, 6));
  TEST_ASSERT_EQUAL_UINT(7, encode(TYPE_STRING, payload, 1, out, 7));
}

void test_worst_case_fits_max_encoded() {
  static uint8_t payload[MAX_PAYLOAD];
  memset(payload, 0xC0, sizeof payload);
  static uint8_t out[MAX_ENCODED];
  // Type 0x00 and this CRC are not stuffed, so this is 3 bytes under the bound.
  TEST_ASSERT_EQUAL_UINT(MAX_ENCODED - 3,
                         encode(TYPE_STRING, payload, sizeof payload, out, sizeof out));
}

// ---- Round trips -----------------------------------------------------------

void test_roundtrip_every_byte_value() {
  // 0..254 in one frame (255 = MAX_PAYLOAD bytes), then 255 in a second one.
  static uint8_t payload[MAX_PAYLOAD];
  for (size_t i = 0; i < MAX_PAYLOAD; ++i) payload[i] = static_cast<uint8_t>(i);
  static uint8_t wire[MAX_ENCODED];
  size_t n = encode(TYPE_STRING, payload, sizeof payload, wire, sizeof wire);
  TEST_ASSERT_NOT_EQUAL(0, n);

  Decoder d;
  TEST_ASSERT_EQUAL(Event::Frame, feed_all(d, wire, n));
  TEST_ASSERT_EQUAL_HEX8(TYPE_STRING, d.type());
  TEST_ASSERT_EQUAL_UINT(sizeof payload, d.length());
  TEST_ASSERT_EQUAL_HEX8_ARRAY(payload, d.payload(), sizeof payload);

  const uint8_t ff = 0xFF;
  n = encode(TYPE_STRING, &ff, 1, wire, sizeof wire);
  TEST_ASSERT_EQUAL(Event::Frame, feed_all(d, wire, n));
  TEST_ASSERT_EQUAL_UINT(1, d.length());
  TEST_ASSERT_EQUAL_HEX8(0xFF, d.payload()[0]);
  TEST_ASSERT_EQUAL_UINT32(0, d.errors());
}

void test_roundtrip_numbers() {
  const int64_t values[] = {0, 1, -1, 192, 0xC0DB, -192, INT64_MAX, INT64_MIN,
                            static_cast<int64_t>(0xC0C0C0C0C0C0C0C0ULL)};
  Decoder d;
  for (int64_t v : values) {
    uint8_t wire[MAX_ENCODED];
    size_t n = encode_number(v, wire, sizeof wire);
    TEST_ASSERT_EQUAL(Event::Frame, feed_all(d, wire, n));
    TEST_ASSERT_EQUAL_HEX8(TYPE_NUMBER, d.type());
    TEST_ASSERT_EQUAL_UINT(NUMBER_LEN, d.length());
    TEST_ASSERT_TRUE(v == get_i64_be(d.payload()));
  }
}

void test_back_to_back_frames_share_fend() {
  // C0 00 'a' crc C0 00 'b' crc C0: the middle FEND closes one frame and
  // opens the next.
  uint8_t wire[32];
  size_t n = encode_string("a", 1, wire, sizeof wire);
  n += encode_string("b", 1, wire + n - 1, sizeof wire - n) - 1;
  Decoder d;
  int frames = 0;
  char got[3] = {0};
  for (size_t i = 0; i < n; ++i) {
    if (d.feed(wire[i]) == Event::Frame) got[frames++] = static_cast<char>(d.payload()[0]);
  }
  TEST_ASSERT_EQUAL_INT(2, frames);
  TEST_ASSERT_EQUAL_STRING("ab", got);
}

void test_many_frames_streamed() {
  Decoder d;
  int frames = 0;
  for (int i = 0; i < 50; ++i) {
    uint8_t wire[MAX_ENCODED];
    char text[32];
    int len = snprintf(text, sizeof text, "msg %d \xC0\xDB", i);
    size_t n = encode_string(text, static_cast<size_t>(len), wire, sizeof wire);
    for (size_t k = 0; k < n; ++k) {
      if (d.feed(wire[k]) == Event::Frame) {
        ++frames;
        TEST_ASSERT_EQUAL_UINT(static_cast<size_t>(len), d.length());
        TEST_ASSERT_EQUAL_MEMORY(text, d.payload(), len);
      }
    }
  }
  TEST_ASSERT_EQUAL_INT(50, frames);
}

// ---- Decoder edge cases ----------------------------------------------------

void test_garbage_before_first_fend_is_ignored() {
  uint8_t wire[32] = {'x', 0xDB, 0x00, 0x42};
  size_t n = 4 + encode_string("ok", 2, wire + 4, sizeof wire - 4);
  Decoder d;
  int frames = 0;
  feed_all(d, wire, n, &frames);
  TEST_ASSERT_EQUAL_INT(1, frames);
  TEST_ASSERT_EQUAL_UINT(2, d.length());
  TEST_ASSERT_EQUAL_UINT32(0, d.errors());
}

void test_empty_frames_are_idle_not_errors() {
  const uint8_t wire[] = {0xC0, 0xC0, 0xC0, 0xC0};
  Decoder d;
  int frames = 0;
  feed_all(d, wire, sizeof wire, &frames);
  TEST_ASSERT_EQUAL_INT(0, frames);
  TEST_ASSERT_EQUAL_UINT32(0, d.errors());
}

void test_bad_escape_then_data_drops_at_fend() {
  // DB 41 is not a valid escape: discard until FEND, then the next frame works.
  uint8_t wire[32] = {0xC0, 0x00, 'a', 0xDB, 0x41, 'z'};
  size_t n = 6 + encode_string("b", 1, wire + 6, sizeof wire - 6);
  Decoder d;
  Event e[32];
  for (size_t i = 0; i < n; ++i) e[i] = d.feed(wire[i]);
  TEST_ASSERT_EQUAL(Event::Dropped, e[6]);
  TEST_ASSERT_EQUAL(Drop::BadEscape, d.last_drop());
  TEST_ASSERT_EQUAL(Event::Frame, e[n - 1]);
  TEST_ASSERT_EQUAL_UINT8('b', d.payload()[0]);
  TEST_ASSERT_EQUAL_UINT32(1, d.errors());
}

void test_fesc_then_fend_drops_and_opens_next_frame() {
  // The FEND at index 4 both ends the bad frame and opens the next one.
  uint8_t wire[32] = {0xC0, 0x00, 'a', 0xDB};
  size_t n = 4 + encode_string("b", 1, wire + 4, sizeof wire - 4);
  Decoder d;
  Event e[32];
  for (size_t i = 0; i < n; ++i) e[i] = d.feed(wire[i]);
  TEST_ASSERT_EQUAL(Event::Dropped, e[4]);
  TEST_ASSERT_EQUAL(Drop::BadEscape, d.last_drop());
  TEST_ASSERT_EQUAL(Event::Frame, e[n - 1]);
  TEST_ASSERT_EQUAL_UINT8('b', d.payload()[0]);
}

// type + payload_len x 'x', with a correct CRC.
static Event feed_raw_frame(Decoder& d, uint8_t type, size_t payload_len) {
  static uint8_t body[MAX_FRAME + 8];
  body[0] = type;
  memset(body + 1, 'x', payload_len);
  return feed_body(d, body, 1 + payload_len);
}

void test_exactly_max_frame_is_accepted() {
  Decoder d;
  TEST_ASSERT_EQUAL(Event::Frame, feed_raw_frame(d, TYPE_STRING, MAX_PAYLOAD));
  TEST_ASSERT_EQUAL_UINT(MAX_PAYLOAD, d.length());
}

void test_too_long_frame_is_dropped_and_recovers() {
  Decoder d;
  TEST_ASSERT_EQUAL(Event::Dropped, feed_raw_frame(d, TYPE_STRING, MAX_PAYLOAD + 1));
  TEST_ASSERT_EQUAL(Drop::TooLong, d.last_drop());
  // The FEND that ended the long frame opened a new one.
  uint8_t wire[16];
  size_t n = encode_string("k", 1, wire, sizeof wire);
  TEST_ASSERT_EQUAL(Event::Frame, feed_all(d, wire + 1, n - 1));
  TEST_ASSERT_EQUAL_UINT(1, d.length());
}

void test_too_long_via_escaped_byte() {
  Decoder d;
  d.feed(FEND);
  d.feed(TYPE_STRING);
  for (size_t i = 0; i < MAX_FRAME - 1; ++i) d.feed('x');
  d.feed(FESC);
  d.feed(TFEND);  // decoded byte MAX_FRAME + 1
  TEST_ASSERT_EQUAL(Event::Dropped, d.feed(FEND));
  TEST_ASSERT_EQUAL(Drop::TooLong, d.last_drop());
}

void test_unknown_type_is_dropped() {
  Decoder d;
  TEST_ASSERT_EQUAL(Event::Dropped, feed_raw_frame(d, 0x20, 3));
  TEST_ASSERT_EQUAL(Drop::UnknownType, d.last_drop());
  // A command frame (low nibble != 0) is also unknown here.
  TEST_ASSERT_EQUAL(Event::Dropped, feed_raw_frame(d, 0x01, 1));
  TEST_ASSERT_EQUAL_UINT32(2, d.errors());
}

void test_number_with_wrong_length_is_dropped() {
  Decoder d;
  TEST_ASSERT_EQUAL(Event::Dropped, feed_raw_frame(d, TYPE_NUMBER, 7));
  TEST_ASSERT_EQUAL(Drop::BadLength, d.last_drop());
  TEST_ASSERT_EQUAL(Event::Dropped, feed_raw_frame(d, TYPE_NUMBER, 9));
  TEST_ASSERT_EQUAL(Event::Dropped, feed_raw_frame(d, TYPE_NUMBER, 0));
  TEST_ASSERT_EQUAL(Event::Frame, feed_raw_frame(d, TYPE_NUMBER, 8));
}

void test_drop_reason_strings() {
  TEST_ASSERT_EQUAL_STRING("bad escape", drop_reason(Drop::BadEscape));
  TEST_ASSERT_EQUAL_STRING("too long", drop_reason(Drop::TooLong));
  TEST_ASSERT_EQUAL_STRING("unknown type", drop_reason(Drop::UnknownType));
  TEST_ASSERT_EQUAL_STRING("bad crc", drop_reason(Drop::BadCrc));
}

// ---- parse_int64 -----------------------------------------------------------

static bool parse(const char* s, int64_t* v) { return parse_int64(s, strlen(s), v); }

void test_parse_int64_accepts_numbers() {
  int64_t v;
  TEST_ASSERT_TRUE(parse("192", &v));  TEST_ASSERT_TRUE(v == 192);
  TEST_ASSERT_TRUE(parse("-42", &v));  TEST_ASSERT_TRUE(v == -42);
  TEST_ASSERT_TRUE(parse("+7", &v));   TEST_ASSERT_TRUE(v == 7);
  TEST_ASSERT_TRUE(parse("0", &v));    TEST_ASSERT_TRUE(v == 0);
  TEST_ASSERT_TRUE(parse("9223372036854775807", &v));  TEST_ASSERT_TRUE(v == INT64_MAX);
  TEST_ASSERT_TRUE(parse("-9223372036854775808", &v)); TEST_ASSERT_TRUE(v == INT64_MIN);
}

void test_parse_int64_rejects_non_numbers() {
  int64_t v;
  TEST_ASSERT_FALSE(parse("", &v));
  TEST_ASSERT_FALSE(parse("-", &v));
  TEST_ASSERT_FALSE(parse("12a", &v));
  TEST_ASSERT_FALSE(parse(" 1", &v));
  TEST_ASSERT_FALSE(parse("1.5", &v));
  TEST_ASSERT_FALSE(parse("hello", &v));
  TEST_ASSERT_FALSE(parse("9223372036854775808", &v));
  TEST_ASSERT_FALSE(parse("-9223372036854775809", &v));
}

// ---- Phase 2 rules ---------------------------------------------------------

void test_square_plus_five() {
  int64_t r;
  TEST_ASSERT_TRUE(square_plus_five(3, &r));  TEST_ASSERT_TRUE(r == 14);
  TEST_ASSERT_TRUE(square_plus_five(-3, &r)); TEST_ASSERT_TRUE(r == 14);
  TEST_ASSERT_TRUE(square_plus_five(0, &r));  TEST_ASSERT_TRUE(r == 5);
  TEST_ASSERT_TRUE(square_plus_five(3037000499LL, &r));
  TEST_ASSERT_TRUE(r == 9223372030926249006LL);
  TEST_ASSERT_FALSE(square_plus_five(3037000500LL, &r));
  TEST_ASSERT_FALSE(square_plus_five(INT64_MIN, &r));
}

static void check_reverse(const char* in, const char* expect) {
  size_t n = strlen(in);
  char out[64] = {0};
  reverse_utf8(reinterpret_cast<const uint8_t*>(in), n, reinterpret_cast<uint8_t*>(out));
  TEST_ASSERT_EQUAL_STRING(expect, out);
}

void test_reverse_ascii() {
  check_reverse("hello", "olleh");
  check_reverse("a", "a");
  check_reverse("", "");
}

void test_reverse_keeps_utf8_characters_whole() {
  check_reverse("\xE0\xB8\x81\xE0\xB8\x82\xE0\xB8\x84",   // "กขค"
                "\xE0\xB8\x84\xE0\xB8\x82\xE0\xB8\x81");  // "คขก"
  check_reverse("a\xC3\xA9z", "z\xC3\xA9" "a");           // "aéz" -> "zéa"
}

void test_reverse_invalid_utf8_is_bytewise() {
  check_reverse("a\xE0\xB8z", "z\xB8\xE0" "a");  // truncated sequence
}

int main(int, char**) {
  UNITY_BEGIN();
  RUN_TEST(test_crc16_check_value);
  RUN_TEST(test_corrupted_byte_is_dropped_as_bad_crc_and_recovers);
  RUN_TEST(test_every_single_bit_flip_is_caught);
  RUN_TEST(test_frame_too_short_for_crc_is_dropped);
  RUN_TEST(test_encode_number_192_matches_abstract);
  RUN_TEST(test_encode_string_plain);
  RUN_TEST(test_encode_stuffs_fend_and_fesc);
  RUN_TEST(test_encode_empty_string);
  RUN_TEST(test_encode_rejects_too_long_payload);
  RUN_TEST(test_encode_rejects_small_buffer);
  RUN_TEST(test_worst_case_fits_max_encoded);
  RUN_TEST(test_roundtrip_every_byte_value);
  RUN_TEST(test_roundtrip_numbers);
  RUN_TEST(test_back_to_back_frames_share_fend);
  RUN_TEST(test_many_frames_streamed);
  RUN_TEST(test_garbage_before_first_fend_is_ignored);
  RUN_TEST(test_empty_frames_are_idle_not_errors);
  RUN_TEST(test_bad_escape_then_data_drops_at_fend);
  RUN_TEST(test_fesc_then_fend_drops_and_opens_next_frame);
  RUN_TEST(test_exactly_max_frame_is_accepted);
  RUN_TEST(test_too_long_frame_is_dropped_and_recovers);
  RUN_TEST(test_too_long_via_escaped_byte);
  RUN_TEST(test_unknown_type_is_dropped);
  RUN_TEST(test_number_with_wrong_length_is_dropped);
  RUN_TEST(test_drop_reason_strings);
  RUN_TEST(test_parse_int64_accepts_numbers);
  RUN_TEST(test_parse_int64_rejects_non_numbers);
  RUN_TEST(test_square_plus_five);
  RUN_TEST(test_reverse_ascii);
  RUN_TEST(test_reverse_keeps_utf8_characters_whole);
  RUN_TEST(test_reverse_invalid_utf8_is_bytewise);
  return UNITY_END();
}
