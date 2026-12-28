# PCRE2 open issues and pull requests

**28 December 2026 · 83 issues · 48 pull requests, including 6 drafts**

Start with the [reported crashes](#crashes-and-invalid-memory-access) and the
[10.50 regression](#lookbehind-and-newlines). The regression can silently skip
every other matching line in a global search. In a smaller example, **both the
interpreter and DFA miss a line that JIT finds**. A change to JIT alone will
not fix it.

For independent work, try the repeated atomic group in DFA ([#1213](https://github.com/PCRE2Project/pcre2/issues/1213)), the
caseless lookahead that fails in all three matchers ([#1216](https://github.com/PCRE2Project/pcre2/issues/1216)), or the JIT
subroutine call ([#1215](https://github.com/PCRE2Project/pcre2/issues/1215)). All three still fail locally and none has an obvious
open fix. For a small documentation change, pick **one** of the two patches
for [#1131](https://github.com/PCRE2Project/pcre2/issues/1131).

![Open issues and pull requests by topic; figures are also given in each section](triage-topics.svg)

**What is scheduled?** GitHub lists 26 issues and 15 PRs under
[10.51](https://github.com/PCRE2Project/pcre2/milestone/7), and 22 issues
under [Future](https://github.com/PCRE2Project/pcre2/milestone/4). The other
35 issues and 33 PRs have no milestone. That includes the 10.50 regression:
no milestone does not mean low priority.

**Find a topic:** [Crashes](#crashes-and-invalid-memory-access) ·
[Lookbehind](#lookbehind-and-newlines) · [Invalid UTF](#invalid-utf-and-match-positions) ·
[Matching](#matching-repeats-and-backtracking) · [Compiler](#compilation-and-optimization) ·
[Unicode](#unicode-and-substitution) · [JIT and performance](#jit-platforms-and-performance) ·
[pcre2grep and POSIX](#pcre2grep-and-posix) · [Proposals](#api-and-pattern-proposals) ·
[Tests and project work](#tests-and-project-work) · [Local comparisons](#local-comparisons)

## How to use this list

Each row describes one review or investigation. The first column lists every
open item **once** across the ten topic tables. A report and its proposed fix share a
row where possible. Counts are GitHub items, not distinct defects. A PR on
its own can report a bug. "Review" means there is code to consider, not that
it is ready to merge. Priorities and closure suggestions are recommendations.

1. Check the documented result and reproduce on current `main`. Separate
   failures in compilation from differences between matchers. For a change
   in behaviour, record the previous working release when known.
2. Compare examples before merging or closing anything. Keep different failing
   cases even when they need the same change. For alternatives, take one
   implementation and preserve useful tests from both.
3. Where the manual leaves a choice, agree on the result first. Then check
   the proposed fix against all affected matchers and code unit widths.
   For old reports, ask what still fails before requesting a rebase.

The [local comparisons](#local-comparisons) below are from `bef2466`, not PR
branches. Otherwise the evidence is the linked reports, discussions, PR
descriptions, changed file lists and reviews. This is a snapshot of GitHub's
open issues and PRs, not a review of every diff or a claim that every report
reproduces. No tickets were changed.

## Crashes and invalid memory access

**4 issues · 5 PRs**

| Open items | Where | What needs attention |
|---|---|---|
| [#1101](https://github.com/PCRE2Project/pcre2/issues/1101) | JIT | Reported crash with `(*THEN)` in a repeated atomic group. Recheck after recent JIT fixes. The comments also describe a separate wrong interpreter result; keep that example even if the crash is gone. |
| [#1185](https://github.com/PCRE2Project/pcre2/issues/1185) · [PR #1198](https://github.com/PCRE2Project/pcre2/pull/1198) · [PR #1206](https://github.com/PCRE2Project/pcre2/pull/1206) | JIT and match API | A zero-length subject can crash `pcre2_jit_match()`. [PR #1198](https://github.com/PCRE2Project/pcre2/pull/1198) treats `NULL` as empty; [PR #1206](https://github.com/PCRE2Project/pcre2/pull/1206) checks longer pointer advances. These are not substitutes. Settle what the fast path promises for `NULL` and check a non-null empty subject separately. |
| [#1079](https://github.com/PCRE2Project/pcre2/issues/1079) | Interpreter | A scan substring assertion temporarily changes the subject end. The report says a hard partial match leaves the wrong end in use with invalid UTF. Separate restoring the end from the question of whether partial matching should apply inside the assertion. |
| [#1173](https://github.com/PCRE2Project/pcre2/issues/1173) · [PR #1175](https://github.com/PCRE2Project/pcre2/pull/1175) | Compiler | The parser can mistake data for the end of the pattern in a lookbehind. Review the approved fix against the reported assertion failure, including the anchored case. |
| [PR #1204](https://github.com/PCRE2Project/pcre2/pull/1204) | pcre2grep | An incomplete `${` escape can make the program read beyond the terminating zero. Review the malformed-input error path. |
| [PR #1170](https://github.com/PCRE2Project/pcre2/pull/1170) | pcre2grep | An external command callout can refer to an unset capture before a set one. Check that it produces the intended empty argument without treating an unset offset as a position. |

## Lookbehind and newlines

**7 issues · 9 PRs**

The question linking these changes is **how far before the start offset can
matching need to look?** Checking too little can hide a real newline or word
boundary. Looking farther back without validating UTF is not a general fix.
Treat the JIT backward reads as a priority alongside the crash reports.

| Open items | Where | What needs attention |
|---|---|---|
| [#1209](https://github.com/PCRE2Project/pcre2/issues/1209) · [PR #1212](https://github.com/PCRE2Project/pcre2/pull/1212) · [PR #1083](https://github.com/PCRE2Project/pcre2/pull/1083) | Interpreter and DFA | In 10.50, multiline `^` can miss a newline just before the start offset with UTF and `ANY` or `ANYCRLF`. Use [#1209](https://github.com/PCRE2Project/pcre2/issues/1209) to track the regression. Compare the revised [PR #1212](https://github.com/PCRE2Project/pcre2/pull/1212) with [PR #1083](https://github.com/PCRE2Project/pcre2/pull/1083): both recognize encoded newlines directly. Keep tests for valid and invalid prefixes and CRLF; don't apply two versions of the same change. |
| [#960](https://github.com/PCRE2Project/pcre2/issues/960) · [Draft PR #1165](https://github.com/PCRE2Project/pcre2/pull/1165) | Compiler and DFA | Nested lookbehinds can need two characters when the compiler reports one. Review the draft's calculation of how far back a pattern can look, separately from how much text it consumes. Include `^` and word boundaries in follow-up tests. |
| [PR #1134](https://github.com/PCRE2Project/pcre2/pull/1134) · [PR #1135](https://github.com/PCRE2Project/pcre2/pull/1135) | JIT | **Alternatives.** Stop at the beginning of the UTF-checked text, or validate while reading backwards. Compare both on valid prefixes as well as invalid ones. A bound that is too short can change a correct answer. Decide how to handle recursion when the compiler cannot give a useful bound. |
| [#1072](https://github.com/PCRE2Project/pcre2/issues/1072) · [PR #1159](https://github.com/PCRE2Project/pcre2/pull/1159) | Compiler | A lookbehind inside `DEFINE` inside another lookbehind can escape length checks. Test calling the defined group. This is about visiting the definition, not just computing a larger maximum. |
| [#1105](https://github.com/PCRE2Project/pcre2/issues/1105) | Interpreter | An atomic group in a lookbehind misses its empty alternative. Compare with the non-atomic group and JIT before changing the length calculation. |
| [#358](https://github.com/PCRE2Project/pcre2/issues/358) | JIT | `\z` inside a variable-length lookbehind can succeed before the subject ends. Include this example when reviewing [PR #1004](https://github.com/PCRE2Project/pcre2/pull/1004), but verify it separately. |
| [#1051](https://github.com/PCRE2Project/pcre2/issues/1051) · [PR #1004](https://github.com/PCRE2Project/pcre2/pull/1004) | JIT and compiler | **First of three PRs.** Hard partial matching can hide a complete result. [PR #1004](https://github.com/PCRE2Project/pcre2/pull/1004) also changes assertions, `(*THEN)` and conditional lengths. Reviewers asked to separate compiler and JIT changes. |
| [PR #1005](https://github.com/PCRE2Project/pcre2/pull/1005) | JIT | **Second.** Advancing over a UTF character or CRLF can cross the offset limit. Also corrects the search for a pattern prefix. Compare the start positions with [PR #1124](https://github.com/PCRE2Project/pcre2/pull/1124). |
| [#974](https://github.com/PCRE2Project/pcre2/issues/974) · [PR #1006](https://github.com/PCRE2Project/pcre2/pull/1006) | JIT and interpreter | **Third.** The series reportedly fixes the lookahead inside a lookbehind in [#974](https://github.com/PCRE2Project/pcre2/issues/974). Test it after [PR #1004](https://github.com/PCRE2Project/pcre2/pull/1004) first: [#974](https://github.com/PCRE2Project/pcre2/issues/974) is a complete match, whereas [PR #1006](https://github.com/PCRE2Project/pcre2/pull/1006) adds five partial matching cases. Three require a choice about which matcher should change. |

Review **[PR #1004](https://github.com/PCRE2Project/pcre2/pull/1004) → [PR #1005](https://github.com/PCRE2Project/pcre2/pull/1005) → [PR #1006](https://github.com/PCRE2Project/pcre2/pull/1006)** in that order. They all target `main`,
but the later branches include the earlier changes. Don't review the common
commits three times.

## Invalid UTF and match positions

**9 issues · 7 PRs**

With `PCRE2_MATCH_INVALID_UTF`, invalid sequences separate valid fragments.
The beginning or end of a fragment is not necessarily the beginning or end
of the subject. The first four rows test different consequences of that rule.

| Open items | Where | What needs attention |
|---|---|---|
| [#1192](https://github.com/PCRE2Project/pcre2/issues/1192) · [PR #1195](https://github.com/PCRE2Project/pcre2/pull/1195) | Interpreter | An anchored match can move to a later fragment after failing at the requested position. Review the fix with a valid starting character and an invalid separator. |
| [#1180](https://github.com/PCRE2Project/pcre2/issues/1180) · [PR #1188](https://github.com/PCRE2Project/pcre2/pull/1188) | Interpreter | `ENDANCHORED` can accept a match before an invalid sequence. The patch checks the real end but reports a recursion error in another case. Resolve that change in result before merging. |
| [#1182](https://github.com/PCRE2Project/pcre2/issues/1182) | JIT | Multiline `^` succeeds just before invalid text after a newline. Keep this report. The two extra examples in the comments are already covered by [PR #1090](https://github.com/PCRE2Project/pcre2/pull/1090) and [#1074](https://github.com/PCRE2Project/pcre2/issues/1074). |
| [#1074](https://github.com/PCRE2Project/pcre2/issues/1074) · [PR #1208](https://github.com/PCRE2Project/pcre2/pull/1208) · [PR #1090](https://github.com/PCRE2Project/pcre2/pull/1090) | Interpreter and JIT | A trailing invalid unit can hide the last empty match. Compare the focused [PR #1208](https://github.com/PCRE2Project/pcre2/pull/1208) with the fragment changes in [PR #1090](https://github.com/PCRE2Project/pcre2/pull/1090). Take that fix once. Keep [PR #1090](https://github.com/PCRE2Project/pcre2/pull/1090)'s start-offset adjustment and pattern conversion changes separate. |
| [#1176](https://github.com/PCRE2Project/pcre2/issues/1176) · [PR #1179](https://github.com/PCRE2Project/pcre2/pull/1179) | JIT | An anchored match starts beyond the offset limit. Review the approved fix for the initial position, not just subsequent attempts. |
| [#1122](https://github.com/PCRE2Project/pcre2/issues/1122) · [PR #1124](https://github.com/PCRE2Project/pcre2/pull/1124) | JIT | Partial matching can search past `FIRSTLINE` or an offset limit. The PR also covers restarts after `(*SKIP)` in complete matching. Keep both sets of tests. |
| [#1183](https://github.com/PCRE2Project/pcre2/issues/1183) · [PR #1189](https://github.com/PCRE2Project/pcre2/pull/1189) | JIT | With `FIRSTLINE` and CRLF selected but no CRLF present, `$` should still match at the end. Review the approved fix with and without a newline. |
| [#1177](https://github.com/PCRE2Project/pcre2/issues/1177) | API | `PCRE2_INFO_ARGOPTIONS` includes the UTF bit implied by `MATCH_INVALID_UTF`. Choose between returning exactly the caller's bits, as documented, and documenting existing behaviour. Compare `ALLOPTIONS` and the legacy JIT option before changing compatibility. |
| [#588](https://github.com/PCRE2Project/pcre2/issues/588) | UTF validation | Broader proposal to validate during decoding. Compare costs and existing invalid UTF support; don't hold the specific boundary fixes for a redesign. |

## Matching, repeats and backtracking

**10 issues · 3 PRs**

| Open items | Where | What needs attention |
|---|---|---|
| [#1213](https://github.com/PCRE2Project/pcre2/issues/1213) | DFA | Repeating an atomic group can lose a match or return impossible lengths. Check both `^(?>ab)+c` on `ababc` and the list of all matches for `(?>ab)+` on `abababx`. |
| [#1215](https://github.com/PCRE2Project/pcre2/issues/1215) | JIT | Calling a group ending in a possessive repeat can miss a match. Keep both the numbered and named calls, and compare captures with the interpreter. |
| [PR #1217](https://github.com/PCRE2Project/pcre2/pull/1217) | Interpreter | `(*THEN)` after a successful positive assertion allows an earlier repeat to backtrack. The PR changes only the matcher; add a regression case. This differs from `(*THEN)` **inside** an assertion in [PR #1004](https://github.com/PCRE2Project/pcre2/pull/1004). |
| [#1202](https://github.com/PCRE2Project/pcre2/issues/1202) · [PR #1203](https://github.com/PCRE2Project/pcre2/pull/1203) | Interpreter | An ignored named `(*SKIP)` affects the next start position. The PR changes how marks are searched instead of rerunning the match. Review multiple named skips, callouts and work done before the match limit is reached. |
| [#1126](https://github.com/PCRE2Project/pcre2/issues/1126) · [PR #1169](https://github.com/PCRE2Project/pcre2/pull/1169) | JIT | `(*COMMIT)` discards a soft partial result. Test partial results from both the current attempt and an earlier one. |
| [#1108](https://github.com/PCRE2Project/pcre2/issues/1108) | Interpreter and JIT | A bounded repeat of a group that can match empty gives a shorter result than an unbounded repeat. Establish the intended stopping rule before changing either matcher. |
| [#925](https://github.com/PCRE2Project/pcre2/issues/925) | Interpreter | `(*ACCEPT)` inside a repeated group in an assertion can cause unexpected further matches. Check where the assertion should finish and which captures should survive. |
| [#357](https://github.com/PCRE2Project/pcre2/issues/357) | Interpreter versus JIT | Quantified `(*ACCEPT)` with `ENDANCHORED` and `NOTEMPTY` still differs. Check the order of these tests rather than assuming the JIT label identifies the faulty matcher. |
| [#359](https://github.com/PCRE2Project/pcre2/issues/359) | Interpreter and JIT | The old disagreement with `(*THEN)` and `ENDANCHORED` did not recur locally. Both returned just `a` on `aaaa`. Check why a shorter match is accepted before closing. |
| [#9](https://github.com/PCRE2Project/pcre2/issues/9) | Interpreter and JIT | Confining `(*SKIP)` to a subroutine is documented PCRE2 behaviour. Decide whether compatibility with Perl warrants a change; not a duplicate of [#1202](https://github.com/PCRE2Project/pcre2/issues/1202). |
| [#590](https://github.com/PCRE2Project/pcre2/issues/590) | Interpreter and JIT | Perl can unset a capture retained from an earlier repetition. Weigh changing existing capture results against keeping the documented difference. |

## Compilation and optimization

**12 issues · 6 PRs**

| Open items | Where | What needs attention |
|---|---|---|
| [#1218](https://github.com/PCRE2Project/pcre2/issues/1218) · [PR #1220](https://github.com/PCRE2Project/pcre2/pull/1220) | All three matchers | A `^` in an alternative repeated zero times can anchor the whole pattern. Review the fix with several alternatives and a following literal. |
| [#1216](https://github.com/PCRE2Project/pcre2/issues/1216) | All three matchers | A caseless lookahead and a later letter can match the same character. The minimum subject length is two instead of one. Disabling start optimizations restores the match. |
| [#1099](https://github.com/PCRE2Project/pcre2/issues/1099) · [PR #1125](https://github.com/PCRE2Project/pcre2/pull/1125) | Minimum length | An optional reference to the current group need not consume anything. Review simple and mutually recursive groups. Same symptom as [#1216](https://github.com/PCRE2Project/pcre2/issues/1216), different reason. |
| [#1100](https://github.com/PCRE2Project/pcre2/issues/1100) · [PR #1123](https://github.com/PCRE2Project/pcre2/pull/1123) | Auto-possessification | A following optional possessive group can be skipped. The preceding item must still allow backtracking. Check alternatives as well as the empty path. |
| [#1103](https://github.com/PCRE2Project/pcre2/issues/1103) | Auto-possessification | Two negated Unicode properties can overlap. Keep the script extension examples from the comments alongside the original property pair. |
| [Draft PR #1168](https://github.com/PCRE2Project/pcre2/pull/1168) | Auto-possessification | Approved but still a draft. A scan substring assertion resumes at the original position, so the next item does not necessarily follow the repeated text. Confirm readiness with the author. |
| [#1181](https://github.com/PCRE2Project/pcre2/issues/1181) · [PR #1186](https://github.com/PCRE2Project/pcre2/pull/1186) | Error offsets | Error 111 after `(?` can point inside a UTF character. Check the revised offset on multi-unit characters. |
| [#549](https://github.com/PCRE2Project/pcre2/issues/549) | Error offsets | Broader consistency work. Track the remaining errors for bad references, multiple `DEFINE` branches and `\K` in lookarounds separately from error 111. |
| [Draft PR #1158](https://github.com/PCRE2Project/pcre2/pull/1158) | Build configuration | Draft checks nesting and named group limits against what the compiler can represent. Test custom configurations at both sides of each limit. |
| [#1003](https://github.com/PCRE2Project/pcre2/issues/1003) · [#587](https://github.com/PCRE2Project/pcre2/issues/587) | Parser | Compare a higher-level representation with compiling the parsed pattern in one pass. Decide which existing passes would be removed and which consumers still need the compiled form. |
| [#659](https://github.com/PCRE2Project/pcre2/issues/659) | Parser | Reduce C stack use for deeply nested patterns. Measure stack use separately from the number of compilation passes. |
| [#406](https://github.com/PCRE2Project/pcre2/issues/406) | Repeated groups | Avoid copying a group's code for each repetition. Measure compiled size and check interpreter and JIT behaviour before raising any length limit. |
| [#589](https://github.com/PCRE2Project/pcre2/issues/589) | Character classes | Revisit simplification or caching of non-nested classes after recent compiler changes. Identify work still being repeated. |

## Unicode and substitution

**8 issues · 3 PRs**

| Open items | Where | What needs attention |
|---|---|---|
| [#1219](https://github.com/PCRE2Project/pcre2/issues/1219) | Unicode data | `Bidi_Mirrored` misses mathematical symbols such as the integral sign. Compare the full property, not just characters with a mirror partner, against the Unicode version shipped here. The reported count uses Unicode 16. |
| [#1214](https://github.com/PCRE2Project/pcre2/issues/1214) | Interpreter and JIT | Changing the order of Han and other characters changes the script run result. Check both accepted and rejected combinations in both orders. |
| [#1106](https://github.com/PCRE2Project/pcre2/issues/1106) · [PR #1056](https://github.com/PCRE2Project/pcre2/pull/1056) | All three matchers | `\X` splits a Prepend character from a following pictograph. Review the PR's Unicode grapheme break tests, including regional indicators. No second fix needed if the reported pair passes. |
| [PR #1207](https://github.com/PCRE2Project/pcre2/pull/1207) | Compiler | In caseless UCP mode the POSIX upper and lower classes miss letters of the opposite case. Compare with explicit Unicode properties and check the other POSIX classes. |
| [#1145](https://github.com/PCRE2Project/pcre2/issues/1145) | Word characters | UCP `\w` omits some marks and join controls that Perl includes, splitting words. Choose whether to expand the set or qualify the compatibility claim. Check `\b` as well. |
| [#1130](https://github.com/PCRE2Project/pcre2/issues/1130) | Substitution | Uppercasing can produce lowercase letters for some Greek and titlecase characters. Test directional case conversion separately from caseless matching. |
| [Draft PR #562](https://github.com/PCRE2Project/pcre2/pull/562) | Substitution | Old draft covering output overflow, termination and a crash. The maintainer asked whether it still applies. Request current failing cases or retire the draft. |
| [#514](https://github.com/PCRE2Project/pcre2/issues/514) | Case folding | Parked proposal to simplify special handling of letters with several case equivalents. Check the effect on JIT before reviving it. |
| [#242](https://github.com/PCRE2Project/pcre2/issues/242) | Properties | New syntax for Unicode blocks. Decide how to distinguish blocks from scripts and ranges, and account for generated table size. |
| [#763](https://github.com/PCRE2Project/pcre2/issues/763) | Subject encoding | Request to match UTF-16 and UTF-32 in the opposite byte order. Compare converting once with adding byte swapping to the matchers. |

## JIT platforms and performance

**17 issues · 5 PRs**

| Open items | Where | What needs attention |
|---|---|---|
| [#1187](https://github.com/PCRE2Project/pcre2/issues/1187) | Extended classes | **Possible closure after merged [PR #1194](https://github.com/PCRE2Project/pcre2/pull/1194).** The empty property operand no longer hides `5` in the local examples. Confirm on the original macOS arm64 platform before closing. |
| [#762](https://github.com/PCRE2Project/pcre2/issues/762) | ppc64 | Reported crash with the special executable allocator. Request a current platform retest and the result of the memory permission change. |
| [#162](https://github.com/PCRE2Project/pcre2/issues/162) | `fork()` | The protected executable allocator is reported not to work across a fork without `exec()`. Clarify supported usage and what belongs in SLJIT. |
| [#371](https://github.com/PCRE2Project/pcre2/issues/371) · [#212](https://github.com/PCRE2Project/pcre2/issues/212) | Linux and Darwin | Related but not duplicates. Linux reports pages writable and executable together; non-macOS Darwin needs a working allocator configuration. Verify platform defaults separately. |
| [PR #157](https://github.com/PCRE2Project/pcre2/pull/157) | Runtime detection | Since 10.45, `PCRE2_JIT_TEST_ALLOC` can check the allocator. The PR wants existing applications to benefit without adding a call. Decide whether that remaining change is desirable. |
| [#924](https://github.com/PCRE2Project/pcre2/issues/924) | ThreadSanitizer | The maintainer judged the page alignment report benign and the contributor agreed not to pursue a patch. Record the disposition and consider closing. |
| [#156](https://github.com/PCRE2Project/pcre2/issues/156) | JIT stack | The discussion settled on caller control of stack size. Close the sizing question if agreed; retain any reproducible performance difference separately. |
| [#654](https://github.com/PCRE2Project/pcre2/issues/654) · [#995](https://github.com/PCRE2Project/pcre2/issues/995) · [PR #1146](https://github.com/PCRE2Project/pcre2/pull/1146) | SIMD and Valgrind | Distinguish the amd64 Valgrind report, whether to enable SIMD in Valgrind builds, and the proposed guard-page tests. The tests have a portability cost and do not settle which Valgrind reports are expected. |
| [PR #1069](https://github.com/PCRE2Project/pcre2/pull/1069) | RISC-V | Proposed SIMD searches for single characters, pairs and required characters. Request representative hardware results and compare with the existing path. |
| [#263](https://github.com/PCRE2Project/pcre2/issues/263) | x86 | Older AVX discussion. Recheck current support and require identical match counts before drawing conclusions from timings. |
| [#1015](https://github.com/PCRE2Project/pcre2/issues/1015) | JIT | Some non-matches are rejected much faster by the interpreter using first or required code units. Compare those three cases before changing the JIT search. |
| [#1038](https://github.com/PCRE2Project/pcre2/issues/1038) · [#189](https://github.com/PCRE2Project/pcre2/issues/189) | Repeated searches | A caseless global search can repeatedly scan the remaining subject. Test a focused fix for [#1038](https://github.com/PCRE2Project/pcre2/issues/1038) separately from [#189](https://github.com/PCRE2Project/pcre2/issues/189)'s proposal to prepare a subject for many patterns. |
| [#851](https://github.com/PCRE2Project/pcre2/issues/851) · [#411](https://github.com/PCRE2Project/pcre2/issues/411) | Search optimization | A positive lookahead can prevent early rejection; alternatives can repeat work on a shared prefix. Benchmark these separately, preserving capture and alternative order. |
| [#930](https://github.com/PCRE2Project/pcre2/issues/930) · [PR #1055](https://github.com/PCRE2Project/pcre2/pull/1055) | Compilation time | Approved PR precomputes Unicode property bitmaps below 256. Compare compile time and table size with the reported slowdown. |
| [Draft PR #647](https://github.com/PCRE2Project/pcre2/pull/647) · [#1191](https://github.com/PCRE2Project/pcre2/issues/1191) | Character classes | Draft [Draft PR #647](https://github.com/PCRE2Project/pcre2/pull/647) combines Unicode categories into a bitset. [#1191](https://github.com/PCRE2Project/pcre2/issues/1191) asks the compiler to recognize classes matching every character. Neither duplicates [PR #1055](https://github.com/PCRE2Project/pcre2/pull/1055) or the wrong result in [#1187](https://github.com/PCRE2Project/pcre2/issues/1187). |

## pcre2grep and POSIX

**5 issues · 4 PRs**

| Open items | Where | What needs attention |
|---|---|---|
| [#1131](https://github.com/PCRE2Project/pcre2/issues/1131) · [PR #1171](https://github.com/PCRE2Project/pcre2/pull/1171) · [PR #1193](https://github.com/PCRE2Project/pcre2/pull/1193) | Manual | **Duplicate PRs.** Choose one wording. The first attempt on a line can match an empty string; subsequent attempts disallow empty matches. Explain the difference between selecting a line and printing matches. |
| [#1128](https://github.com/PCRE2Project/pcre2/issues/1128) · [PR #1149](https://github.com/PCRE2Project/pcre2/pull/1149) | Fixed strings | `-F` rejects combinations including `-u`, `-U` and `-M`. The PR also changes which library options `PCRE2_LITERAL` permits. Review whole-word and whole-line matching before treating it as a command-line fix. |
| [PR #1172](https://github.com/PCRE2Project/pcre2/pull/1172) | Capture output | When the match data is too small, a return value of zero does not mean no captures were saved. Check numbered output and `$&` with a low capture limit. |
| [#779](https://github.com/PCRE2Project/pcre2/issues/779) | Formatting | Choose between grep-compatible initial tabs (`-T`) and more general column formatting. Start with examples of prefixed lines. |
| [#1024](https://github.com/PCRE2Project/pcre2/issues/1024) | Large files | Use file offsets that can represent large files even on 32-bit systems. Check seeking and reported positions on POSIX and Windows. |
| [#1025](https://github.com/PCRE2Project/pcre2/issues/1025) | POSIX wrapper | Widening `regoff_t` changes the layout seen by existing callers. Plan binary compatibility using the MapServer example; not required to fix file seeking in pcre2grep. |

## API and pattern proposals

**8 issues · 2 PRs**

| Open items | Where | What needs attention |
|---|---|---|
| [#1160](https://github.com/PCRE2Project/pcre2/issues/1160) · [#730](https://github.com/PCRE2Project/pcre2/issues/730) | Match limits | Limiting total work and pausing a match for later resumption are different goals. Define what work counts first. Resuming also requires keeping match state. |
| [PR #1200](https://github.com/PCRE2Project/pcre2/pull/1200) · [#847](https://github.com/PCRE2Project/pcre2/issues/847) | Match results | The PR returns marks eligible for named `(*SKIP)` and their positions. The issue wants a variable number of captures with IDs. Decide what survives backtracking for each; a mark is not a captured substring. |
| [#1044](https://github.com/PCRE2Project/pcre2/issues/1044) | C++ | A header-only wrapper is possible. The discussion is waiting for more demand before taking on maintenance. |
| [#861](https://github.com/PCRE2Project/pcre2/issues/861) | Parsing | Let the compiler stop at a delimiter. Specify what happens inside quoted text, escapes and classes. |
| [#650](https://github.com/PCRE2Project/pcre2/issues/650) | Perl syntax | Decide whether `\Q...\E` inside a counted quantifier should work as in Perl, accounting for Perl's processing before compilation. |
| [#761](https://github.com/PCRE2Project/pcre2/issues/761) | Nested pairs | Compare proposed shorthand for balanced pairs with recursion and `DEFINE`, including mixed kinds of brackets. |
| [#268](https://github.com/PCRE2Project/pcre2/issues/268) | Implicit `(*SKIP)` | Two proposed options change where the next attempt starts. The maintainer questioned the use case. Ask for an example not served by explicit verbs or decline. |
| [PR #1178](https://github.com/PCRE2Project/pcre2/pull/1178) | Public header | Optional Clang bounds annotations for `pcre2_get_error_message()`. The discussion favours waiting for wider compiler availability. |

## Tests and project work

**3 issues · 4 PRs**

| Open items | Where | What needs attention |
|---|---|---|
| [PR #1205](https://github.com/PCRE2Project/pcre2/pull/1205) | Test output | A verbose modifier would make invisible matches easier to inspect. Explain how offsets differ between Perl and PCRE2 in UTF mode. |
| [PR #1167](https://github.com/PCRE2Project/pcre2/pull/1167) | JIT tests | Lower the match limit to shorten deliberate failures. Check that the same cases still reach the intended error and others still complete. |
| [Draft PR #1166](https://github.com/PCRE2Project/pcre2/pull/1166) | CI | Draft using native Arm64, cross-compilation and parallel jobs. Compare elapsed time without losing configuration coverage. |
| [#601](https://github.com/PCRE2Project/pcre2/issues/601) · [PR #1110](https://github.com/PCRE2Project/pcre2/pull/1110) | Coverage | Separate reporting untested lines from the proposed extra tests of substitution, pattern conversion and serialization in the fuzzer. |
| [#1190](https://github.com/PCRE2Project/pcre2/issues/1190) | Contributors | Welcome and review guidance, not an unresolved defect. Keep it easy for new contributors to find. |
| [#1156](https://github.com/PCRE2Project/pcre2/issues/1156) | Funding | GitHub Sponsors and other ways to fund review work. Needs a project decision, not a code change. |

## Local comparisons

![Selected matches by interpreter, JIT and DFA; exact results follow](triage-matches.svg)

Linux x86-64, CMake, 8-bit PCRE2 10.51-DEV with JIT and Unicode 17.0,
SLJIT `901c3dc`. Run `pcre2test -8 -q` with the pattern in double quotes
followed by the listed modifiers and `jit`. Put the subject on the next line,
then repeat it with `\=no_jit` for the interpreter and `\=dfa` where shown.
Leave a blank line between patterns. For example:

```text
"^b"multiline,utf,newline=anycrlf,jit
 a\nb\=offset=2
 a\nb\=offset=2,no_jit
 a\nb\=offset=2,dfa
```

**Empty** means a successful zero-length match. **Unsupported** is DFA error
−42, not a failed match. A dash means not run. The table shows the overall
match, not captures. Agreement alone does not establish correctness.

| Item | Pattern and modifiers | Subject and options | Interpreter | JIT | DFA |
|---|---|---|---|---|---|
| [#1209](https://github.com/PCRE2Project/pcre2/issues/1209) | `^b` multiline,utf,newline=anycrlf | `a\nb\=offset=2` | No match | `b` | No match |
| [#1213](https://github.com/PCRE2Project/pcre2/issues/1213) | `^(?>ab)+c` | `ababc` | `ababc` | `ababc` | No match |
| [#1216](https://github.com/PCRE2Project/pcre2/issues/1216) | `(?=a)b?A` caseless | `A` | No match | No match | No match |
| [#1216](https://github.com/PCRE2Project/pcre2/issues/1216) | Same, add no_start_optimize | `A` | `A` | `A` | `A` |
| [#1218](https://github.com/PCRE2Project/pcre2/issues/1218) | `(\|^){0}b` | `ab` | No match | No match | No match |
| [#1187](https://github.com/PCRE2Project/pcre2/issues/1187) | `(?[ [^\P{L}\p{L}] + [5] ])` utf | `5` | `5` | `5` | `5` |
| [#1219](https://github.com/PCRE2Project/pcre2/issues/1219) | `\p{Bidi_Mirrored}` utf | `\x{222b}` | No match | No match | No match |
| [#974](https://github.com/PCRE2Project/pcre2/issues/974) | `(?<=a?(?=b))b` | `ab` | `b` | No match | Unsupported |
| [#1105](https://github.com/PCRE2Project/pcre2/issues/1105) | `(?<=(?>a\|))a` | `a` | No match | `a` | Unsupported |
| [#358](https://github.com/PCRE2Project/pcre2/issues/358) | `(?<=a?b\z)` | `abc` | No match | Empty | Unsupported |
| [#357](https://github.com/PCRE2Project/pcre2/issues/357) | `(*ACCEPT)*a` endanchored | `a\=notempty` | `a` | No match | — |
| [#359](https://github.com/PCRE2Project/pcre2/issues/359) | `a+?(*THEN)` endanchored | `aaaa` | `a` | `a` | — |
| [#1202](https://github.com/PCRE2Project/pcre2/issues/1202) | `(?:ab(*:A)\|.(*SKIP))(*SKIP:A)b` mark | `aab` | `ab` | No match, mark A | — |
| [PR #1217](https://github.com/PCRE2Project/pcre2/pull/1217) | `a*(?=a)(*THEN)aa` | `aaaa` | `aaaa` | No match | — |
| [#1215](https://github.com/PCRE2Project/pcre2/issues/1215) | `(?<n>\x22[^\x22]*\x22)=\d\|(?&n);` | `"abc";` | `"abc";` | No match | — |
| [#1182](https://github.com/PCRE2Project/pcre2/issues/1182) | `(?m)\n^` utf,ucp,match_invalid_utf | `a\x0a\xffb` | No match | LF | — |
| [#1192](https://github.com/PCRE2Project/pcre2/issues/1192) | `a` anchored,match_invalid_utf | `b\x80a` | `a` | No match | — |
| [#1180](https://github.com/PCRE2Project/pcre2/issues/1180) | `a` utf,match_invalid_utf,endanchored | `a\xe0` | `a` | No match | — |
| [#1183](https://github.com/PCRE2Project/pcre2/issues/1183) | `$` firstline,newline=crlf | `r` | Empty | No match | — |
| [#1214](https://github.com/PCRE2Project/pcre2/issues/1214) | `^(*sr:.+)$` utf | `\x{4e00}\x{ac00}\x{3105}` | Whole subject | Whole subject | — |
| [#1214](https://github.com/PCRE2Project/pcre2/issues/1214) | Same | `\x{ac00}\x{4e00}\x{3105}` | No match | No match | — |

For [#1187](https://github.com/PCRE2Project/pcre2/issues/1187), JIT also matched `5` with union (`|`), symmetric difference
(`^`) and `[[^\P{L}\p{L}]||[5]]` with `alt_extended_class`. This is evidence
for a retest, not proof of which commit changed the result.
