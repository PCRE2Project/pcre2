/*
Standalone UTF-8 microbenchmark. No PCRE2 library or generated headers required:

  cc -std=c99 -O3 -Wall -Wextra -o utf8-bench maint/utf8-bench.c
  ./utf8-bench --self-test
  ./utf8-bench > samples.jsonl
  ./utf8-bench --profile three explicit_novalid count 100

Use RunUtf8Benchmark.py to build the compiler/optimization matrix and plot it.
The eleven corpora and three consumers follow the original benchmark plan.
"count" counts successful scalars, not boolean validity; trusted input needs no
sentinel comparison. "call" uses the proposed
out-of-line arithmetic with +1 to avoid an absorbing zero accumulator.

Unchecked decoders require complete, valid UTF-8 and a scalar-aligned pointer.
Checked decoders return UINT32_MAX and consume the maximal potentially valid
prefix, or one byte for an invalid starter. Noncharacters and NUL are accepted.

The DFA uses Hoehrmann's byte-class / premultiplied-state design:
https://bjoern.hoehrmann.de/utf-8/decoder/dfa/
The transition rows below are ordered by remaining length and restricted second
byte, and both DFA variants have an ASCII fast path. The unchecked variant still
uses the same validity-encoding table, but omits bounds and rejection handling.

SplitMix64, with rejection sampling for bounded draws, generates the corpora.
FNV-1a is used only for reproducible input fingerprints, not as a PRNG.
Mixture percentages and the 1/8 noise probability are per generation event.

Output is JSON Lines: one configuration record, eleven corpus records, and
96 * samples timing records by default (318 with optimization candidates).
Every corpus is checked against an independent
interval-based oracle before timing. Work is never timed under sanitizers.
Compile with -DUTF8_BENCH_VARIANTS to include optimization candidates alongside
the unchanged baseline kernels. The configuration record lists all variants.
Candidates are intentionally not universal replacements: the shift and switch
forms can trade predictable branches for slower pointer dependencies, while
combined checks and unrolling trade code size/recovery work for a shorter
valid-input path. The expanded DFA costs 4608 additional bytes of table storage.
*/

#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <inttypes.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define BAD           UINT32_MAX
#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))
#define NOINLINE      __attribute__((noinline))
#define INLINE        static inline __attribute__((always_inline))

typedef uint32_t (*decoder_fn)(const uint8_t **, const uint8_t *);
typedef uint32_t (*kernel_fn)(const uint8_t *, const uint8_t *);

static volatile uint32_t sink;

static void
fail(const char *message)
{
  fprintf(stderr, "utf8-bench: %s\n", message);
  exit(EXIT_FAILURE);
}

static uint64_t
random64(uint64_t *state)
{
  uint64_t z = (*state += UINT64_C(0x9e3779b97f4a7c15));
  z = (z ^ (z >> 30)) * UINT64_C(0xbf58476d1ce4e5b9);
  z = (z ^ (z >> 27)) * UINT64_C(0x94d049bb133111eb);
  return z ^ (z >> 31);
}

static uint32_t
bounded(uint64_t *state, uint32_t bound)
{
  uint64_t threshold = (UINT64_C(0) - bound) % bound;
  uint64_t value;
  do
    value = random64(state);
  while (value < threshold);
  return (uint32_t)(value % bound);
}

INLINE uint32_t
explicit_trusted(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t c = *p++;
  (void)end;
  if (c >= 0x80)
  {
    if ((c & 0x20u) == 0)
      c = ((c & 0x1fu) << 6) | (*p++ & 0x3fu);
    else if ((c & 0x10u) == 0)
    {
      c = ((c & 0x0fu) << 12) | ((p[0] & 0x3fu) << 6) | (p[1] & 0x3fu);
      p += 2;
    }
    else
    {
      c = ((c & 7u) << 18) | ((p[0] & 0x3fu) << 12) | ((p[1] & 0x3fu) << 6) | (p[2] & 0x3fu);
      p += 3;
    }
  }
  *ptr = p;
  return c;
}

static NOINLINE uint32_t
truncated(const uint8_t **ptr, const uint8_t *end, uint32_t lo, uint32_t hi)
{
  const uint8_t *p = *ptr;
  while (p < end && *p >= lo && *p <= hi)
  {
    p++;
    lo = 0x80;
    hi = 0xbf;
  }
  *ptr = p;
  return BAD;
}

INLINE uint32_t
explicit_checked(const uint8_t **ptr, const uint8_t *end)
{
  uint32_t c = *(*ptr)++;
  const uint8_t *p = *ptr;
  if (c < 0x80)
    return c;
  if (c < 0xc2 || c > 0xf4)
    return BAD;
  if (c < 0xe0)
  {
    if (p == end || (p[0] & 0xc0u) != 0x80)
      return BAD;
    *ptr = p + 1;
    return ((c & 0x1fu) << 6) | (p[0] & 0x3fu);
  }
  if (c < 0xf0)
  {
    uint32_t lo = c == 0xe0 ? 0xa0 : 0x80;
    uint32_t hi = c == 0xed ? 0x9f : 0xbf;
    if ((size_t)(end - p) < 2)
      return truncated(ptr, end, lo, hi);
    if (p[0] < lo || p[0] > hi)
      return BAD;
    *ptr = p + 1;
    if ((p[1] & 0xc0u) != 0x80)
      return BAD;
    *ptr = p + 2;
    return ((c & 0x0fu) << 12) | ((p[0] & 0x3fu) << 6) | (p[1] & 0x3fu);
  }
  {
    uint32_t lo = c == 0xf0 ? 0x90 : 0x80;
    uint32_t hi = c == 0xf4 ? 0x8f : 0xbf;
    if ((size_t)(end - p) < 3)
      return truncated(ptr, end, lo, hi);
    if (p[0] < lo || p[0] > hi)
      return BAD;
    *ptr = p + 1;
    if ((p[1] & 0xc0u) != 0x80)
      return BAD;
    *ptr = p + 2;
    if ((p[2] & 0xc0u) != 0x80)
      return BAD;
    *ptr = p + 3;
    return ((c & 7u) << 18) | ((p[0] & 0x3fu) << 12) | ((p[1] & 0x3fu) << 6) | (p[2] & 0x3fu);
  }
}

