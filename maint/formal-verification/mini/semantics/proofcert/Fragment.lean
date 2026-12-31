import MiniProof

open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 1800000
set_option maxRecDepth 4000

inductive Token where
  | start | stop | one | many | literal

def Token.kind : Token → I32
  | .start => 0 | .stop => 1 | .one => 2 | .many => 3 | .literal => 4

def special : List I32 := [92, 63, 42, 43, 124, 46, 94, 36, 123, 125, 91, 93, 40, 41]

def spelling (c : I32) : Token → List I32
  | .start => [92,65]
  | .stop => [92,122]
  | .one => [91,94,47,93]
  | .many => [91,94,47,93,42]
  | .literal => if c ∈ special then [92,c] else [c]

variable {S : ExtSpec} {ge : CGenv} {e : CEnv} {m : Mem} {p : Block} {c k : I32}

structure Scratch (e : CEnv) (m : Mem) (p : Block) (c : I32) : Prop where
  out : localVal e m 40 ptrTy .Mint64 (.Vptr p 0)
  arg : localVal e m 39 unitTy unitChunk (.Vint c)
  norm : UnitValue c
  pos : 1 ≤ p
  separateOut : Apart e 40 p
  separateArg : Apart e 39 p
  writable : ∀ i : Nat, i < 5 → m.validAccess unitChunk p (↑i * unitChunk.size) .Writable = true

abbrev testC (x : I32) := Expr.Ebinop .Oeq (readVar 39 unitTy) (intConst x) T7

theorem testUnit (h : localVal e m 39 unitTy unitChunk (.Vint c)) (x : I32) :
    EvalExpression S ge e m (testC x) E0 m (Val.ofBool (c == x)) := by
  refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.read rfl rfl) (.esr_val _ _) rfl) ?_
  pureExpr

theorem orTest {a : Expr} {b : Bool} (ha : a.typeof = T7)
    (he : EvalExpression S ge e m a E0 m (Val.ofBool b))
    (h : localVal e m 39 unitTy unitChunk (.Vint c)) (x : I32) :
    EvalExpression S ge e m (.Eseqor a (testC x) T7) E0 m (Val.ofBool (b || c == x)) := by
  cases he with
  | eval_expression_intro _ _ _ _ _ a' _ h₁ h₂ =>
    cases b
    · have hb : boolVal (Val.ofBool false) a.typeof m = some false := by rw [ha]; rfl
      have ht := testUnit (S := S) (ge := ge) h x
      cases ht with
      | eval_expression_intro _ _ _ _ _ a'' _ h₃ h₄ =>
        have hc : semCast (Val.ofBool (c == x)) (testC x).typeof typeBool m =
            some (Val.ofBool (false || c == x)) := by cases c == x <;> rfl
        exact .eval_expression_intro _ _ _ _ _ _ _
          (.eval_seqor_false _ _ _ _ _ E0 _ _ _ E0 _ _ _ _ h₁ h₂ hb h₃ h₄ hc) (.esr_val _ _)
    · exact .eval_expression_intro _ _ _ _ _ _ _
        (.eval_seqor_true _ _ _ _ _ _ _ _ _ h₁ h₂ (by rw [ha]; rfl)) (.esr_val _ _)

def orChain (a : Expr) (xs : List I32) := xs.foldl (fun t x => Expr.Eseqor t (testC x) T7) a

theorem orChain_eval {a : Expr} {b : Bool} (ha : a.typeof = T7)
    (he : EvalExpression S ge e m a E0 m (Val.ofBool b))
    (h : localVal e m 39 unitTy unitChunk (.Vint c)) (xs : List I32) :
    EvalExpression S ge e m (orChain a xs) E0 m (Val.ofBool (b || xs.contains c)) := by
  induction xs generalizing a b with
  | nil => simpa [orChain] using he
  | cons x xs ih =>
    have step := ih rfl (orTest ha he h x)
    simpa only [orChain, List.foldl_cons, List.contains_cons, Bool.or_assoc] using step

theorem special_eval (h : localVal e m 39 unitTy unitChunk (.Vint c)) :
    EvalExpression S ge e m (orChain (testC 92) special.tail) E0 m
      (Val.ofBool (decide (c ∈ special))) := by
  have step := orChain_eval rfl (testUnit (S := S) (ge := ge) h 92) h special.tail
  have eq : (c == 92 || special.tail.contains c) = decide (c ∈ special) := by
    apply Bool.eq_iff_iff.mpr
    simp only [Bool.or_eq_true, beq_iff_eq, List.contains_iff_mem, decide_eq_true_eq]
    exact (List.mem_cons).symm
  rwa [eq] at step

def Emits (S : ExtSpec) (ge : CGenv) (e : CEnv) (m : Mem) (p : Block)
    (s : Statement) (z : Int) (xs : List I32) (n : I32) :=
  ∃ mf, ExecStmt S ge e m s E0 mf (ret n) ∧ Writes p m z xs mf

variable {a : Expr} {s t : Statement} {z : Int} {xs : List I32} {n : I32}

theorem skipIf (ha : a.typeof = T7) (h : EvalExpression S ge e m a E0 m (.Vint 0))
    (k : Emits S ge e m p t z xs n) :
    Emits S ge e m p (.Ssequence (.Sifthenelse a s .Sskip) t) z xs n := by
  obtain ⟨mf, he, hw⟩ := k
  exact ⟨mf, seq (branch (d := false) h (by rw [ha]; rfl) (.exec_Sskip _ _)) he, hw⟩

