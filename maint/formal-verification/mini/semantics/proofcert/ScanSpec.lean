import Invariant

open CompCert SafeCompCert.CsemDirect.Bigstep
namespace Mini

structure Pass where
  rc : I32
  text : List I32
  offset : Nat

def nextToken (c : I32) : Token :=
  if c = 63 then .one else if c = 42 then .many else .literal

theorem spelling_valid (c : I32) (t : Token) (h : UnitValue c) :
    (spelling c t).length ≤ 5 ∧ ∀ x ∈ spelling c t, UnitValue x := by
  cases t <;> simp only [spelling]
  all_goals try split
  all_goals simp only [List.length_cons, List.length_nil, List.mem_cons,
    List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq]
  all_goals repeat' first | exact h | rfl | decide | apply And.intro

def scanRest (l i : Nat) (w : List I32) : List I32 → Pass
  | [] =>
    if w.length + 2 ≤ l then ⟨0,w ++ [92,122],i⟩ else ⟨2,w,i⟩
  | c :: rest =>
    if c = 92 then
      match rest with
      | [] => ⟨1,w,i⟩
      | x :: xs =>
        let frag := spelling x .literal
        if w.length + frag.length ≤ l then scanRest l (i+2) (w ++ frag) xs else ⟨2,w,i⟩
    else
      let frag := spelling c (nextToken c)
      if w.length + frag.length ≤ l then scanRest l (i+1) (w ++ frag) rest else ⟨2,w,i⟩

def scanSpec (limit : Nat) (g : List I32) : Pass :=
  if 2 ≤ limit then scanRest limit 0 [92,65] g else ⟨2,[],0⟩

structure Post (a : PassArgs) (m₀ mf : Mem) (r : Pass) : Prop
    extends External a m₀ mf r.text where
  count : Read64 mf a.used r.text.length
  offset : Read64 mf a.off r.offset

def ScanTheorem := ∀ (S : ExtSpec) {a : PassArgs} {m₀ : Mem}, Pre a m₀ →
    ∃ mf, EvalFuncall S globals m₀ (.Internal fn_scan) a.values E0 mf
      (.Vint (scanSpec a.limit a.glob).rc) ∧ Post a m₀ mf (scanSpec a.limit a.glob)

theorem rest_success (l i : Nat) (w g : List I32) (ok : (scanRest l i w g).rc = 0) :
    let r := scanRest l i w g
    w.length ≤ r.text.length ∧ r.text.length ≤ l ∧ r.offset = i + g.length ∧
      ∀ l', r.text.length ≤ l' → scanRest l' i w g = r := by
  cases g with
  | nil =>
    rw [scanRest] at ok ⊢
    split at ok <;> rename_i h
    · simp only [ite_eq_left h, List.length_append, List.length_cons, List.length_nil, Nat.add_zero]
      refine ⟨Nat.le_add_right _ _, h, trivial, ?_⟩
      intro l' fit
      rw [scanRest,ite_eq_left fit]
    · exact absurd ok (show (2 : I32) ≠ 0 by decide)
  | cons c rest =>
    rw [scanRest.eq_def] at ok ⊢
    dsimp only at ok ⊢
    by_cases esc : c = 92
    · rw [ite_eq_left esc] at ok ⊢
      cases rest with
      | nil => exact absurd ok (show (1 : I32) ≠ 0 by decide)
      | cons x xs =>
        dsimp only at ok ⊢
        split at ok <;> rename_i fit
        · rw [ite_eq_left fit]
          obtain ⟨le,small,endAt,ih⟩ := rest_success l (i+2) (w ++ spelling x .literal) xs ok
          rw [List.length_append] at le
          refine ⟨by omega,small,by simp only [List.length_cons]; omega,?_⟩
          intro l' room
          rw [scanRest.eq_def]
          dsimp only
          rw [ite_eq_left esc,ite_eq_left (Nat.le_trans le room)]
          exact ih l' room
        · exact absurd ok (show (2 : I32) ≠ 0 by decide)
    · rw [ite_eq_right esc] at ok ⊢
      split at ok <;> rename_i fit
      · rw [ite_eq_left fit]
        obtain ⟨le,small,endAt,ih⟩ :=
          rest_success l (i+1) (w ++ spelling c (nextToken c)) rest ok
        rw [List.length_append] at le
        refine ⟨by omega,small,by simp only [List.length_cons]; omega,?_⟩
        intro l' room
        rw [scanRest.eq_def]
        dsimp only
        rw [ite_eq_right esc,ite_eq_left (Nat.le_trans le room)]
        exact ih l' room
      · exact absurd ok (show (2 : I32) ≠ 0 by decide)
termination_by g.length

theorem second_pass {l l' : Nat} {g : List I32} (ok : (scanSpec l g).rc = 0)
    (fit : (scanSpec l g).text.length ≤ l') : scanSpec l' g = scanSpec l g := by
  unfold scanSpec at *
  split at ok <;> rename_i h
  · rw [ite_eq_left h] at fit ⊢
    obtain ⟨le,_,_,ih⟩ := rest_success _ _ _ _ ok
    rw [ite_eq_left (show 2 ≤ l' from Nat.le_trans le fit)]
    exact ih _ fit
  · contradiction

theorem success_info {l : Nat} {g : List I32} (ok : (scanSpec l g).rc = 0) :
    (scanSpec l g).text.length ≤ l ∧ (scanSpec l g).offset = g.length := by
  unfold scanSpec at *
  split at ok <;> rename_i h
  · rw [ite_eq_left h]
    obtain ⟨_,le,off,_⟩ := rest_success _ _ _ _ ok
    exact ⟨le,off.trans (Nat.zero_add _)⟩
  · contradiction

end Mini