#define SIXTEEN(x) x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x

/* Classes also select the initial payload mask (0xff >> class). */
static const uint8_t byte_class[256] = {
  SIXTEEN(0), SIXTEEN(0), SIXTEEN(0), SIXTEEN(0), SIXTEEN(0), SIXTEEN(0), SIXTEEN(0), SIXTEEN(0),
  SIXTEEN(1), SIXTEEN(9), SIXTEEN(7), SIXTEEN(7), 8,          8,          2,          2,
  2,          2,          2,          2,          2,          2,          2,          2,
  2,          2,          2,          2,          SIXTEEN(2), 10,         3,          3,
  3,          3,          3,          3,          3,          3,          3,          3,
  3,          3,          4,          3,          3,          11,         6,          6,
  6,          5,          8,          8,          8,          8,          8,          8,
  8,          8,          8,          8,          8
};
#undef SIXTEEN

enum {
  ACCEPT = 0,
  ONE = 12,
  TWO = 24,
  THREE = 36,
  E0 = 48,
  ED = 60,
  F0 = 72,
  F4 = 84,
  REJECT = 96
};

#define X REJECT
static const uint8_t transitions[9 * 12] = {
  ACCEPT, X,      ONE, TWO,    ED, F4, THREE, X,   X, X,   E0, F0, X, ACCEPT, X, X,   X, X,
  X,      ACCEPT, X,   ACCEPT, X,  X,  X,     ONE, X, X,   X,  X,  X, ONE,    X, ONE, X, X,
  X,      TWO,    X,   X,      X,  X,  X,     TWO, X, TWO, X,  X,  X, X,      X, X,   X, X,
  X,      ONE,    X,   X,      X,  X,  X,     ONE, X, X,   X,  X,  X, X,      X, ONE, X, X,
  X,      X,      X,   X,      X,  X,  X,     TWO, X, TWO, X,  X,  X, TWO,    X, X,   X, X,
  X,      X,      X,   X,      X,  X,  X,     X,   X, X,   X,  X,  X, X,      X, X,   X, X
};
#undef X

INLINE uint32_t
machine_trusted(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t c = *p++;
  (void)end;
  if (c >= 0x80)
  {
    uint32_t type = byte_class[c];
    uint32_t state = transitions[type];
    c &= 0xffu >> type;
    do
    {
      uint32_t b = *p++;
      c = (c << 6) | (b & 0x3fu);
      state = transitions[state + byte_class[b]];
    } while (state != ACCEPT);
  }
  *ptr = p;
  return c;
}

INLINE uint32_t
machine_checked(const uint8_t **ptr, const uint8_t *end)
{
  uint32_t c = *(*ptr)++;
  if (c >= 0x80)
  {
    uint32_t type = byte_class[c];
    uint32_t state = transitions[type];
    if (state == REJECT)
      return BAD;
    c &= 0xffu >> type;
    do
    {
      uint32_t b;
      if (*ptr == end)
        return BAD;
      b = **ptr;
      state = transitions[state + byte_class[b]];
      if (state == REJECT)
        return BAD;
      ++*ptr;
      c = (c << 6) | (b & 0x3fu);
    } while (state != ACCEPT);
  }
  return c;
}

#ifdef UTF8_BENCH_VARIANTS
INLINE uint32_t
explicit_trusted_branch(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t c = p[0];
  (void)end;
  if (c < 0x80)
  {
    *ptr = p + 1;
    return c;
  }
  if (c < 0xe0)
  {
    *ptr = p + 2;
    return ((c & 0x1fu) << 6) | (p[1] & 0x3fu);
  }
  if (__builtin_expect(c < 0xf0, 1))
  {
    *ptr = p + 3;
    return ((c & 0x0fu) << 12) | ((p[1] & 0x3fu) << 6) | (p[2] & 0x3fu);
  }
  *ptr = p + 4;
  return ((c & 7u) << 18) | ((p[1] & 0x3fu) << 12) | ((p[2] & 0x3fu) << 6) | (p[3] & 0x3fu);
}

INLINE uint32_t
explicit_trusted_shift(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t c = p[0];
  (void)end;
  if (c < 0x80)
  {
    *ptr = p + 1;
    return c;
  }
  /* For leading nibbles C/D/E/F, the two-bit fields encode length minus one. */
  *ptr = p + 1 + ((0xe5u >> ((c >> 3) & 6u)) & 3u);
  if (c < 0xe0)
    return ((c & 0x1fu) << 6) | (p[1] & 0x3fu);
  if (c < 0xf0)
    return ((c & 0x0fu) << 12) | ((p[1] & 0x3fu) << 6) | (p[2] & 0x3fu);
  return ((c & 7u) << 18) | ((p[1] & 0x3fu) << 12) | ((p[2] & 0x3fu) << 6) | (p[3] & 0x3fu);
}

