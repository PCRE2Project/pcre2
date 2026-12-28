# Learning formal verification with PCRE2

What should `a?.` match? Try `ab.`, `a/.`, `abx` and `ab.` followed
by a newline. With `/` as the path separator, only the first should
match. Now try `a`, a newline and a dot. That should match too.

This is a good first specification. It distinguishes a wildcard from a
literal dot, a path separator from a newline, and **end of subject** from
**just before a final newline**. But it is still only five examples. How
could we say what happens on *every* subject? And how would we know that
the code in this repository really does it?

These are worked lessons for maintainers, not a claim that PCRE2 is
verified. They follow [pcre2_convert.c](../../src/pcre2_convert.c) at
`bef2466` and the [conversion manual](../../doc/pcre2convert.adoc).
The public function is `pcre2_pattern_convert()`. It returns **pattern
text**, not a compiled pattern or a match.

1. [From examples to a contract](01-contract.md). Call the library, then
   decide exactly what a correct result would be, including on failure.
2. [Proving a translation](02-translation.md). Give a small glob language
   two independent meanings and connect them by induction in Rocq (Coq).
3. [From lists to C memory](03-memory.md). Derive a loop invariant, check
   it with Z3, and run Frama-C Eva on a function taken from this checkout.
4. [Choosing a verification strategy](04-strategy.md). Compare tools,
   design a source-level proof, and work back from the much harder
   theorem about matching.

Read in order on a first visit. The examples are inline; you do not need
the tools to follow the reasoning. For replay, use a temporary directory
for the files named above the code blocks. Commands starting at the
repository root are identified explicitly. No proof tools are needed to
build PCRE2.

## The map

```text
                  translate and print
  glob syntax --------------------------> regex text
      |                                        |
      | glob rules                             | interpret regex
      v                                        v
  accepts subject?  <----- same answer? ----> accepts subject?

  C input objects ---- pcre2_pattern_convert ----> C result objects
        |                                                |
        +-- represent the glob?     represent the text? --+
```

The top square asks whether a translation preserves **meaning**. The
bottom line asks whether a particular program **implements** the
translation. Neither implies the other. A perfect printer can be given
the wrong translation. A correct translation on paper can be printed
into a buffer one unit too short.

Here is the evidence we will obtain. Notice that the columns do not form a
single scale from weak to strong.

| Experiment | What varies? | What is actually checked? |
|---|---|---|
| Native C | Three output modes, a short buffer and five subjects for one glob | Public API in one build |
| Rocq | All finite globs in our fragment and all finite subjects | Meaning of emitted text under a small interpreter |
| Z3 | Arbitrary nonnegative counts and capacities | Preservation of a mathematical cursor invariant |
| Eva | A fixed last store, then every possible byte when full | Stores and counter updates in the extracted C helper |

For instance, the Rocq proof covers arbitrarily long inputs, including
ones no machine here could store. The C experiment knows that a pointer
has to point into an object. Both are useful precisely because they
leave **different** things out.
