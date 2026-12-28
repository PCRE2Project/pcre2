# 1. From examples to a contract

[Contents](README.md) · [Next: Proving a translation](02-translation.md)

## First, observe the boundary

Use the 8-bit library on an ASCII-compatible, non-Windows build, with
default context, explicit lengths, `PCRE2_CONVERT_GLOB` alone and no UTF.
The [default context](../../src/pcre2_context.c) gives us `/` as separator
and backslash as escape. When talking about matches we mean ordinary
case-sensitive matching from offset zero, default compile and match
options, and sufficient resources.

Save this as `example.c`. The `assert`s are executable predictions, not
instructions to the library. Compile without `NDEBUG`.

```c
#define PCRE2_CODE_UNIT_WIDTH 8
#include <pcre2.h>
#include <assert.h>
#include <string.h>

int main(void)
{
  const PCRE2_UCHAR g[] = "a?.";
  const PCRE2_UCHAR expected[] = "(?s)\\Aa[^/]\\.\\z";
  PCRE2_UCHAR buf[sizeof expected], small[sizeof expected - 1];
  PCRE2_UCHAR *p = small, *owned = NULL;
  PCRE2_SIZE n = 0;
  uint32_t opt = PCRE2_CONVERT_GLOB;

  int rc = pcre2_pattern_convert(g, 3, opt, NULL, &n, NULL);
  assert(rc == 0 && n == 15);

  rc = pcre2_pattern_convert(g, 3, opt, &p, &n, NULL);
  assert(rc == PCRE2_ERROR_NOMEMORY && n == 3);

  p = buf;
  n = sizeof buf;
  rc = pcre2_pattern_convert(g, 3, opt, &p, &n, NULL);
  assert(rc == 0 && p == buf && n == 15);
  assert(memcmp(buf, expected, sizeof expected) == 0);

  rc = pcre2_pattern_convert(g, 3, opt, &owned, &n, NULL);
  assert(rc == 0 && owned != NULL && n == 15);
  assert(memcmp(owned, expected, sizeof expected) == 0);

  int error;
  PCRE2_SIZE offset;
  pcre2_code *re = pcre2_compile(owned, n, 0, &error, &offset, NULL);
  assert(re != NULL);
  pcre2_converted_pattern_free(owned);
  pcre2_match_data *md = pcre2_match_data_create_from_pattern(re, NULL);
  assert(md != NULL);
  const PCRE2_UCHAR subjects[][5] = {"ab.", "a/.", "abx", "ab.\n", "a\n."};
  for (size_t i = 0; i < 5; i++)
  {
    rc = pcre2_match(re, subjects[i], i == 3 ? 4 : 3, 0, 0, md, NULL);
    assert(rc == (i == 0 || i == 4 ? 1 : PCRE2_ERROR_NOMATCH));
  }
  pcre2_match_data_free(md);
  pcre2_code_free(re);
  return 0;
}
```

From the repository root, with `work` set to the absolute directory
containing `example.c`:

```sh
cmake -S . -B "$work/build" -DPCRE2_SUPPORT_JIT=OFF \
  -DPCRE2_BUILD_TESTS=OFF -DPCRE2_BUILD_PCRE2GREP=OFF
cmake --build "$work/build" --target pcre2-8-static
cc -std=c99 -I"$work/build/interface" "$work/example.c" \
  "$work/build/libpcre2-8.a" -o "$work/example"
"$work/example"
```

Success is silent. The final loop checks the five predictions from the
introduction. A successful match returns 1 here because there is only
the whole-match span and no capturing group. A negative result other
than `PCRE2_ERROR_NOMATCH` would not count as a correct rejection.

The second conversion call deliberately advertises only 15
slots. It does **not** return the required size. The same variable has
had three meanings: result length, available space, and input offset.
`memcmp` includes the zero; comparing just the first 15 units would miss
the whole point of this experiment.

## Derive the answer before reading the loop

Start with a deliberately small grammar. `ε` is the empty string;
juxtaposition means concatenation. Quotes here mark literal syntax.

```text
G ::= ε | "a" G | "." G | "?" G
```

This allows `..??a` and the empty glob but not `*`, `/`, escapes or
brackets. Subjects are *not* restricted to those three bytes. For
example, a question mark may consume a zero byte in a length-delimited
subject. Define a relation `G ⊨ s`, read "glob G accepts subject s":

```text
ε ⊨ []                            always
("a" G) ⊨ (x :: xs)               if x = 'a' and G ⊨ xs
("." G) ⊨ (x :: xs)               if x = '.' and G ⊨ xs
("?" G) ⊨ (x :: xs)               if x ≠ '/' and G ⊨ xs
```