INLINE uint32_t
explicit_trusted_switch(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t c = p[0];
  (void)end;
  if (c < 0x80)
  {
    *ptr = p + 1;
    return c;
  }
  switch (c >> 4)
  {
  case 0xc:
  case 0xd:
    *ptr = p + 2;
    return (c << 6) + p[1] - 0x3080u;
  case 0xe:
    *ptr = p + 3;
    return (c << 12) + ((uint32_t)p[1] << 6) + p[2] - 0xe2080u;
  default:
    *ptr = p + 4;
    return (c << 18) + ((uint32_t)p[1] << 12) + ((uint32_t)p[2] << 6) + p[3] - 0x3c82080u;
  }
}

static NOINLINE uint32_t
recover_explicit(const uint8_t **ptr, const uint8_t *end)
{
  return explicit_checked(ptr, end);
}

INLINE uint32_t
explicit_checked_combined(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t c = p[0];
  if (c < 0x80)
  {
    *ptr = p + 1;
    return c;
  }
  if (c - 0xc2u > 0xf4u - 0xc2u)
  {
    *ptr = p + 1;
    return BAD;
  }
  if (c < 0xe0)
  {
    if (end - p < 2)
      return recover_explicit(ptr, end);
    if ((p[1] & 0xc0u) != 0x80)
      return recover_explicit(ptr, end);
    *ptr = p + 2;
    return ((c & 0x1fu) << 6) | (p[1] & 0x3fu);
  }
  if (c < 0xf0)
  {
    uint32_t b1, b2, lo = c == 0xe0 ? 0xa0 : 0x80, hi = c == 0xed ? 0x9f : 0xbf;
    if (end - p < 3)
      return recover_explicit(ptr, end);
    b1 = p[1];
    b2 = p[2];
    if ((b1 - lo > hi - lo) | ((b2 & 0xc0u) != 0x80))
      return recover_explicit(ptr, end);
    *ptr = p + 3;
    return ((c & 0x0fu) << 12) | ((b1 & 0x3fu) << 6) | (b2 & 0x3fu);
  }
  {
    uint32_t b1, b2, b3, lo = c == 0xf0 ? 0x90 : 0x80, hi = c == 0xf4 ? 0x8f : 0xbf;
    if (end - p < 4)
      return recover_explicit(ptr, end);
    b1 = p[1];
    b2 = p[2];
    b3 = p[3];
    if ((b1 - lo > hi - lo) | (((b2 ^ 0x80u) | (b3 ^ 0x80u)) & 0xc0u))
      return recover_explicit(ptr, end);
    *ptr = p + 4;
    return ((c & 7u) << 18) | ((b1 & 0x3fu) << 12) | ((b2 & 0x3fu) << 6) | (b3 & 0x3fu);
  }
}

static NOINLINE size_t
invalid_prefix_length(const uint8_t *p, const uint8_t *end)
{
  const uint8_t *next = p;
  (void)explicit_checked(&next, end);
  return (size_t)(next - p);
}

INLINE uint32_t
explicit_checked_scalar(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t c = p[0], value, bad;
  if (c < 0x80)
  {
    *ptr = p + 1;
    return c;
  }
  if (c - 0xc2u > 0xf4u - 0xc2u)
  {
    *ptr = p + 1;
    return BAD;
  }
  if (c < 0xe0)
  {
    if (end - p < 2)
      goto INVALID;
    if ((p[1] & 0xc0u) != 0x80)
      goto INVALID;
    *ptr = p + 2;
    return (c << 6) + p[1] - 0x3080u;
  }
  if (c < 0xf0)
  {
    uint32_t b1, b2;
    if (end - p < 3)
      goto INVALID;
    b1 = p[1];
    b2 = p[2];
    value = (c << 12) + (b1 << 6) + b2 - 0xe2080u;
    bad = ((b1 ^ 0x80u) | (b2 ^ 0x80u)) & 0xc0u;
    if (bad | (value < 0x800) | (value - 0xd800u < 0x800))
      goto INVALID;
    *ptr = p + 3;
    return value;
  }
  {
    uint32_t b1, b2, b3;
    if (end - p < 4)
      goto INVALID;
    b1 = p[1];
    b2 = p[2];
    b3 = p[3];
    value = (c << 18) + (b1 << 12) + (b2 << 6) + b3 - 0x3c82080u;
    bad = ((b1 ^ 0x80u) | (b2 ^ 0x80u) | (b3 ^ 0x80u)) & 0xc0u;
    if (bad | (value - 0x10000u > 0xfffff))
      goto INVALID;
    *ptr = p + 4;
    return value;
  }
INVALID:
  *ptr = p + invalid_prefix_length(p, end);
  return BAD;
}

/* Expand byte classes outside timing: one dependent table load per byte rather
than class + transition loads. States are pre-multiplied by 256, not 12. */
static uint16_t direct_transitions[9 * 256];

static void
init_direct_transitions(void)
{
  for (unsigned state = 0; state < 9; state++)
    for (unsigned byte = 0; byte < 256; byte++)
      direct_transitions[state * 256 + byte] =
          (uint16_t)(transitions[state * 12 + byte_class[byte]] / 12 * 256);
}

