#include <pcre2.h>

#include <assert.h>
#include <limits.h>
#include <string.h>

/* Exercise the public contract with an independent expected spelling,
   including capacity zero, exact fit, and one extra untouched slot. */
static void
check(PCRE2_SPTR g, PCRE2_SIZE n, PCRE2_SPTR expected, PCRE2_SIZE len)
{
  PCRE2_UCHAR b[128];
  PCRE2_SIZE used, offset;
  assert(len + 2 <= sizeof(b) / sizeof(b[0]));
  assert(pcre2_mini_convert(g, n, NULL, 0, &used, &offset) == PCRE2_MINI_OK);
  assert(used == len && offset == n);
  for (PCRE2_SIZE cap = 0; cap <= len + 2; cap++)
  {
    for (PCRE2_SIZE i = 0; i < len + 2; i++)
      b[i] = 123;
    int rc = pcre2_mini_convert(g, n, b, cap, &used, &offset);
    assert(used == len && offset == n);
    assert(rc == (cap <= len ? PCRE2_MINI_SHORT : PCRE2_MINI_OK));
    if (rc == PCRE2_MINI_OK)
    {
      assert(memcmp(b, expected, len * sizeof(*b)) == 0);
      assert(b[len] == 0);
    }
    for (PCRE2_SIZE i = rc == PCRE2_MINI_OK ? len + 1 : 0; i < len + 2; i++)
      assert(b[i] == 123);
  }
}

#ifdef WITH_MATCHER
static void
match(PCRE2_SPTR g, PCRE2_SIZE n, PCRE2_SPTR subject, PCRE2_SIZE length, int want)
{
  PCRE2_UCHAR b[128];
  PCRE2_SIZE used, offset;
  int error;
  assert(pcre2_mini_convert(g, n, b, 128, &used, &offset) == PCRE2_MINI_OK);
  pcre2_code *re = pcre2_compile(b, used, 0, &error, &offset, NULL);
  assert(re != NULL);
  pcre2_match_data *md = pcre2_match_data_create_from_pattern(re, NULL);
  assert(md != NULL);
  assert(pcre2_match(re, subject, length, 0, 0, md, NULL) == want);
  pcre2_match_data_free(md);
  pcre2_code_free(re);
}
#endif

int
main(void)
{
#ifdef SIZE_BITS
  assert(sizeof(PCRE2_SIZE) * CHAR_BIT == SIZE_BITS && sizeof(void *) * CHAR_BIT == SIZE_BITS);
#endif
  assert(sizeof(PCRE2_UCHAR) * CHAR_BIT == PCRE2_CODE_UNIT_WIDTH);
  const PCRE2_UCHAR empty[] = { '\\', 'A', '\\', 'z' };
  check(NULL, 0, empty, 4);

  const PCRE2_UCHAR g[] = { '*', '?', '\\', '*', '.', '[', ']', '\\', '\\' };
  const PCRE2_UCHAR text[] = { '\\', 'A', '[', '^', '/', ']', '*', '[', '^', '/', ']',
                              '\\', '*', '\\', '.', '\\', '[', '\\', ']', '\\', '\\', '\\', 'z' };
  check(g, sizeof(g) / sizeof(*g), text, sizeof(text) / sizeof(*text));

  const PCRE2_UCHAR high = (PCRE2_UCHAR)-1;
  const PCRE2_UCHAR raw[] = { 0, high };
  const PCRE2_UCHAR literal[] = { '\\', 'A', 0, high, '\\', 'z' };
  check(raw, 2, literal, 6);

  const PCRE2_UCHAR bad[] = { 'a', '*', '\\' };
  PCRE2_SIZE used, offset;
  PCRE2_UCHAR sentinel = 99;
  assert(pcre2_mini_convert(bad, 3, &sentinel, 1, &used, &offset) == PCRE2_MINI_ESCAPE);
  assert(used == 0 && offset == 2 && sentinel == 99);
#ifdef WITH_MATCHER
  PCRE2_UCHAR subject[] = { 'x', '\n', '*', '.', '[', ']', '\\' };
  match(g, 9, subject, 7, 1);
  match(g, 9, subject + 1, 6, 1);
  subject[0] = '/';
  match(g, 9, subject, 7, PCRE2_ERROR_NOMATCH);
  match(raw, 2, raw, 2, 1);
#endif
  return 0;
}