`x :: xs` means one head and the remaining list. These are **all** the
rules. There is no way to derive `ε ⊨ [newline]`. That is how a positive
set of rules can also specify rejection.

Now design a printer `T`. Put `(?s)\A` at the front and `\z` at the
back. Between them print `a`, `\.` and `[^/]` respectively. The
[pattern manual](../../doc/pcre2pattern.adoc) explains why `\z`, not
`$`, is appropriate. `(?s)` makes dot match newlines, but there is no
unescaped dot in our fragment. It is part of the converter's spelling,
not required by our source semantics.

```text
input consumed       fragment       cumulative units
none                 (?s)\A                 6
a                    a                      7
?                    [^/]                  11
.                    \.                    13
end                  \z                    15
                     zero                  16
```

Let `q` and `d` count question marks and dots in `g`. By adding the
column increments, the text length is `L = 8 + |g| + 3q + d`. In
particular `L ≤ 8 + 4|g|`. The constant is important: even an empty
glob needs **nine** slots. These are equations over natural numbers,
not yet safe C expressions for computing a size.

## Read the program as a proposed implementation

Trace [the wrapper and `convert_glob`](../../src/pcre2_convert.c) with
the example. The wrapper checks arguments and option bits, resolves
sentinel lengths and defaults, and handles UTF checks when requested.
It dispatches on the type bits. The glob modifier constants [include
the glob type bit](../../src/pcre2.h.in); the wrapper strips that bit
before testing modifiers in the helper. Our helper receives zero options.

There is no initial star, so `is_start` remains true for the anchor.
`a` falls through to a literal write. `?` calls
`convert_glob_print_wildcard`: two units from scratch storage, the
unescaped separator, then `]`. The dot is found in
`pcre2_escaped_literals`, so it costs two writes. Neither `no_slash_z`
nor `in_atomic` was set. The epilogue writes `\z` and zero.

```text
                         buffptr
               NULL         |          non-NULL
                 |          |              |
            dummy pass      |          *buffptr
                 |          |       NULL        non-NULL
            return L        |        |              |
                            |    dummy pass         |
                    success |        |              |
                            |    allocate L+1       |
                            |        |              |
                            |        +--> real pass <+
```

Errors exit early. A dummy glob pass really does write into a local
100-unit buffer. It keeps counting after the buffer fills; only a real
pass treats a short write as an error. Try 24 question marks: `L = 104`,
so the dummy pass attempts 105 writes. If a proposed invariant says
"the cursor advanced 105 places", it is wrong even on a successful call.

## Turn the observations into a theorem worth proving

A **precondition** describes calls the theorem admits. A
**postcondition** tells the caller what it may rely on afterwards.
A **frame** says what may change. Here is a candidate restricted contract,
not a replacement for the API manual:

```text
Given: a stable readable g in the grammar, length n (not the sentinel);
       writable length cell; valid pointer cell if supplied;
       disjoint input, control cells and writable output;
       in caller mode, a live array with advertised capacity C > 0;
       lengths, counts and pointer differences used below representable.

Let:   t = T(g), L = |t|, stream = t ++ [0].

mode                 return                length cell    output obligation
query                0                     L              none
caller C >= L+1      0                     L              stream in first L+1
caller C <  L+1      ERROR_NOMEMORY        n              no usable result
allocation succeeds  0                     L              fresh owned stream
size guard or
allocation fails     ERROR_NOMEMORY        0              pointer stays NULL
```

Use the `PCRE2_` prefix on the error names. For the allocation cases
assume a conforming allocator that returns or fails, does not interfere
with the inputs, and supplies suitably aligned fresh storage on success.
The caller owns the returned object until freeing it with
`pcre2_converted_pattern_free`, not `free`. The frame permits changes to
the length cell, the supplied output region, the allocation result cell
in allocation mode, and the allocator's own state, not the input.
Do not infer that an error leaves the supplied region untouched.

Why not specify the first `C` bytes even on failure? We can prove a
stronger *internal* prefix property to explain the code without promising
it to callers forever. Similarly, another spelling of a regex might be
an acceptable future implementation. Separate the snapshot's exact text
from the lasting requirement about matches.

**Exercise.** Leave the grammar just once: take `a` followed by a lone
backslash, with a caller capacity of one. Which error wins?

**Solution.** The glob writer saturates but keeps scanning. It consumes
the escape, sees end of input, and sets `PCRE2_ERROR_CONVERT_SYNTAX`.
The final size check runs only when `result == 0`. The offset is 2.
This example explains why a model that stops at the first failed store
would specify the wrong program. Compare [suite 24](../../testdata/testoutput24)
for more examples and [suite 25](../../testdata/testinput25) for UTF.