INLINE uint32_t
machine_trusted_direct(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t c = *p++;
  (void)end;
  if (c >= 0x80)
  {
    uint32_t state = direct_transitions[c];
    c &= 0xffu >> byte_class[c];
    do
    {
      uint32_t b = *p++;
      c = (c << 6) | (b & 0x3fu);
      state = direct_transitions[state + b];
    } while (state != ACCEPT);
  }
  *ptr = p;
  return c;
}

INLINE uint32_t
machine_checked_direct(const uint8_t **ptr, const uint8_t *end)
{
  uint32_t c = *(*ptr)++;
  if (c >= 0x80)
  {
    uint32_t state = direct_transitions[c];
    if (state == 8 * 256)
      return BAD;
    c &= 0xffu >> byte_class[c];
    do
    {
      uint32_t b;
      if (*ptr == end)
        return BAD;
      b = **ptr;
      state = direct_transitions[state + b];
      if (state == 8 * 256)
        return BAD;
      ++*ptr;
      c = (c << 6) | (b & 0x3fu);
    } while (state != ACCEPT);
  }
  return c;
}

INLINE uint32_t
machine_trusted_unrolled(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t c = p[0], state;
  (void)end;
  if (c < 0x80)
  {
    *ptr = p + 1;
    return c;
  }
  state = direct_transitions[c];
  c = ((c & (0xffu >> byte_class[c])) << 6) | (p[1] & 0x3fu);
  state = direct_transitions[state + p[1]];
  if (state == ACCEPT)
  {
    *ptr = p + 2;
    return c;
  }
  c = (c << 6) | (p[2] & 0x3fu);
  state = direct_transitions[state + p[2]];
  if (state == ACCEPT)
  {
    *ptr = p + 3;
    return c;
  }
  *ptr = p + 4;
  return (c << 6) | (p[3] & 0x3fu);
}

/* With validity guaranteed, the lead byte determines the accepting path.
Specialize away all continuation transitions, retaining only the payload class.
This is a table-assisted decoder, no longer a byte-walking DFA. */
INLINE uint32_t
machine_trusted_specialized(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t lead = p[0], c;
  (void)end;
  if (lead < 0x80)
  {
    *ptr = p + 1;
    return lead;
  }
  c = lead & (0xffu >> byte_class[lead]);
  if (lead < 0xe0)
  {
    *ptr = p + 2;
    return (c << 6) | (p[1] & 0x3fu);
  }
  if (lead < 0xf0)
  {
    *ptr = p + 3;
    return (c << 12) | ((p[1] & 0x3fu) << 6) | (p[2] & 0x3fu);
  }
  *ptr = p + 4;
  return (c << 18) | ((p[1] & 0x3fu) << 12) | ((p[2] & 0x3fu) << 6) | (p[3] & 0x3fu);
}

INLINE uint32_t
machine_checked_unrolled(const uint8_t **ptr, const uint8_t *end)
{
  const uint8_t *p = *ptr;
  uint32_t lead = p[0], c, state;
  if (lead < 0x80)
  {
    *ptr = p + 1;
    return lead;
  }
  if (lead - 0xc2u > 0xf4u - 0xc2u)
  {
    *ptr = p + 1;
    return BAD;
  }
  state = direct_transitions[lead];
  c = lead & (0xffu >> byte_class[lead]);
  if (lead < 0xe0)
  {
    if (end - p < 2)
      goto INVALID;
    state = direct_transitions[state + p[1]];
    if (state != ACCEPT)
      goto INVALID;
    *ptr = p + 2;
    return (c << 6) | (p[1] & 0x3fu);
  }
  if (lead < 0xf0)
  {
    if (end - p < 3)
      goto INVALID;
    state = direct_transitions[state + p[1]];
    state = direct_transitions[state + p[2]];
    if (state != ACCEPT)
      goto INVALID;
    *ptr = p + 3;
    return (c << 12) | ((p[1] & 0x3fu) << 6) | (p[2] & 0x3fu);
  }
  if (end - p < 4)
    goto INVALID;
  state = direct_transitions[state + p[1]];
  state = direct_transitions[state + p[2]];
  state = direct_transitions[state + p[3]];
  if (state != ACCEPT)
    goto INVALID;
  *ptr = p + 4;
  return (c << 18) | ((p[1] & 0x3fu) << 12) | ((p[2] & 0x3fu) << 6) | (p[3] & 0x3fu);
INVALID:
  *ptr = p + invalid_prefix_length(p, end);
  return BAD;
}
#endif

static NOINLINE uint32_t
process_char(uint32_t accumulator, uint32_t c)
{
  return ((c & 1u) ? accumulator * c * c : accumulator ^ (accumulator / (c - 1u))) + 1u;
}

#define DEFINE_KERNEL(name, decode, initial, consume)                 \
  static NOINLINE uint32_t name(const uint8_t *p, const uint8_t *end) \
  {                                                                   \
    uint32_t total = initial;                                         \
    while (p < end)                                                   \
    {                                                                 \
      uint32_t c = decode(&p, end);                                   \
      (void)c;                                                        \
      consume;                                                        \
    }                                                                 \
    return total;                                                     \
  }

