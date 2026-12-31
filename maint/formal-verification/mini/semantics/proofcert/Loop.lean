import Decode
open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 2000000
set_option maxRecDepth 5000

abbrev epilogue := Statement.Ssequence (offsetStmt (readVar 50 T3))
  (.Ssequence (anchor 1) (.Ssequence appendTest (.Sreturn (some (intConst 0)))))

structure Done (a : PassArgs) (m₀ m : Mem) (r : Pass) : Prop extends Core a m₀ m r.text where
  count : Read64 m a.used r.text.length
  offset : Read64 m a.off r.offset

-- Keep the two possible ways out of the loop separate in the induction.
def LoopRun (S : ExtSpec) (a : PassArgs) (m₀ m : Mem) (r : Pass) : Prop :=
  ∃ mf, Done a m₀ mf r ∧
    (ExecStmt S globals (scanEnv m₀.nextblock) m scanLoop E0 mf (ret r.rc) ∨
     ∃ mid, ExecStmt S globals (scanEnv m₀.nextblock) m scanLoop E0 mid .normal ∧
       ExecStmt S globals (scanEnv m₀.nextblock) mid epilogue E0 mf (ret r.rc))

variable {S : ExtSpec} {a : PassArgs} {m₀ m m' m₁ m₂ m₃ m₄ : Mem}
  {w xs : List I32} {i j : Nat} {x : I32} {t : Token} {r : Pass}

theorem LoopRun.seq (h : LoopRun S a m₀ m r) :
    ∃ mf, ExecStmt S globals (scanEnv m₀.nextblock) m (after 5 fn_scan.fnBody)
      E0 mf (ret r.rc) ∧ Done a m₀ mf r := by
  obtain ⟨mf,done,exit | ⟨mid,loop,endRun⟩⟩ := h
  · exact ⟨mf,.exec_Sseq_2 _ _ _ _ _ _ _ exit (by intro contra; cases contra),done⟩
  · exact ⟨mf,Mini.seq loop endRun,done⟩

theorem Cursor.stop (h : Cursor a m₀ m w i) (hi : i < a.glob.length)
    (body : ExecStmt S globals (scanEnv m₀.nextblock) m scanBody E0 m' (ret r.rc))
    (done : Done a m₀ m' r) : LoopRun S a m₀ m r := by
  have test := h.guard (S := S) (Nat.le_of_lt hi)
  rw [decide_eq_true hi] at test
  exact ⟨m',done,.inl (.exec_Swhile_stop _ _ _ _ E0 _ _ E0 _ _ _ test rfl body (.return _))⟩

theorem Cursor.more (h : Cursor a m₀ m w i) (hi : i < a.glob.length)
    (body : ExecStmt S globals (scanEnv m₀.nextblock) m scanBody E0 m' .normal)
    (rest : LoopRun S a m₀ m' r) : LoopRun S a m₀ m r := by
  have test := h.guard (S := S) (Nat.le_of_lt hi)
  rw [decide_eq_true hi] at test
  obtain ⟨mf,done,exit | ⟨mid,loop,endRun⟩⟩ := rest
  · exact ⟨mf,done,.inl (.exec_Swhile_loop _ _ _ _ E0 _ _ E0 _ _ E0 _ _
      test rfl body .normal exit)⟩
  · exact ⟨mf,done,.inr ⟨mid,.exec_Swhile_loop _ _ _ _ E0 _ _ E0 _ _ E0 _ _
      test rfl body .normal loop,endRun⟩⟩

theorem Cursor.endRun (S : ExtSpec) (h : Cursor a m₀ m w i) (eq : i = a.glob.length) :
    LoopRun S a m₀ m (scanRest a.limit i w []) := by
  subst i
  have test := h.guard (S := S) (Nat.le_refl _)
  rw [decide_eq_false (Nat.lt_irrefl _)] at test
  have loop : ExecStmt S globals (scanEnv m₀.nextblock) m scanLoop E0 m .normal :=
    .exec_Swhile_false _ _ _ _ _ _ _ test rfl
  obtain ⟨m₁,e₁,h₁,off,hs⟩ := h.setOff (S := S) (i := a.glob.length)
    (h.length.read rfl rfl) rfl (by pureExpr)
  have cnt := Mem.load_store_other h.pre.offPos hs h.count (.inl h.pre.distinct)
  have u := h.pre.usedOld
  have o := h.pre.offOld
  obtain ⟨m₂,e₂,h₂,data,keep⟩ := h₁.emit (anchorArgs S _ _ .stop)
  have cnt' := keep h₁.current.usedOld (by blockArith) (by blockArith) cnt
  have off' := keep h₁.current.offOld (by blockArith) (by blockArith) off
  obtain ⟨mf,e₃,h₃,cnt'',rest⟩ := h₂.add S cnt' data
  have off'' := rest h₂.current.offOld h.pre.distinct.symm h.pre.dstOff off'
  rw [scanRest]
  split <;> rename_i fit
  · change w.length + (spelling 0 .stop).length ≤ a.limit at fit
    simp only [acc,ite_eq_left fit] at e₃ h₃ cnt''
    exact ⟨mf,⟨h₃,cnt'',off''⟩,.inr ⟨m,loop,seq e₁ (seq e₂ (seq e₃ (returnInt 0)))⟩⟩
  · change ¬ w.length + (spelling 0 .stop).length ≤ a.limit at fit
    simp only [acc,ite_eq_right fit] at e₃ h₃ cnt''
    exact ⟨mf,⟨h₃,cnt'',off''⟩,.inr ⟨m,loop,seq e₁ (seq e₂
      (.exec_Sseq_2 _ _ _ _ _ _ _ e₃ (by intro contra; cases contra)))⟩⟩

theorem Cursor.iterate (h : Cursor a m₀ m w i) (hi : i < a.glob.length)
    (e₁ : ExecStmt S globals (scanEnv m₀.nextblock) m (offsetStmt ix) E0 m₁ .normal)
    (e₂ : ExecStmt S globals (scanEnv m₀.nextblock) m₁ readNext E0 m₂ .normal)
    (e₃ : ExecStmt S globals (scanEnv m₀.nextblock) m₂ (kindStmt 4) E0 m₃ .normal)
    (e₄ : ExecStmt S globals (scanEnv m₀.nextblock) m₃ classify E0 m₄ .normal)
    (got : Got a m₀ m₄ w j i x) (kind : KVal m₀.nextblock m₄ t.kind)
    (ih : ∀ mf, Cursor a m₀ mf (w ++ spelling x t) j →
        LoopRun S a m₀ mf (scanRest a.limit j (w ++ spelling x t) xs)) :
    LoopRun S a m₀ m (if w.length + (spelling x t).length ≤ a.limit then
      scanRest a.limit j (w ++ spelling x t) xs else ⟨2,w,i⟩) := by
  obtain ⟨mf,finish,h',cnt,off,idx⟩ :=
    got.token S got.count got.off got.idx got.norm kind got.unit
  split <;> rename_i fit
  · simp only [acc,ite_eq_left fit] at finish h' cnt
    exact h.more hi (seq e₁ (seq e₂ (seq e₃ (seq e₄ finish)))) (ih mf ⟨h',cnt,idx⟩)
  · simp only [acc,ite_eq_right fit] at finish h' cnt
    exact h.stop hi (seq e₁ (seq e₂ (seq e₃ (seq e₄ finish)))) ⟨h',cnt,off⟩

def Suffix (g : List I32) (i : Nat) (xs : List I32) : Prop :=
  i + xs.length = g.length ∧ g.drop i = xs

theorem Suffix.cons {g : List I32} (h : Suffix g i (x :: xs)) :
    ∃ hi : i < g.length, g[i] = x ∧ Suffix g (i+1) xs := by
  obtain ⟨len,drop⟩ := h
  rw [List.length_cons] at len
  have hi : i < g.length := by omega
  refine ⟨hi,?_,by omega,?_⟩
  · have head := congrArg (fun ys => ys[0]?) drop
    simp only [List.getElem?_drop,Nat.add_zero,List.getElem?_eq_getElem hi,
      List.getElem?_cons_zero,Option.some.injEq] at head
    exact head
  · rw [← List.drop_drop,drop]
    rfl

theorem runLoop (S : ExtSpec) (g : List I32) {m : Mem} {w : List I32} {i : Nat}
    (h : Cursor a m₀ m w i)
    (suf : Suffix a.glob i g) : LoopRun S a m₀ m (scanRest a.limit i w g) := by
  cases g with
  | nil => exact h.endRun S suf.1
  | cons c cs =>
    obtain ⟨hi,eq,tail⟩ := suf.cons
    obtain ⟨m₁,m₂,m₃,e₁,e₂,e₃,got,lit⟩ := h.beginToken S hi eq
    rw [scanRest.eq_def]
    dsimp only
    by_cases esc : c = 92
    · rw [ite_eq_left esc]
      rw [esc] at got
      cases cs with
      | nil =>
        have last : i+1 = a.glob.length := tail.1
        have idx := got.localI
        rw [last] at idx
        have exit := dangling S globals _ got.localC idx got.length
        exact h.stop hi (seq e₁ (seq e₂ (seq e₃ exit))) ⟨got.toCore,got.count,got.off⟩
      | cons x xs =>
        obtain ⟨hx,eq',suffix⟩ := tail.cons
        obtain ⟨m₄,e₄,ready,kind⟩ := got.quote S lit hx eq'
        exact h.iterate hi e₁ e₂ e₃ e₄ ready kind
          (fun _ next => runLoop S xs next suffix)
    · rw [ite_eq_right esc]
      obtain ⟨m₄,e₄,ready,kind⟩ := got.plain S esc lit
      exact h.iterate hi e₁ e₂ e₃ e₄ ready kind (fun _ next => runLoop S cs next tail)
termination_by g.length

#print axioms runLoop
end Mini
