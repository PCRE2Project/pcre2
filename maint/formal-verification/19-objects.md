# 19. Which array does the pointer belong to?

[Contents](README.md) · [Previous: Operand order](18-order.md) · [Next: What would we trust?](20-portability.md) · [The proofs](mini/semantics/clight/Objects.v)

Suppose the pattern is a single `?`. It lives in a structure with plenty
of space after it. Can we form `pattern + 1`? Read `pattern[1]`? Form
`pattern + 2` and then subtract two before reading anything?

For a one-element array the answers we want are **yes, no, no**. Looking
only at the allocation containing the structure isn't enough. Nor is
checking the addresses of the loads and stores: the third example never
loads through the bad pointer.

There is a similar puzzle in the [mini converter](../../src/pcre2_mini_convert.c):

```c
PCRE2_UCHAR text[5];
/* ... */
n = fragment(k, c, text);
```

`?` spells `[^/]`. All five elements are in bounds. Which ones may
`append` copy? Does the answer change if the previous token was a `*`
and left a perfectly good character in `text[4]`?

Here are two experiments on the **same** CompCert memories and converter
calls. The first adds logical bounds. The second also checks declarations.
Both distinguish storage from initialized data. The second builds on the
first so that their differences don't get lost in two copies of the
scanner proof.

## 3A. Carry the subobject alongside the pointer

A `region` is a base location (block and **byte** offset) and a positive
extent in **units**. Several regions can share a block. `space m r perm`
requires aligned CompCert accesses with the specified current permission
throughout the region. It also requires the mathematical byte offset of
the one-past pointer to be representable. For an array starting at `x`
the two tests are:

| Operation | Index | Additional evidence |
|---|---|---|
| `forms m r i` | `0 <= i <= extent r` | Live storage (`Nonempty`) |
| `access m r perm i` | `0 <= i < extent r` | The requested permission |

`formation` connects the first row to **both** the actual `Oadd` rule
for a unit pointer and `size_t` index and the equation
`unsigned (repr (x + stride*i)) = x + stride*i`. The operator returning
a pointer is insufficient: arithmetic on machine offsets can wrap.
`in_bounds` connects the second row to the exact `Mem.valid_access`
and byte range needed at that address.

The client supplies these witnesses. `regions` also requires a valid
pattern prefix, representable lengths, two separate writable size cells
and separation of the arrays and cells. `erase_regions` proves the
[original caller obligations](mini/semantics/clight/S7Call.v), including
weak pointer validity for comparisons with null. It does **not** take
those obligations as an extra premise.

This contract is deliberately sufficient, not minimal. Arguments start
at the bases of the supplied subobjects; we don't model arbitrary signed
pointer differences. A null pattern requires empty input. A null
destination is a query. Capacity zero is allowed, but a non-null argument
still names a positive-sized, backed region, even if the function never
accesses it. We require separation and permissions for the full declared
extents, not merely the prefixes used on a particular path.

### Lifetime is not a block number

`pass_lifetime` opens the *actual* `pass_effect` witness. It identifies
the memory just after scratch allocation, the effect of the scan and the
memory released at return. The five cells are writable at entry and
just before release. After `Mem.free` not even index zero meets `forms`.
`lifetime_canary` also proves that `Mem.valid_block` still holds then:
CompCert hasn't forgotten it once issued the block number.

`convert_regions` applies [the converter proof](mini/semantics/clight/S9Result.v)
and returns a `region_result`. This includes the Clight call, `must_return`,
both reported cell loads, the original frame, and the lifetimes for the
query and, when applicable, writing pass. It re-establishes the caller
regions in the **final** memory, including the same input data. Thus
this isn't just a check on incoming arguments.

## 3B. Check the declared object too

Consider writing `size_t` through a pointer to storage declared as a
`void *` cell. On our layouts those two types have the same size,
alignment and CompCert access chunk. None of those facts turns the
pointer object into an unsigned integer object.

`schema` maps a subobject base to an optional pair of **Clight element
type and element count**. A size cell has count one. `declared` checks
the exact pair and `representation` checks `access_mode`, `sizeof` and
`alignof` against the chunk. `type_unique` shows why a proof for one
declaration cannot be reused at a different type or extent in the same
schema. We use the types of the selected layout, not distinct tags
for typedef names: in the 32/32 experiment the unit and size types
really do coincide.