#define DEFINE_CONSUMERS(name, valid)                    \
  DEFINE_KERNEL(name##_sum, name, 0, total += c)         \
  DEFINE_KERNEL(name##_count, name, 0, total += (valid)) \
  DEFINE_KERNEL(name##_call, name, 1, total = process_char(total, c))

DEFINE_CONSUMERS(explicit_trusted, 1)
DEFINE_CONSUMERS(explicit_checked, c != BAD)
DEFINE_CONSUMERS(machine_trusted, 1)
DEFINE_CONSUMERS(machine_checked, c != BAD)
#ifdef UTF8_BENCH_VARIANTS
DEFINE_CONSUMERS(explicit_trusted_branch, 1)
DEFINE_CONSUMERS(explicit_trusted_shift, 1)
DEFINE_CONSUMERS(explicit_trusted_switch, 1)
DEFINE_CONSUMERS(explicit_checked_combined, c != BAD)
DEFINE_CONSUMERS(explicit_checked_scalar, c != BAD)
DEFINE_CONSUMERS(machine_trusted_direct, 1)
DEFINE_CONSUMERS(machine_checked_direct, c != BAD)
DEFINE_CONSUMERS(machine_trusted_unrolled, 1)
DEFINE_CONSUMERS(machine_trusted_specialized, 1)
DEFINE_CONSUMERS(machine_checked_unrolled, c != BAD)
#endif

static const struct {
  const char *name;
  int trusted;
  decoder_fn decode;
  kernel_fn kernels[3];
} implementations[] = {
  { "explicit_novalid",
    1,
    explicit_trusted,
    { explicit_trusted_sum, explicit_trusted_count, explicit_trusted_call } },
  { "explicit_valid",
    0,
    explicit_checked,
    { explicit_checked_sum, explicit_checked_count, explicit_checked_call } },
  { "machine_novalid",
    1,
    machine_trusted,
    { machine_trusted_sum, machine_trusted_count, machine_trusted_call } },
  { "machine_valid",
    0,
    machine_checked,
    { machine_checked_sum, machine_checked_count, machine_checked_call } },
#ifdef UTF8_BENCH_VARIANTS
#define VARIANT(label, trusted, function)               \
  {                                                     \
    label, trusted, function,                           \
    {                                                   \
      function##_sum, function##_count, function##_call \
    }                                                   \
  }
  VARIANT("explicit_novalid_branch", 1, explicit_trusted_branch),
  VARIANT("explicit_novalid_shift", 1, explicit_trusted_shift),
  VARIANT("explicit_novalid_switch", 1, explicit_trusted_switch),
  VARIANT("explicit_valid_combined", 0, explicit_checked_combined),
  VARIANT("explicit_valid_scalar", 0, explicit_checked_scalar),
  VARIANT("machine_novalid_direct", 1, machine_trusted_direct),
  VARIANT("machine_valid_direct", 0, machine_checked_direct),
  VARIANT("machine_novalid_unrolled", 1, machine_trusted_unrolled),
  VARIANT("machine_novalid_specialized", 1, machine_trusted_specialized),
  VARIANT("machine_valid_unrolled", 0, machine_checked_unrolled),
#undef VARIANT
#endif
};
static const char *consumers[] = { "sum", "count", "call" };
static const char *workloads[] = { "ascii",      "two",         "three",     "four",
                                   "mixed",      "ascii_noise", "two_noise", "three_noise",
                                   "four_noise", "mixed_noise", "binary" };

/* Independent oracle: does this prefix's completion interval contain a scalar
in the canonical range for this width? No decoder tables or byte-range checks. */
static int
possible_prefix(uint32_t prefix, unsigned remaining, unsigned width)
{
  static const uint32_t minimum[] = { 0, 0, 0x80, 0x800, 0x10000 };
  uint32_t lo = prefix << (remaining * 6);
  uint32_t hi = lo | ((UINT32_C(1) << (remaining * 6)) - 1);
  return hi >= minimum[width] && lo <= 0x10ffff && !(lo >= 0xd800 && hi <= 0xdfff);
}

static uint32_t
reference_next(const uint8_t **ptr, const uint8_t *end)
{
  uint32_t lead = *(*ptr)++;
  uint32_t value;
  unsigned width = 0;
  if (lead < 0x80)
    return lead;
  for (uint32_t bit = 0x80; (lead & bit) != 0; bit >>= 1)
    width++;
  if (width < 2 || width > 4)
    return BAD;
  value = lead & (0x7fu >> width);
  if (!possible_prefix(value, width - 1, width))
    return BAD;
  for (unsigned i = 1; i < width; i++)
  {
    uint32_t next;
    if (*ptr == end || **ptr < 0x80 || **ptr >= 0xc0)
      return BAD;
    next = (value << 6) | (**ptr & 0x3fu);
    if (!possible_prefix(next, width - i - 1, width))
      return BAD;
    value = next;
    ++*ptr;
  }
  return value;
}

static size_t
encode(uint32_t c, uint8_t out[4])
{
  if (c < 0x80)
  {
    out[0] = (uint8_t)c;
    return 1;
  }
  if (c < 0x800)
  {
    out[0] = (uint8_t)(0xc0 | (c >> 6));
    out[1] = (uint8_t)(0x80 | (c & 0x3f));
    return 2;
  }
  if (c < 0x10000)
  {
    out[0] = (uint8_t)(0xe0 | (c >> 12));
    out[1] = (uint8_t)(0x80 | ((c >> 6) & 0x3f));
    out[2] = (uint8_t)(0x80 | (c & 0x3f));
    return 3;
  }
  out[0] = (uint8_t)(0xf0 | (c >> 18));
  out[1] = (uint8_t)(0x80 | ((c >> 12) & 0x3f));
  out[2] = (uint8_t)(0x80 | ((c >> 6) & 0x3f));
  out[3] = (uint8_t)(0x80 | (c & 0x3f));
  return 4;
}

typedef struct {
  size_t scalars;
  size_t errors;
  uint32_t results[3];
  uint64_t fingerprint;
} statistics;

static statistics
verify(const uint8_t *data, size_t length, int trusted)
{
  const uint8_t *end = data + length;
  const uint8_t *p = data;
  statistics stats = { 0, 0, { 0, 0, 1 }, UINT64_C(14695981039346656037) };
  while (p < end)
  {
    const uint8_t *start = p;
    uint32_t expected = reference_next(&p, end);
    for (size_t i = 0; i < ARRAY_SIZE(implementations); i++)
    {
      const uint8_t *actual_end = start;
      uint32_t actual;
      if (implementations[i].trusted && !trusted)
        continue;
      actual = implementations[i].decode(&actual_end, end);
      if (actual != expected || actual_end != p)
      {
        fprintf(stderr,
                "%s: mismatch at byte %zu: value=%" PRIu32 "/%" PRIu32 ", consumed=%td/%td\n",
                implementations[i].name, (size_t)(start - data), actual, expected,
                actual_end - start, p - start);
        fail("decoder disagrees with independent oracle");
      }
    }
    if (expected == BAD)
      stats.errors++;
    else
      stats.scalars++;
    stats.results[0] += expected;
    stats.results[1] += expected != BAD;
    stats.results[2] = process_char(stats.results[2], expected);
  }
  for (size_t i = 0; i < length; i++)
    stats.fingerprint = (stats.fingerprint ^ data[i]) * UINT64_C(1099511628211);
  if (trusted && stats.errors != 0)
    fail("valid corpus contains an error");
  return stats;
}

static void
check_sequence(const uint8_t *input, size_t length, int trusted)
{
  uint8_t *data = malloc(length == 0 ? 1 : length);
  statistics stats;
  if (data == NULL)
    fail("cannot allocate self-test buffer");
  memcpy(data, input, length);
  stats = verify(data, length, trusted);
  for (size_t i = 0; i < ARRAY_SIZE(implementations); i++)
    if (!implementations[i].trusted || trusted)
      for (size_t j = 0; j < ARRAY_SIZE(consumers); j++)
        if (implementations[i].kernels[j](data, data + length) != stats.results[j])
          fail("consumer disagrees with oracle");
  free(data);
}

static void
self_test(void)
{
  uint8_t bytes[32] = { 'A', 'B' };
  uint64_t state = 123;
  uint64_t sequences = 0;
  static const struct {
    uint8_t bytes[4];
    size_t length;
    size_t consumed;
  } recovery[] = { { { 0xe2, 0x82, 0x41 }, 3, 2 },
                   { { 0xe2, 0x41 }, 2, 1 },
                   { { 0xe2, 0x82 }, 2, 2 },
                   { { 0xe0, 0x80, 0x80 }, 3, 1 },
                   { { 0xed, 0xa0, 0x80 }, 3, 1 },
                   { { 0xf4, 0x90, 0x80, 0x80 }, 4, 1 },
                   { { 0xf0, 0x90, 0x80, 0x41 }, 4, 3 } };
  check_sequence(bytes, 0, 1);
  check_sequence(bytes, 2, 1);
  for (size_t i = 0; i < ARRAY_SIZE(recovery); i++)
  {
    const uint8_t *p = recovery[i].bytes;
    if (reference_next(&p, p + recovery[i].length) != BAD ||
        p != recovery[i].bytes + recovery[i].consumed)
      fail("oracle violated a specified recovery boundary");
    check_sequence(recovery[i].bytes, recovery[i].length, 0);
    sequences++;
  }
  for (uint32_t c = 0; c <= 0x10ffff; c++)
  {
    const uint8_t *p = bytes;
    size_t n;
    if (c >= 0xd800 && c <= 0xdfff)
      continue;
    n = encode(c, bytes);
    if (reference_next(&p, bytes + n) != c || p != bytes + n)
      fail("encoder/oracle scalar round trip failed");
    for (size_t length = 1; length <= n; length++)
    {
      check_sequence(bytes, length, length == n);
      sequences++;
    }
  }
  for (unsigned a = 0; a < 256; a++)
  {
    bytes[0] = (uint8_t)a;
    check_sequence(bytes, 1, a < 128);
    sequences++;
    for (unsigned b = 0; b < 256; b++)
    {
      bytes[1] = (uint8_t)b;
      check_sequence(bytes, 2, a < 128 && b < 128);
      sequences++;
    }
  }
  for (unsigned i = 0; i < 100000; i++)
  {
    size_t n = 1 + bounded(&state, sizeof(bytes));
    for (size_t j = 0; j < n; j++)
      bytes[j] = (uint8_t)bounded(&state, 256);
    check_sequence(bytes, n, 0);
    sequences++;
  }
  /* Mutate each position of boundary scalars to every possible byte, retaining
  a following ASCII scalar to check that recovery leaves the next starter. */
  {
    static const uint32_t boundary[] = { 0x80,   0x7ff,   0x800,   0xd7ff,  0xe000,
                                         0xffff, 0x10000, 0x3ffff, 0x40000, 0x10ffff };
    for (size_t i = 0; i < ARRAY_SIZE(boundary); i++)
    {
      size_t n = encode(boundary[i], bytes);
      bytes[n] = 'A';
      for (size_t pos = 0; pos < n; pos++)
      {
        uint8_t saved = bytes[pos];
        for (unsigned b = 0; b < 256; b++)
        {
          bytes[pos] = (uint8_t)b;
          check_sequence(bytes, n + 1, 0);
          sequences++;
        }
        bytes[pos] = saved;
      }
    }
  }
  printf("{\"self_test\":\"passed\",\"scalars\":1112064,\"sequences\":%" PRIu64 "}\n",
         sequences + 2);
}

static size_t
generate(uint8_t *data, size_t capacity, unsigned workload, uint64_t seed, size_t *noise_bytes)
{
  size_t length = 0;
  uint64_t state = seed + workload;
  *noise_bytes = 0;
  while (length < capacity)
  {
    uint8_t bytes[4];
    uint32_t c;
    unsigned width = workload % 5 + 1;
    size_t n;
    if (workload == 10 || (workload >= 5 && bounded(&state, 8) == 0))
    {
      data[length++] = (uint8_t)bounded(&state, 256);
      ++*noise_bytes;
      continue;
    }
    if (width == 5)
    {
      uint32_t choice = bounded(&state, 100);
      width = choice < 75 ? 1 : choice < 90 ? 2 : choice < 97 ? 3 : 4;
    }
    if (width == 1)
      c = bounded(&state, 128);
    else if (width == 2)
      c = 0x80 + bounded(&state, 0x780);
    else if (width == 3)
    {
      c = 0x800 + bounded(&state, 0xf000);
      if (c >= 0xd800)
        c += 0x800;
    }
    else
      c = 0x10000 + bounded(&state, 0x100000);
    n = encode(c, bytes);
    if (n > capacity - length)
      break;
    memcpy(data + length, bytes, n);
    length += n;
  }
  return length;
}

static uint64_t
now_ns(void)
{
  struct timespec ts;
#ifdef CLOCK_MONOTONIC_RAW
  const clockid_t clock_id = CLOCK_MONOTONIC_RAW;
#else
  const clockid_t clock_id = CLOCK_MONOTONIC;
#endif
  if (clock_gettime(clock_id, &ts) != 0)
  {
    perror("clock_gettime");
    exit(EXIT_FAILURE);
  }
  return (uint64_t)ts.tv_sec * UINT64_C(1000000000) + (uint64_t)ts.tv_nsec;
}

static uint64_t
measure(kernel_fn kernel, const uint8_t *data, size_t length, size_t passes, uint32_t expected)
{
  uint32_t result = 0;
  uint64_t begin = now_ns();
  for (size_t i = 0; i < passes; i++)
  {
    /* Prevent CSE/hoisting across identical passes, without volatile input or
    per-character instrumentation. The sink is also only once per pass. */
    __asm__ __volatile__("" : : "r"(data) : "memory");
    result = kernel(data, data + length);
    sink = result;
  }
  {
    uint64_t elapsed = now_ns() - begin;
    if (result != expected)
      fail("timed consumer produced an incorrect result");
    return elapsed;
  }
}

static uint64_t
parse_number(const char *text)
{
  char *end;
  uintmax_t value;
  errno = 0;
  if (text[0] == '-' || text[0] == '\0')
    fail("expected an unsigned integer");
  value = strtoumax(text, &end, 0);
  if (errno != 0 || *end != '\0' || value > UINT64_MAX)
    fail("invalid or overflowing integer");
  return (uint64_t)value;
}

static void
profile(int argc, char **argv)
{
  size_t w, i, j, length, noise_bytes;
  uint64_t passes = parse_number(argv[5]);
  uint64_t capacity = argc == 7 ? parse_number(argv[6]) : 8 * 1024 * 1024;
  uint8_t *data;
  statistics stats;
  if (passes == 0 || passes > SIZE_MAX || capacity < 4 || capacity > PTRDIFF_MAX)
    fail("profile needs positive passes and at least four bytes");
  for (w = 0; w < ARRAY_SIZE(workloads) && strcmp(argv[2], workloads[w]) != 0; w++)
    ;
  for (i = 0; i < ARRAY_SIZE(implementations) && strcmp(argv[3], implementations[i].name) != 0; i++)
    ;
  for (j = 0; j < ARRAY_SIZE(consumers) && strcmp(argv[4], consumers[j]) != 0; j++)
    ;
  if (w == ARRAY_SIZE(workloads) || i == ARRAY_SIZE(implementations) || j == ARRAY_SIZE(consumers))
    fail("unknown profile workload, implementation or consumer");
  if (w >= 5 && implementations[i].trusted)
    fail("cannot profile an unchecked decoder on malformed input");
  data = malloc((size_t)capacity);
  if (data == NULL)
    fail("cannot allocate profile input");
  length =
      generate(data, (size_t)capacity, (unsigned)w, UINT64_C(0x123456789abcdef0), &noise_bytes);
  stats = verify(data, length, w < 5);
  printf("{\"kind\":\"profile\",\"workload\":\"%s\",\"implementation\":\"%s\","
         "\"consumer\":\"%s\",\"bytes\":%zu,\"passes\":%" PRIu64 ",\"elapsed_ns\":%" PRIu64 "}\n",
         workloads[w], implementations[i].name, consumers[j], length, passes,
         measure(implementations[i].kernels[j], data, length, (size_t)passes, stats.results[j]));
  free(data);
}

int
main(int argc, char **argv)
{
  size_t capacity = 8 * 1024 * 1024;
  unsigned samples = 15;
  unsigned warmups = 2;
  uint64_t target_ns = UINT64_C(50000000);
  uint64_t seed = UINT64_C(0x123456789abcdef0);
  uint8_t *data;
#ifdef UTF8_BENCH_VARIANTS
  init_direct_transitions();
#endif
  if ((argc == 6 || argc == 7) && strcmp(argv[1], "--profile") == 0)
  {
    profile(argc, argv);
    return EXIT_SUCCESS;
  }
  for (int i = 1; i < argc; i += 2)
  {
    uint64_t value;
    if (strcmp(argv[i], "--self-test") == 0 && argc == 2)
    {
      self_test();
      return EXIT_SUCCESS;
    }
    if (strcmp(argv[i], "--help") == 0 && argc == 2)
    {
      puts("utf8-bench [--self-test] [--bytes N] [--samples N] [--warmups N]\n"
           "           [--sample-ms N] [--seed N]\n"
           "utf8-bench --profile WORKLOAD IMPLEMENTATION CONSUMER PASSES [BYTES]\n"
           "Defaults: 8388608 bytes, 15 samples, 2 warmups, 50 ms, seed 0x123456789abcdef0.");
      return EXIT_SUCCESS;
    }
    if (i + 1 == argc)
      fail("missing option value (see --help)");
    value = parse_number(argv[i + 1]);
    if (strcmp(argv[i], "--bytes") == 0 && value >= 4 && value <= PTRDIFF_MAX)
      capacity = (size_t)value;
    else if (strcmp(argv[i], "--samples") == 0 && value > 0 && value <= UINT_MAX)
      samples = (unsigned)value;
    else if (strcmp(argv[i], "--warmups") == 0 && value > 0 && value <= UINT_MAX)
      warmups = (unsigned)value;
    else if (strcmp(argv[i], "--sample-ms") == 0 && value > 0 && value <= 60000)
      target_ns = value * UINT64_C(1000000);
    else if (strcmp(argv[i], "--seed") == 0)
      seed = value;
    else
      fail("unknown option or out-of-range value (see --help)");
  }
  data = malloc(capacity);
  if (data == NULL)
    fail("cannot allocate input buffer");
  printf("{\"kind\":\"config\",\"bytes\":%zu,\"samples\":%u,\"warmups\":%u,"
         "\"target_ns\":%" PRIu64 ",\"seed\":\"%016" PRIx64 "\","
         "\"rng\":\"SplitMix64\",\"timer\":\"monotonic nanoseconds\",\"implementations\":[",
         capacity, samples, warmups, target_ns, seed);
  for (size_t i = 0; i < ARRAY_SIZE(implementations); i++)
    printf("%s\"%s\"", i == 0 ? "" : ",", implementations[i].name);
  puts("]}");
  for (unsigned w = 0; w < ARRAY_SIZE(workloads); w++)
  {
    size_t noise_bytes;
    size_t length = generate(data, capacity, w, seed, &noise_bytes);
    statistics stats = verify(data, length, w < 5);
    size_t order[ARRAY_SIZE(implementations) * 3], passes[ARRAY_SIZE(implementations) * 3],
        count = 0;
    uint64_t order_state = seed ^ (UINT64_C(0xfedcba9876543210) + w);
    if (length == 0)
      fail("generated empty workload");
    printf("{\"kind\":\"corpus\",\"workload\":\"%s\",\"bytes\":%zu,"
           "\"scalars\":%zu,\"errors\":%zu,\"noise_bytes\":%zu,"
           "\"fnv1a64\":\"%016" PRIx64 "\"}\n",
           workloads[w], length, stats.scalars, stats.errors, noise_bytes, stats.fingerprint);
    for (size_t i = 0; i < ARRAY_SIZE(implementations); i++)
    {
      if (w >= 5 && implementations[i].trusted)
        continue;
      for (size_t j = 0; j < ARRAY_SIZE(consumers); j++)
      {
        size_t index = i * 3 + j;
        kernel_fn kernel = implementations[i].kernels[j];
        order[count++] = index;
        for (unsigned k = 0; k < warmups; k++)
          (void)measure(kernel, data, length, 1, stats.results[j]);
        passes[index] = 1;
        while (measure(kernel, data, length, passes[index], stats.results[j]) < target_ns)
        {
          if (passes[index] > SIZE_MAX / 2)
            fail("calibration pass count overflow");
          passes[index] *= 2;
        }
      }
    }
    for (unsigned round = 0; round < samples; round++)
    {
      for (size_t i = count; i > 1; i--)
      {
        size_t j = bounded(&order_state, (uint32_t)i);
        size_t temp = order[i - 1];
        order[i - 1] = order[j];
        order[j] = temp;
      }
      for (size_t k = 0; k < count; k++)
      {
        size_t index = order[k], i = index / 3, j = index % 3;
        uint64_t elapsed =
            measure(implementations[i].kernels[j], data, length, passes[index], stats.results[j]);
        printf("{\"kind\":\"sample\",\"workload\":\"%s\",\"implementation\":\"%s\","
               "\"consumer\":\"%s\",\"round\":%u,\"order\":%zu,\"passes\":%zu,"
               "\"elapsed_ns\":%" PRIu64 ",\"result\":%" PRIu32 "}\n",
               workloads[w], implementations[i].name, consumers[j], round, k, passes[index],
               elapsed, stats.results[j]);
      }
    }
    if (fflush(stdout) != 0)
      fail("cannot write benchmark output");
  }
  free(data);
  return EXIT_SUCCESS;
}