theorem takeIf (ha : a.typeof = T7) (h : EvalExpression S ge e m a E0 m (.Vint 1))
    (k : Emits S ge e m p s z xs n) :
    Emits S ge e m p (.Ssequence (.Sifthenelse a s .Sskip) t) z xs n := by
  obtain ⟨mf, he, hw⟩ := k
  exact ⟨mf, .exec_Sseq_2 _ _ _ _ _ _ _ (branch (d := true) h (by rw [ha]; rfl) he)
    (by intro contra; cases contra), hw⟩

theorem testKind (hk : localVal e m 38 T7 .Mint32 (.Vint k)) (x : I32) :
    EvalExpression S ge e m (.Ebinop .Oeq (readVar 38 T7) (intConst x) T7) E0 m
      (Val.ofBool (k == x)) := by
  refine pureValue (.esr_binop _ _ _ _ _ _ _ (hk.read rfl rfl) (.esr_val _ _) rfl) ?_
  pureExpr

abbrev slot (i : I32) :=
  Expr.Ederef (.Ebinop .Oadd (readVar 40 ptrTy) (intConst i) ptrTy) unitTy

abbrev slotOfs (i : I32) :=
  Ptrofs.add 0 (Ptrofs.mul (Ptrofs.repr unitChunk.size) (Ptrofs.ofInts i))

theorem putUnit {x i : I32} {j : Nat} (h : Scratch e m p c)
    (hi : j < 5) (hz : z = ↑j * unitChunk.size) (ho : Ptrofs.unsigned (slotOfs i) = z)
    (hv : EvalSimpleRvalue ge e m a (.Vint x))
    (hc : semCast (.Vint x) a.typeof unitTy m = some (.Vint x))
    (hp : EvalExpr S ge e m .RV a E0 m a)
    (cont : ∀ m', Scratch e m' p c → Emits S ge e m' p t (z + unitChunk.size) xs n) :
    Emits S ge e m p (.Ssequence (.Sdo (.Eassign (slot i) a unitTy)) t) z (x :: xs) n := by
  have hw := h.writable j hi
  rw [← hz] at hw
  obtain ⟨m₁, hs⟩ := writable_store hw (.Vint x)
  have h₁ : Scratch e m₁ p c :=
    ⟨h.out.after h.pos h.separateOut hs, h.arg.after h.pos h.separateArg hs, h.norm, h.pos,
     h.separateOut, h.separateArg, fun j hj => writable_after (h.writable j hj) hs⟩
  obtain ⟨mf, he, rest⟩ := cont m₁ h₁
  have hl : EvalSimpleLvalue ge e m (slot i) p (slotOfs i) .Full :=
    .esl_deref _ _ _ _ (.esr_binop _ _ _ _ _ _ _ (h.out.read rfl rfl) (.esr_val _ _) rfl)
  refine ⟨mf, seq (simpleAssign (ch := unitChunk) hl hv hc rfl rfl (by rwa [ho]) ?_ hp) he,
    .cons hs rest⟩
  pureExpr

theorem doneEmit : Emits S ge e m p (.Sreturn (some (intConst n))) z [] n :=
  ⟨m, returnInt n, .nil _ _⟩

macro "emitAt " j:num " using " h:ident : tactic =>
  `(tactic| (refine putUnit (j := $j) $h (by decide) rfl rfl ?_ ?_ ?_ ?_
             · first | exact .esr_val _ _ | exact ($h).arg.read rfl rfl
             · first | rfl | exact ($h).norm.cast _
             · pureExpr
             intro _ $h))

macro "kindSkip " h:ident " at " x:num : tactic =>
  `(tactic| refine skipIf rfl (testKind $h $x) ?_)

macro "kindTake " h:ident " at " x:num : tactic =>
  `(tactic| refine takeIf rfl (testKind $h $x) ?_)

theorem fragment_body (S : ExtSpec) (ge : CGenv) (t : Token)
    (hk : localVal e m 38 T7 .Mint32 (.Vint t.kind)) (h : Scratch e m p c) :
    Emits S ge e m p fn_fragment.fnBody 0 (spelling c t) (BitVec.ofNat 32 (spelling c t).length) := by
  cases t
  · kindTake hk at 0
    emitAt 0 using h
    emitAt 1 using h
    exact doneEmit
  · kindSkip hk at 0
    kindTake hk at 1
    emitAt 0 using h
    emitAt 1 using h
    exact doneEmit
  · kindSkip hk at 0
    kindSkip hk at 1
    kindTake hk at 2
    emitAt 0 using h
    emitAt 1 using h
    emitAt 2 using h
    emitAt 3 using h
    exact doneEmit
  · kindSkip hk at 0
    kindSkip hk at 1
    kindSkip hk at 2
    kindTake hk at 3
    emitAt 0 using h
    emitAt 1 using h
    emitAt 2 using h
    emitAt 3 using h
    emitAt 4 using h
    exact doneEmit
  · kindSkip hk at 0
    kindSkip hk at 1
    kindSkip hk at 2
    kindSkip hk at 3
    have hc := special_eval (S := S) (ge := ge) h.arg
    rw [spelling]
    split
    · rename_i yes
      rw [decide_eq_true yes] at hc
      refine takeIf rfl hc ?_
      emitAt 0 using h
      emitAt 1 using h
      exact doneEmit
    · rename_i no
      rw [decide_eq_false no] at hc
      refine skipIf rfl hc ?_
      emitAt 0 using h
      exact doneEmit

#print axioms fragment_body
end Mini
