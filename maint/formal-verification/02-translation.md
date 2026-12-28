# 2. Proving a translation

[Contents](README.md) · [Previous: Contract](01-contract.md) · [Next: Memory](03-memory.md)

Suppose a maintenance change prints a bare `.` for a glob dot. The
output still compiles. It may even pass every test whose subject ends
in a dot. We want a statement that forces us to consider `abx` too:

```text
For every glob g and subject s,
    interpreting T(g) on s returns true  if and only if  g ⊨ s.
```

The forward implication rules out false positives (**soundness**); the
reverse rules out false negatives (**completeness**). Merely proving
soundness would let us implement the converter by always printing `(?!)`.

## A proof you can replay

Use all the `coq` blocks below, in order, as `Glob.v`. The commands
here use Coq 8.18.0, before its renaming to Rocq. In the directory
containing `Glob.v` run `coqc Glob.v`. Alternatively open the file in
an interactive editor and step through one period at a time. Watch the
goal *before* each tactic. The [Rocq reference](https://rocq-prover.org/doc/)
has the current tool and library names.

### Specify the source without writing a matcher

```coq
From Coq Require Import List Arith Bool Lia.
Import ListNotations.

Inductive atom := A | Dot | Any.

Definition holds (a : atom) (x : nat) : Prop :=
  match a with
  | A => x = 97
  | Dot => x = 46
  | Any => x <> 47
  end.

Definition accepts := Forall2 holds.
```

`atom` has exactly three constructors. A glob is a `list atom`, not a
string that might contain bad syntax. The missing parser is intentional:
the caller of our theorem must establish that the bytes decode to this
list. `nat` is an arbitrary natural number; we use ASCII values for `a`,
`.` and `/`. Subjects can even contain numbers above 255. The theorem
will apply in particular to lists of bytes.

`Prop` means a proposition, something we can prove. `Forall2 holds`
relates two empty lists, or two nonempty lists when `holds` relates
their heads and `Forall2 holds` relates their tails. This is exactly
the four rules of chapter 1, packaged as a library relation. It does
not know anything about PCRE2 syntax.

### Print actual code units

```coq
Definition front := [40; 63; 115; 41; 92; 65].  (* (?s)\A *)
Definition back := [92; 122].                   (* \z *)

Definition emit (a : atom) : list nat :=
  match a with
  | A => [97]
  | Dot => [92; 46]
  | Any => [91; 94; 47; 93]
  end.

Fixpoint body (g : list atom) : list nat :=
  match g with
  | [] => back
  | a :: rest => emit a ++ body rest
  end.

Definition print_glob g := front ++ body g.
Compute print_glob [A; Any; Dot].
```

`++` joins lists; `::` adds a single element. `Fixpoint` is a recursive
definition. Rocq accepts `body` because `rest` is structurally smaller
than `g`. The empty case prints the end anchor, not the C terminator.
The computed list should have 15 elements.

### Give the target its own semantics

Here is a tiny executable interpreter. It reads the target bytes
directly. It does not call `emit`, look at a glob, or use `holds`.
It recognizes only the target forms we need. Returning false for
unrecognized text conflates a syntax error with a failed match; we
will say precisely what that costs below.

```coq
Fixpoint run (r s : list nat) {struct s} : bool :=
  match s with
  | [] =>
      match r with
      | [92; 122] => true
      | _ => false
      end
  | x :: xs =>
      match r with
      | 97 :: t => (x =? 97) && run t xs
      | 92 :: 46 :: t => (x =? 46) && run t xs
      | 91 :: 94 :: 47 :: 93 :: t => negb (x =? 47) && run t xs
      | _ => false
      end
  end.

Definition interpret (r s : list nat) : bool :=
  match r with
  | 40 :: 63 :: 115 :: 41 :: 92 :: 65 :: t => run t s
  | _ => false
  end.

Example newline : interpret (print_glob [A; Any; Dot]) [97; 10; 46] = true.
Proof. reflexivity. Qed.
Example separator : interpret (print_glob [A; Any; Dot]) [97; 47; 46] = false.
Proof. reflexivity. Qed.
```

`=?` produces a Boolean, whereas `=` in `holds` states a proposition.
`reflexivity` works because both sides compute to the same value.
These two tiny proofs are still just examples. Notice the termination
argument for `run`: each recursive call consumes one **subject**
element, although the regex shrinks by one, two or four units. No
argument like this will work unchanged for zero-width assertions.

### Find the right induction hypothesis

Try removing `a` from `(?s)\Aa[^/]\.\z` after matching it. What
remains is `[^/]\.\z`, **not** `(?s)\A[^/]\.\z`. A theorem beginning
with the front matter is awkward to reuse. Prove the stronger, more
useful fact about `run` and `body` at an arbitrary suffix first.

For a wildcard and a nonempty subject, the calculation is:

```text
run (body (Any :: g)) (x :: xs) = true
    iff x ≠ 47 and run (body g) xs = true     by reading [^/]
    iff x ≠ 47 and accepts g xs               by induction
    iff accepts (Any :: g) (x :: xs)          by the source rule
```

The middle step needs the result for **any** `xs`, not only the
original subject. That is why we introduce `g` but leave `s` universally
quantified when starting induction.

```coq
Lemma cons_rule a g x xs :
  accepts (a :: g) (x :: xs) <-> holds a x /\ accepts g xs.
Proof.
  unfold accepts. split.
  - intro H. inversion H. subst. auto.
  - intros [Hhead Htail]. constructor; assumption.
Qed.

Lemma body_correct : forall g s, run (body g) s = true <-> accepts g s.
Proof.
  intro g. induction g as [|a g IH].
  - intros [|x xs].
    + split; intro; [constructor | reflexivity].
    + split; intro H; [discriminate | inversion H].
  - intros [|x xs].
    + split; intro H; [destruct a; discriminate | inversion H].
    + rewrite cons_rule. destruct a; cbn [body emit app run holds];
        rewrite andb_true_iff, IH.
      * rewrite Nat.eqb_eq. reflexivity.
      * rewrite Nat.eqb_eq. reflexivity.
      * rewrite negb_true_iff, Nat.eqb_neq. reflexivity.
Qed.

Theorem translation : forall g s,
  interpret (print_glob g) s = true <-> accepts g s.
Proof. intros g s. apply body_correct. Qed.

Print Assumptions translation.
```

The first lemma unpacks the only possible derivation for two nonempty
lists. `inversion` asks which constructors could have produced the
evidence. In the main proof, the two `intros [|x xs]` split subjects into
empty and nonempty cases. `discriminate` rejects an impossible Boolean
equality. `cbn` computes just enough to expose the head test;
`andb_true_iff` turns Boolean conjunction into logical conjunction.
The last three lines bridge Boolean tests to propositions. The final
theorem costs almost nothing because the fixed header computes away.

`Qed` asks the kernel to check the proof term built by the tactics.
`Print Assumptions` should say `Closed under the global context`.
That checks for axiom dependencies, **not** for a misreading of the
manual. For instance, the decision to use 47 for the separator is in
our definitions, not listed as an axiom.

### Prove a second property for the C programmer

The size calculation needs no subjects. Each atom prints at most four
units. Keep the two units of `back` in the induction invariant:

```coq
Lemma body_bound : forall g, length (body g) <= 2 + 4 * length g.
Proof.
  intro g. induction g as [|a g IH].
  - reflexivity.
  - change (length (emit a ++ body g) <= 2 + 4 * S (length g)).
    rewrite app_length. destruct a; simpl length; lia.
Qed.

Theorem space : forall g, length (print_glob g) + 1 <= 9 + 4 * length g.
Proof.
  intro g. unfold print_glob. rewrite app_length.
  pose proof (body_bound g). unfold front. simpl length. lia.
Qed.

Print Assumptions space.
```

`S` means successor. `lia` solves linear integer arithmetic, here
after the list lengths have been exposed. This proof counts the final
zero **once**, outside the recursive call. It says nothing about whether
`9 + 4*n` wraps in C.

## What would break this proof?

Change only the wildcard's emitted `47` to `46`. The header and length
proofs still make sense. The target interpreter cannot recognize the new
class, and `newline` no longer computes to true. More fundamentally,
the wildcard case can no longer reduce to the goal about the tail.
Failure to prove something is not by itself a disproof; here the
one-atom glob `?` and subject `a` are a concrete counterexample in the
model.

Could the printer emit unrecognized text for some glob and get away
with it because `run` returns false? Not for every subject of that glob:
every source glob here has a witness. Replace each `Any` with `a` and
keep the literals. Induction using `cons_rule` proves acceptance.
Completeness therefore forces a successful run for that witness. This
does **not** prove that `pcre2_compile` accepts the bytes, especially
for unbounded lengths. That requires a theorem about another program.

**Exercise.** Add literal `/` as a fourth atom. What stays true?

**Solution.** Add an equality-to-47 source rule, emit `[47]`, and
interpret `47 :: t` with an equality test. Add the corresponding
`Nat.eqb_eq` case. The size bound still holds. Do not change `Any`:
the prohibition is on a wildcard consuming a separator, not on the
subject containing one. This is a small example of why a precondition
excluding all subjects with `/` would be a poor shortcut.
