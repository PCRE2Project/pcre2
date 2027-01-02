/* A small, allocation-free glob translator for verification experiments.

   glob  ::= (ordinary | '\' unit | '?' | '*')*

   An ordinary unit is anything except backslash, question mark or star.
   Backslash quotes exactly one unit, including itself. Brackets are literals.
   Question mark consumes one non-slash unit; star consumes any number of
   them, including zero. Two stars are two such repetitions, not globstar.
   Match the entire subject with default PCRE2 options, non-UTF, offset zero.
   There are no locale, filename-dot or newline exceptions.

   Use an ASCII-compatible C implementation and Latin-1, UCS-2 or UCS-4
   code units. No decoding, normalization or validity checks: even zero and
   non-character values are data. Lengths always count units, never bytes.
   See the public entry point below for the caller's obligations. */

#if defined HAVE_CONFIG_H && !defined PCRE2_CONFIG_H_IDEMPOTENT_GUARD
#define PCRE2_CONFIG_H_IDEMPOTENT_GUARD
#include "config.h"
#endif
#include "pcre2_export.h"
#include "pcre2.h"

enum kind { START, STOP, ONE, MANY, LITERAL };

/* Write the spelling of one token to a private array of five units. Return
   the initialized prefix length. No terminator here. c is used only for a
   literal. In particular a quoted star must not become a repetition. */
static PCRE2_SIZE
fragment(enum kind k, PCRE2_UCHAR c, PCRE2_UCHAR *out)
{
  if (k == START)
  {
    out[0] = '\\';
    out[1] = 'A';
    return 2;
  }
  if (k == STOP)
  {
    out[0] = '\\';
    out[1] = 'z';
    return 2;
  }
  if (k == ONE)
  {
    out[0] = '[';
    out[1] = '^';
    out[2] = '/';
    out[3] = ']';
    return 4;
  }
  if (k == MANY)
  {
    out[0] = '[';
    out[1] = '^';
    out[2] = '/';
    out[3] = ']';
    out[4] = '*';
    return 5;
  }
  if (c == '\\' || c == '?' || c == '*' || c == '+' || c == '|' || c == '.' ||
      c == '^' || c == '$' || c == '{' || c == '}' || c == '[' || c == ']' ||
      c == '(' || c == ')')
  {
    out[0] = '\\';
    out[1] = c;
    return 2;
  }
  out[0] = c;
  return 1;
}

/* Append to the initialized prefix, or just count when buffer is NULL.
   On entry *used <= limit. The scratch array and counter are separate from
   the destination. On failure neither the prefix nor its length changes.
   Test the difference before adding: even a sizing pass has a finite limit. */
static int
append(PCRE2_UCHAR *buffer, PCRE2_SIZE limit, PCRE2_SIZE *used,
       PCRE2_SPTR text, PCRE2_SIZE n)
{
  if (n > limit - *used)
    return 0;
  if (buffer != NULL)
  {
    for (PCRE2_SIZE i = 0; i < n; i++)
      buffer[*used + i] = text[i];
  }
  *used += n;
  return 1;
}

/* One pass. limit excludes the terminating zero. At the loop head, i is
   the length of the consumed input prefix. Each iteration consumes one
   or two units or returns. A sizing pass and a writing pass on unchanged
   input request the same fragments in the same order. */
static int
scan(PCRE2_SPTR pattern, PCRE2_SIZE length, PCRE2_UCHAR *buffer, PCRE2_SIZE limit,
     PCRE2_SIZE *used, PCRE2_SIZE *offset)
{
  PCRE2_UCHAR text[5];
  PCRE2_SIZE n = fragment(START, 0, text);
  *used = 0;
  *offset = 0;
  if (!append(buffer, limit, used, text, n))
    return PCRE2_MINI_OVERFLOW;

  PCRE2_SIZE i = 0;
  while (i < length)
  {
    *offset = i;
    PCRE2_UCHAR c = pattern[i++];
    enum kind k = LITERAL;
    if (c == '\\')
    {
      if (i == length)
        return PCRE2_MINI_ESCAPE;
      c = pattern[i++];
    }
    else if (c == '?')
      k = ONE;
    else if (c == '*')
      k = MANY;

    n = fragment(k, c, text);
    if (!append(buffer, limit, used, text, n))
      return PCRE2_MINI_OVERFLOW;
  }

  *offset = length;
  n = fragment(STOP, 0, text);
  if (!append(buffer, limit, used, text, n))
    return PCRE2_MINI_OVERFLOW;
  return PCRE2_MINI_OK;
}

/* Preconditions:
   - pattern is readable and initialized for length units (NULL allowed
     for length zero). No sentinel lengths. The input does not change.
   - result_length and error_offset designate distinct writable size cells.
   - buffer is NULL for a sizing query, otherwise writable for capacity
     units, possibly zero. It need not be initialized.
   - All these regions are live, properly aligned and pairwise disjoint.

   Return PCRE2_MINI_OK with the exact text length L, excluding the final zero,
   and offset = length. In writing mode store L units and a zero, leaving
   the rest untouched. In sizing mode capacity is ignored.

   Fail on the first dangling escape (PCRE2_MINI_ESCAPE) or fragment whose
   inclusion would make the terminated array too large for size_t in
   bytes (PCRE2_MINI_OVERFLOW). Offset is the start of that token, or length
   for the end anchor. Return length zero in either case. Only after a
   successful scan, report PCRE2_MINI_SHORT for capacity <= L in writing mode,
   returning L and offset = length. No error modifies the caller's buffer.
   No allocation, recursion or external state. */
PCRE2_EXP_DEFN int PCRE2_CALL_CONVENTION
pcre2_mini_convert(PCRE2_SPTR pattern, PCRE2_SIZE length, PCRE2_UCHAR *buffer,
                   PCRE2_SIZE capacity, PCRE2_SIZE *result_length, PCRE2_SIZE *error_offset)
{
  PCRE2_SIZE limit = PCRE2_SIZE_MAX / sizeof(PCRE2_UCHAR) - 1;
  int rc = scan(pattern, length, NULL, limit, result_length, error_offset);
  if (rc != PCRE2_MINI_OK)
  {
    *result_length = 0;
    return rc;
  }
  if (buffer == NULL)
    return PCRE2_MINI_OK;
  if (capacity <= *result_length)
    return PCRE2_MINI_SHORT;

  rc = scan(pattern, length, buffer, capacity - 1, result_length, error_offset);
  if (rc == PCRE2_MINI_OK)
    buffer[*result_length] = 0;
  return rc;
}