`objects` adds this check to `regions`. Where does the declaration
for `text` come from? `allocated_types` shows that extending the schema
for the fresh scratch block preserves all the caller's declarations.
The body can use this local schema without handing out a new caller
contract when it returns.

`convert_objects` retains the first result and the same caller schema,
and produces actual Clight
`deref_loc` judgments for both size values and for each unit of the
preserved input and initialized output. `typed_store` connects a
writable unit and a valid value to `assign_loc` and a subsequent
`deref_loc`. `terminator_assignment` goes further: on the successful
writing path it extracts the intermediate memory of the second scan
and proves the final zero assignment from **that** memory to the
specified return memory.

This is a small, strict type discipline, not all of C's aliasing rules.
The schema is supplied separately from `Mem.mem`. It doesn't infer
declarations from bytes, check the layout of a surrounding C structure,
or establish a global inventory of all objects. The checks concern the
supplied subobjects. We don't implement unions, effective type changes,
character-type exceptions, pointer provenance through arbitrary casts,
or a general model of lifetime changes within a still-allocated block.

## What changed, and what can we read?

`prefix m r xs` combines an extent bound, valid unit values and concrete
loads of **that list**. It makes no assertion about the suffix. This
matters for both a fresh and a reused scratch array.

* `scanner_reads` connects a prefix index to the scanner's ordinary and
  quoted read statements. `scratch_prefix` gives the fragment call and
  the prefix it initialized.
* `append_prefix` preserves the old destination prefix and extends it by
  the accepted fragment, or by nothing on rejection. `emit_objects`
  composes the real fragment and append calls with typed reads of the
  fragment and resulting destination prefix. No initialization of the
  other scratch cells is required.
* `scan_objects` covers the *helper*, even on failure. `walk_units`
  proves validity of accumulated output without a success premise.
  The helper may have already copied a prefix before a later failure.
* The public theorem uses `stored`, not the helper's accumulated output.
  On success with room it includes the zero; on errors it is empty.
  `output_tail` derives `Mem.unchanged_on` for the bytes from the end
  of that prefix through the entire destination extent. Unchanged
  is not synonymous with either initialized or uninitialized.

## Try to break the distinction

These examples are checked propositions in `Objects.v`, not expected
failures of the proof script.

| Witness | What the proof distinguishes |
|---|---|
| `subobject_canary` | In a five-unit allocation, index one is writable relative to the large array but only formable relative to a one-unit subobject. Index two fails even formation there although CompCert pointer addition succeeds. The schema forbids widening the declared extent. |
| `prefix_canary` | After the real four-unit `?` fragment in fresh scratch, index three has an initialized read. Index four is readable storage, but the load returns `Vundef`, not an initialized unit. |
| `type_canary` | The packed memory passes the region test even though a schema declaring pointer cells in place of size cells fails the typed test. |
| `packed_objects` | Starting from any memory, allocate one block, with the pattern, destination and two cells at byte offsets 0, 8, 48 and 56. Both contracts admit the call. The nine units are `\A[^/]\z` and zero. |
| `packed_tail` | For empty input, five units including zero are initialized and the remaining four are unchanged. |
| `packed_short` | With the same `?` input, storage and limit five, a direct scanner call copies `\A` and returns overflow. The public call returns short and leaves **all nine** units alone. |

With the [Clight checker prerequisites](mini/semantics/clight/README.md)
and a fresh build directory, try:

```sh
cd maint/formal-verification/mini/semantics/clight
python3 -B run.py --bits 64 --width 16 --keep
```

Inspect the `Objects` module in `build64x16/Scan.v`. Compare
`Print Assumptions` for `convert_correct`, `Objects.convert_regions` and
`Objects.convert_objects`. The refinements introduce no admissions or
new axioms; the Rocq and CompCert dependencies of the call proof remain.

For bounds, lifetime of the temporary allocation and framing, 3A already
does most of the work. 3B buys a check that the caller and callee agree
on the object, at the price of supplying and maintaining a schema.
Neither experiment instruments every reduction to catch, for example, a
new discarded out-of-range expression. The proofs connect the stated
operations and outcomes to Clight2, not every evaluation order in C,
and neither is a proof of source safety for the production converter.
