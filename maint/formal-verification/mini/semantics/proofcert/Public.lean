import Scan
import Strategy

open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini.Public
set_option maxHeartbeats 2000000
set_option maxRecDepth 6000

-- At the public boundary a.limit means capacity, including space for zero.
abbrev maximum := (2^64 - 1) / unitChunk.size.toNat - 1
abbrev measure (a : PassArgs) := scanSpec maximum a.glob
def status (a : PassArgs) (r : Pass) : I32 :=
  if r.rc ≠ 0 then r.rc else if a.dst = none then 0 else if a.limit ≤ r.text.length then 3 else 0
def length (r : Pass) := if r.rc ≠ 0 then 0 else r.text.length
def stored (a : PassArgs) (r : Pass) : List I32 :=
  if r.rc ≠ 0 then [] else if a.dst = none then [] else
    if a.limit ≤ r.text.length then [] else r.text ++ [0]

structure Result (a : PassArgs) (m₀ mf : Mem) (r : Pass) : Prop
    extends External a m₀ mf (stored a r) where
  count : Read64 mf a.used (length r)
  offset : Read64 mf a.off r.offset

variable {a : PassArgs} {m₀ m ma mb mf : Mem} {w : List I32} {i b : Nat} {S : ExtSpec}
  {r : Pass}

structure Live (a : PassArgs) (m₀ m : Mem) (w : List I32) : Prop
    extends External a m₀ m w where
  pre : Pre a m₀
  stack : Stack m m₀.nextblock apiSizes
  params : Loaded m m₀.nextblock a.values

theorem Live.current (h : Live a m₀ m w) : Pre a m :=
  h.pre.through h.rights (fun hb hu ho hd => h.keep hb hu ho (.inl hd))

theorem Live.buf (h : Live a m₀ m w) :
    localVal (apiEnv m₀.nextblock) m 42 ptrTy .Mint64 (ptr a.dst) := by
  obtain ⟨_,_,v,_⟩ := h.params
  exact ⟨m₀.nextblock+2,by getLocal,v⟩

theorem Live.cap (h : Live a m₀ m w) :
    localVal (apiEnv m₀.nextblock) m 53 T3 .Mint64 (.Vlong (word a.limit)) := by
  obtain ⟨_,_,_,v,_⟩ := h.params
  exact ⟨m₀.nextblock+3,by getLocal,v⟩

theorem Live.counter (h : Live a m₀ m w) :
    localVal (apiEnv m₀.nextblock) m 54 sizePtr .Mint64 (.Vptr a.used 0) := by
  obtain ⟨_,_,_,_,v,_⟩ := h.params
  exact ⟨m₀.nextblock+4,by getLocal,v⟩

abbrev typesScan := [ptrTy,T3,ptrTy,T3,sizePtr,sizePtr]
abbrev runScan (d l : Expr) := invoke 52 typesScan T7
  (.Econs (readVar 49 ptrTy) (.Econs (readVar 50 T3) (.Econs d (.Econs l
    (.Econs (readVar 54 sizePtr) (.Econs (readVar 55 sizePtr) .Enil))))))
abbrev scanStmt (d l : Expr) := Statement.Sdo (.Eassign (.Evar 56 T7) (runScan d l) T7)
abbrev query := Expr.Ecast (intConst 0) T1
abbrev reduced := Expr.Ebinop .Osub (readVar 53 T3) (intConst 1) T3
abbrev second := scanStmt (readVar 42 ptrTy) reduced

structure After (a : PassArgs) (m₀ m : Mem) (r : Pass) (w : List I32) : Prop
    extends Live a m₀ m w where
  rc : localVal (apiEnv m₀.nextblock) m 56 T7 .Mint32 (.Vint r.rc)
  count : Read64 m a.used r.text.length
  offset : Read64 m a.off r.offset

theorem scanAssign {d : Option Block} {l : Nat} {de le : Expr}
    (h : Live a m₀ m [])
    (args : EvalSimpleRvalue globals (apiEnv m₀.nextblock) m de (ptr d))
    (cast : semCast (ptr d) de.typeof ptrTy m = some (ptr d))
    (bound : EvalSimpleRvalue globals (apiEnv m₀.nextblock) m le (.Vlong (word l)))
    (eq : le.typeof = T3)
    (pd : EvalExpr S globals (apiEnv m₀.nextblock) m .RV de E0 m de)
    (pl : EvalExpr S globals (apiEnv m₀.nextblock) m .RV le E0 m le)
    (call : EvalFuncall S globals m (.Internal fn_scan) {a with dst := d,limit := l}.values
      E0 ma (.Vint r.rc))
    (put : ma.store .Mint32 (m₀.nextblock+7) 0 (.Vint r.rc) = some mb) :
    ExecStmt S globals (apiEnv m₀.nextblock) m (scanStmt de le) E0 mb .normal := by
  let j := m₀.nextblock
  obtain ⟨p,n,_,_,_,off,_⟩ := h.params
  have pat : localVal (apiEnv j) m 49 ptrTy .Mint64 (ptr a.pat) := ⟨j,by getLocal,p⟩
  have len : localVal (apiEnv j) m 50 T3 .Mint64 (.Vlong (word a.glob.length)) :=
    ⟨j+1,by getLocal,n⟩
  have pos : localVal (apiEnv j) m 55 sizePtr .Mint64 (.Vptr a.off 0) :=
    ⟨j+5,by getLocal,off⟩
  refine assignCall (callExpr linkScan (by getLocal) rfl call ?_
    (.esrl_cons _ _ _ _ _ _ _ (pat.read rfl rfl) (ptr_cast a.pat)
    (.esrl_cons _ _ _ _ _ _ _ (len.read rfl rfl) rfl
    (.esrl_cons _ _ _ _ _ _ _ args cast
    (.esrl_cons _ _ _ _ _ _ _ bound (by rw [eq]; rfl)
    (.esrl_cons _ _ _ _ _ _ _ (h.counter.read rfl rfl) rfl
    (.esrl_cons _ _ _ _ _ _ _ (pos.read rfl rfl) rfl .esrl_nil)))))))
    (by getLocal) rfl rfl rfl put
  refine pureCons ?_ (pureCons ?_ (pureCons pd (pureCons pl ?_)))
  all_goals pureArgs

theorem afterScan {d : Option Block} {l : Nat}
    (h : Live a m₀ m []) (dest : d = none ∨ d = a.dst)
    (post : Post {a with dst := d,limit := l} m ma r)
    (put : ma.store .Mint32 (m₀.nextblock+7) 0 (.Vint r.rc) = some mb) :
    After a m₀ mb r (if d = none then [] else r.text) := by
  let j := m₀.nextblock
  have top : j+8 ≤ m.nextblock := h.stack.bound
  have fr := Frame.store (b := j+7) (by blockArith) (Nat.le_refl _) put
  have used : a.used < j := h.pre.usedOld
  have off : a.off < j := h.pre.offOld
  have rel : ∀ b, d = some b → a.dst = some b := by
    rcases dest with rfl | rfl <;> simp
  refine ⟨⟨⟨h.rights.chain (post.rights.chain (Rights.store put)),?_,?_⟩,h.pre,
    h.stack.through (post.rights.chain (Rights.store put)),paramsKeep h.params ?_⟩,
    ⟨j+7,by getLocal,Mem.load_store_same (by blockArith) put⟩,
    fr.read (by blockArith) post.count,fr.read (by blockArith) post.offset⟩
  · split
    · simp [Cells]
    · rename_i ne
      have same := dest.resolve_left ne
      intro b eq i hi
      have old : b < j := h.pre.dest.old b eq
      exact fr.read (by blockArith) (post.filled b (same.trans eq) i hi)
  · intro b ch z v hb hu ho away hl
    have read := h.keep hb hu ho (by
      rcases away with sep | le
      · exact .inl sep
      · right
        exact Int.le_trans (Int.mul_le_mul_of_nonneg_right
          (Int.ofNat_le.mpr (Nat.zero_le _)) (by decide : 0 ≤ unitChunk.size)) le) hl
    refine fr.read (by blockArith) (post.keep (by blockArith) hu ho ?_ read)
    by_cases eq : d = none
    · simp [eq]
    rw [ite_eq_right eq] at away
    exact away.imp_left (fun ne hd => ne (rel b hd))
  · intro b ch z v lo hi hl
    refine fr.read (by blockArith) (post.keep (by blockArith) (by dsimp; blockArith)
      (by dsimp; blockArith) (.inl ?_) hl)
    exact fun eq => Nat.not_lt.mpr lo (h.pre.dest.old b (rel b eq))

theorem narrow (h : Pre a m) {d l} (small : l < 2^64)
    (choice : d = none ∨ (d = a.dst ∧ l ≤ a.limit)) :
    Pre {a with dst := d,limit := l} m := by
  refine { h with limit := small, dest := ?_, dstUsed := ?_, dstOff := ?_, input := ?_ }
  · rcases choice with rfl | ⟨rfl,le⟩
    · exact destNone
    exact { h.dest with
      bytes := fun b eq => Int.le_trans (Int.mul_le_mul_of_nonneg_right
        (Int.ofNat_le.mpr le) (by decide : 0 ≤ unitChunk.size)) (h.dest.bytes b eq)
      space := fun b eq i hi => h.dest.space b eq i (Nat.lt_of_lt_of_le hi le) }
  · rcases choice with rfl | ⟨rfl,_⟩
    · exact nofun
    exact h.dstUsed
  · rcases choice with rfl | ⟨rfl,_⟩
    · exact nofun
    exact h.dstOff
  · intro i hi
    obtain ⟨p,pat,old,pu,po,pd,rest⟩ := h.input i hi
    refine ⟨p,pat,old,pu,po,?_,rest⟩
    rcases choice with rfl | ⟨rfl,_⟩
    · exact nofun
    exact pd

theorem invokeScan (h : Live a m₀ m [])
    {d : Option Block} {l : Nat} {de le : Expr}
    (small : l < 2^64) (choice : d = none ∨ (d = a.dst ∧ l ≤ a.limit))
    (args : EvalSimpleRvalue globals (apiEnv m₀.nextblock) m de (ptr d))
    (cast : semCast (ptr d) de.typeof ptrTy m = some (ptr d))
    (bound : EvalSimpleRvalue globals (apiEnv m₀.nextblock) m le (.Vlong (word l)))
    (eq : le.typeof = T3)
    (pd : EvalExpr S globals (apiEnv m₀.nextblock) m .RV de E0 m de)
    (pl : EvalExpr S globals (apiEnv m₀.nextblock) m .RV le E0 m le) :
    ∃ mf, ExecStmt S globals (apiEnv m₀.nextblock) m (scanStmt de le) E0 mf .normal ∧
      After a m₀ mf (scanSpec l a.glob) (if d = none then [] else (scanSpec l a.glob).text) := by
  obtain ⟨ma,call,post⟩ := scan_call S (narrow h.current small choice)
  obtain ⟨_,_,_,_,_,_,_,own,_⟩ := h.stack.through post.rights
  obtain ⟨mb,put⟩ := writable_store (own.writable (ch := .Mint32) rfl)
    (.Vint (scanSpec l a.glob).rc)
  exact ⟨mb,scanAssign (r := scanSpec l a.glob) h args cast bound eq pd pl call put,
    afterScan h (choice.imp_right And.left) post put⟩

theorem first (S : ExtSpec) (pre : Pre a m₀)
    (fr : Frame m₀.nextblock m₀ m) (stk : Stack m m₀.nextblock apiSizes)
    (params : Loaded m m₀.nextblock a.values) :
    ∃ ma mb,
      ExecStmt S globals (apiEnv m₀.nextblock) m (firstStmt fn_pcre2_mini_convert.fnBody)
        E0 ma .normal ∧
      ExecStmt S globals (apiEnv m₀.nextblock) ma (scanStmt query (readVar 43 T3))
        E0 mb .normal ∧ After a m₀ mb (measure a) [] := by
  let j := m₀.nextblock
  obtain ⟨_,_,_,_,_,_,own,_⟩ := id stk
  obtain ⟨ma,init,hs,_⟩ := api_limit S globals (e := apiEnv j) (q := j+6)
    (by getLocal) (own.writable rfl)
  have pos : 1 ≤ j+6 := by blockArith
  have live : Live a m₀ ma [] :=
    ⟨External.enter _ (fr.trans (Frame.store pos (by blockArith) hs)),pre,
     stk.through (Rights.store hs),paramsKeep params (fun _ hi hl =>
      Mem.load_store_other pos hs hl (.inl (Nat.ne_of_lt hi)))⟩
  have bound : localVal (apiEnv j) ma 43 T3 .Mint64 (.Vlong (word maximum)) :=
    ⟨j+6,by getLocal,Mem.load_store_same pos hs⟩
  obtain ⟨mb,run,res⟩ := invokeScan (S := S) (de := query) (l := maximum) live
    (by decide) (.inl rfl) (.esr_cast _ _ (.Vint 0) (.Vlong 0) (.esr_val _ _) rfl) rfl
    (bound.read rfl rfl) rfl (by pureExpr) (by pureExpr)
  exact ⟨ma,mb,init,run,res⟩

theorem rcApart (old : b < m₀.nextblock) : Apart (apiEnv m₀.nextblock) 56 b := by
  intro p ty hp
  have val : (apiEnv m₀.nextblock).get 56 = some (m₀.nextblock+7,T7) := by getLocal
  rw [val] at hp
  cases hp
  blockArith

def Finish (S : ExtSpec) (a : PassArgs) (m₀ m : Mem) (r : Pass) :=
  ∃ mf, ExecStmt S globals (apiEnv m₀.nextblock) m apiDecision E0 mf (ret (status a r)) ∧
    Stack mf m₀.nextblock apiSizes ∧ Result a m₀ mf r

theorem fail (S : ExtSpec) (h : After a m₀ m r []) (bad : r.rc ≠ 0) :
    Finish S a m₀ m r := by
  obtain ⟨mf,run,store,zero⟩ := api_error S globals h.rc bad h.counter h.pre.usedPos
    (rcApart h.pre.usedOld) h.current.usedWrite
  refine ⟨mf,by rwa [status,ite_eq_left bad],h.stack.through (Rights.store store),?_⟩
  refine ⟨⟨h.rights.trans (Rights.store store),?_,?_⟩,?_,?_⟩
  · rw [stored,ite_eq_left bad]; simp [Cells]
  · rw [stored,ite_eq_left bad]
    intro b ch z v hb hu ho away hl
    exact Mem.load_store_other h.pre.usedPos store (h.keep hb hu ho away hl) (.inl hu)
  · rw [length,ite_eq_left bad]; exact zero
  · exact Mem.load_store_other h.pre.usedPos store h.offset (.inl h.pre.distinct.symm)

theorem complete (h : After a m₀ m r r.text) (ok : r.rc = 0) (dst : a.dst = some b)
    (fits : r.text.length < a.limit) (S : ExtSpec) :
    ∃ mf, ExecStmt S globals (apiEnv m₀.nextblock) m apiFinish E0 mf (ret 0) ∧
      Stack mf m₀.nextblock apiSizes ∧ Result a m₀ mf r := by
  have pos := h.pre.dest.pos b dst
  have old := h.pre.dest.old b dst
  have space := h.current.dest.space b dst _ fits
  have bound := Int.le_trans (byteAt_step fits) (h.pre.dest.bytes b dst)
  have w := word_nat (Nat.lt_trans fits h.pre.limit)
  have fit : byteAt (word r.text.length).toNat < 2^64 := by
    rw [w]
    have : 0 < unitChunk.size := by decide
    omega
  have rc := h.rc
  have buf := h.buf
  rw [ok] at rc
  rw [dst] at buf
  obtain ⟨mf,run,put,zero⟩ := api_terminate S globals (word r.text.length) rc
    (b := b) buf h.counter h.count fit pos (rcApart old) (by rwa [w])
  rw [w] at put zero
  have eq : stored a r = r.text ++ [0] := by simp [stored,ok,dst,Nat.not_le.mpr fits]
  refine ⟨mf,run,h.stack.through (Rights.store put),
    ⟨⟨h.rights.trans (Rights.store put),?_,?_⟩,?_,?_⟩⟩
  · rw [eq]
    intro c ec i hi
    rw [dst] at ec; cases ec
    rw [Nat.zero_add]
    by_cases lt : i < r.text.length
    · rw [List.getElem_append_left lt]
      have hl := h.filled b dst i lt
      rw [Nat.zero_add] at hl
      exact Mem.load_store_other pos put hl (.inr (.inl (byteAt_step lt)))
    · rw [List.getElem_append_right (Nat.le_of_not_lt lt)]
      simp only [List.length_append,List.length_cons,List.length_nil] at hi
      have : i = r.text.length := by omega
      subst i; simpa using zero
  · rw [eq,List.length_append]
    intro c ch z v hc hu ho away hl
    have step := byteAt_step (Nat.lt_succ_self r.text.length)
    have more : byteAt r.text.length ≤ byteAt (r.text.length+1) :=
      Int.le_trans (Int.le_add_of_nonneg_right (by decide : 0 ≤ unitChunk.size)) step
    refine Mem.load_store_other pos put
      (h.keep hc hu ho (away.imp_right (Int.le_trans more)) hl) ?_
    rcases away with sep | after
    · exact .inl fun same => sep (same ▸ dst)
    exact .inr (.inr (Int.le_trans step after))
  · simp [length,ok]
    exact Mem.load_store_other pos put h.count (.inl (fun eq => h.pre.dstUsed (eq ▸ dst)))
  · exact Mem.load_store_other pos put h.offset (.inl (fun eq => h.pre.dstOff (eq ▸ dst)))

theorem capacity (S : ExtSpec) (h : After a m₀ m r []) (ok : r.rc = 0) (dst : a.dst = some b)
    (small : r.text.length < 2^64) {code : I32}
    (next : if a.limit ≤ r.text.length then mf = m ∧ code = 3 else
      ExecStmt S globals (apiEnv m₀.nextblock) m (after 5 fn_pcre2_mini_convert.fnBody)
        E0 mf (ret code)) :
    ExecStmt S globals (apiEnv m₀.nextblock) m apiDecision E0 mf (ret code) := by
  have rc := h.rc
  rw [ok] at rc
  have buf := h.buf
  rw [dst] at buf
  have cmp : semBinaryOperation globals.genvCenv .Oeq (.Vptr b 0) ptrTy (.Vlong 0) T1 m =
      some (.Vint 0) := by
    change (if m.weakValidPointer b 0 then Val.cmpDifferentBlocks .Ceq else none).map
      Val.ofBool = _
    rw [h.current.dest.weak b dst]
    rfl
  have hb : EvalExpression S globals (apiEnv m₀.nextblock) m nullTest E0 m (.Vint 0) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (buf.read rfl rfl)
      (.esr_cast _ _ (.Vint 0) (.Vlong 0) (.esr_val _ _) rfl) cmp) ?_
    pureExpr
  have test : semBinaryOperation globals.genvCenv .Ole (.Vlong (word a.limit)) T3
      (.Vlong (word r.text.length)) T3 m =
      some (Val.ofBool (decide (a.limit ≤ r.text.length))) := by
    change some (Val.ofBool (!Wrd.ltu (word r.text.length) (word a.limit))) = _
    simp [Wrd.ltu, Wrd.unsigned, word_nat small, word_nat h.pre.limit]
    by_cases fit : a.limit ≤ r.text.length
    · simp [fit,Nat.not_lt.mpr fit]
    simp [fit,Nat.lt_of_not_le fit]
  have hc : EvalExpression S globals (apiEnv m₀.nextblock) m
      (.Ebinop .Ole (readVar 53 T3) result T7) E0 m
      (Val.ofBool (decide (a.limit ≤ r.text.length))) := by
    refine pureValue (.esr_binop _ _ _ _ _ _ _ (h.cap.read rfl rfl)
      (.esr_rvalof _ _ _ _ _ _ (.esl_deref _ _ _ _ (h.counter.read rfl rfl)) rfl rfl
        (.deref_loc_value .Mint64 _ rfl rfl h.count)) test) ?_
    pureExpr
  refine seq (branch (d := false) (rcZero rc) rfl (.exec_Sskip _ _))
    (seq (branch (d := false) hb rfl (.exec_Sskip _ _)) ?_)
  split at next <;> rename_i fit
  · obtain ⟨rfl,rfl⟩ := next
    rw [decide_eq_true fit] at hc
    exact early (branch (d := true) hc rfl (returnInt 3)) (by intro contra; cases contra)
  · rw [decide_eq_false fit] at hc
    exact seq (branch (d := false) hc rfl (.exec_Sskip _ _)) next

theorem write (S : ExtSpec) (h : After a m₀ m (measure a) [])
    (ok : (measure a).rc = 0) (dst : a.dst = some b) (fits : (measure a).text.length < a.limit) :
    Finish S a m₀ m (measure a) := by
  have cap := h.pre.limit
  have sub : word a.limit - 1 = word (a.limit-1) := by
    obtain ⟨n,eq⟩ := Nat.exists_eq_succ_of_ne_zero (show a.limit ≠ 0 by omega)
    rw [eq,Nat.succ_sub_one,Nat.succ_eq_add_one]
    unfold word
    rw [BitVec.ofNat_add]
    exact BitVec.add_sub_cancel _ _
  have bound : EvalSimpleRvalue globals (apiEnv m₀.nextblock) m reduced
      (.Vlong (word (a.limit-1))) := by
    rw [← sub]
    exact .esr_binop _ _ _ _ _ _ _ (h.cap.read rfl rfl) (.esr_val _ _) rfl
  obtain ⟨ma,run,post⟩ := invokeScan (S := S) (de := readVar 42 ptrTy) (l := a.limit-1)
    h.toLive (by omega) (.inr ⟨rfl,by omega⟩) (h.buf.read rfl rfl)
    (ptr_cast a.dst) bound rfl (by pureExpr) (by pureExpr)
  have same : scanSpec (a.limit-1) a.glob = measure a :=
    second_pass ok (show (measure a).text.length ≤ a.limit-1 by omega)
  rw [same,ite_eq_right (show a.dst ≠ none by simp [dst])] at post
  obtain ⟨mf,finish,stk,res⟩ := complete post ok dst fits S
  refine ⟨mf,?_,stk,res⟩
  have code : status a (measure a) = 0 := by simp [status,ok,dst,Nat.not_le.mpr fits]
  rw [code]
  apply capacity S h ok dst (Nat.lt_trans fits cap)
  rw [ite_eq_right (Nat.not_le.mpr fits)]
  exact seq run finish

theorem decision (S : ExtSpec) (h : After a m₀ m (measure a) []) :
    Finish S a m₀ m (measure a) := by
  by_cases ok : (measure a).rc = 0
  · have rc := h.rc
    rw [ok] at rc
    cases dst : a.dst with
    | none =>
      have buf := h.buf
      rw [dst] at buf
      refine ⟨m,?_,h.stack,⟨?_,?_,h.offset⟩⟩
      · simp [status,ok,dst]
        exact api_query S globals rc buf
      · simp [stored,ok,dst]
        exact h.toExternal
      · simp [length,ok]; exact h.count
    | some b =>
      by_cases short : a.limit ≤ (measure a).text.length
      · have small := Nat.lt_of_le_of_lt (success_info ok).1
          (by decide : maximum < 2^64)
        refine ⟨m,capacity S h ok dst small ?_,h.stack,⟨?_,?_,h.offset⟩⟩
        · simp [short,status,ok,dst]
        · simp [stored,ok,dst,short]; exact h.toExternal
        · simp [length,ok]; exact h.count
      exact write S h ok dst (Nat.lt_of_not_le short)
  exact fail S h ok

theorem public_call (S : ExtSpec) (pre : Pre a m₀) :
    ∃ mf, EvalFuncall S globals m₀ (.Internal fn_pcre2_mini_convert) a.values E0 mf
        (.Vint (status a (measure a))) ∧ Result a m₀ mf (measure a) := by
  have hp := Nat.le_trans pre.usedPos (Nat.le_of_lt pre.usedOld)
  have binding : Bindable (apiEnv m₀.nextblock) m₀.nextblock fn_pcre2_mini_convert.fnParams
      a.values apiSizes := by bind64
  obtain ⟨ma,mb,alloc,bind,fr,stk,params⟩ := enter globals fn_pcre2_mini_convert _ hp binding
  obtain ⟨_,_,init,query,h⟩ := first S pre fr stk params
  obtain ⟨mc,run,stk',res⟩ := decision S h
  obtain ⟨mf,free,leave⟩ := releaseApi hp stk'
  refine ⟨mf,.eval_funcall_internal _ _ _ _ _ _ _ _ _ _ _ ?_ alloc bind
    (seq init (seq query run)) ?_ free,⟨res.finish pre leave,leave.read pre.usedOld res.count,
    leave.read pre.offOld res.offset⟩⟩
  · repeat' first | exact .list_norepet_nil | refine .list_norepet_cons _ _ (by decide) ?_
  · exact ⟨(by intro contra; cases contra),rfl⟩

-- No opaque external implementation is needed to execute this program.
def closed : ExtSpec := ⟨fun _ _ _ _ _ _ _ _ => False,fun _ _ _ _ _ _ _ _ => False⟩

theorem closed_ok : closed.ReceptiveDeterminate := by
  constructor <;> intro _ _ <;>
    (first | unfold ExtcallReceptive | unfold ExtcallDeterm) <;> simp [closed]

theorem imported_converter (pre : Pre a m₀) :
    let v := Val.Vint (status a (measure a))
    let fd := CFundef.Internal fn_pcre2_mini_convert
    ∃ mf, Strategy.MustReturn closed globals v mf (.Callstate fd a.values .Kstop m₀) ∧
      (∀ k, isCallCont k = true → CallReturns closed program fd a.values k m₀ E0 v mf) ∧
      Result a m₀ mf (measure a) := by
  obtain ⟨mf,call,post⟩ := public_call closed pre
  exact ⟨mf,Strategy.call_total (p := program) closed_ok call,
    fun _ k => csem_call_returns_of_evalFuncall k call,post⟩

#print axioms imported_converter

-- A concrete witness to Pre, including a nonempty input, uninitialized
-- destination and exactly enough room for the final zero.
example : ∃ m, Pre ⟨some 1,[63],some 2,9,3,4⟩ m := by
  let src := (Mem.empty.alloc 0 unitChunk.size).1
  let dst := (src.alloc 0 (byteAt 9)).1
  let count := (dst.alloc 0 8).1
  let m := (count.alloc 0 8).1
  have input : Owned m 1 unitChunk.size :=
    (((newOwned Mem.empty unitChunk.size (by decide)).alloc (byteAt 9)
      (by decide)).alloc 8 (by decide)).alloc 8 (by decide)
  have buffer : Owned m 2 (byteAt 9) :=
    ((newOwned src (byteAt 9) (by change 1 ≤ 2; decide)).alloc 8
      (by change 2 ≠ 3; decide)).alloc 8 (by change 2 ≠ 4; decide)
  have used : Owned m 3 8 := (newOwned dst 8 (by change 1 ≤ 3; decide)).alloc 8
    (by change 3 ≠ 4; decide)
  have off : Owned m 4 8 := newOwned count 8 (by change 1 ≤ 4; decide)
  obtain ⟨mf,put⟩ := writable_store (m := m) (b := 1) (z := 0) (ch := unitChunk)
    (input.writable rfl) (.Vint 63)
  have ready : Dest m (some 2) 9 := by
    constructor
    all_goals intro b eq; cases eq
    · decide
    · change 2 < 5; decide
    · decide
    · have hp := buffer.subrange (z := 0) (Int.le_refl _) (by decide : (1 : Int) ≤ byteAt 9)
        .Nonempty
      rw [Mem.rangePerm, dite_eq_left (by decide : (0 : Int) < 1), Bool.and_eq_true] at hp
      unfold Mem.weakValidPointer Mem.validPointer
      rw [hp.1]; rfl
    · intro i lt
      have cases : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 ∨ i = 8 :=
        by omega
      have bounds : 0 ≤ byteAt i ∧ byteAt i + unitChunk.size ≤ byteAt 9 ∧
          zdivides unitChunk.align (byteAt i) = true := by
        rcases cases with rfl|rfl|rfl|rfl|rfl|rfl|rfl|rfl|rfl <;> decide
      unfold Mem.validAccess
      rw [Bool.and_eq_true]
      exact ⟨buffer.subrange bounds.1 bounds.2.1 _,bounds.2.2⟩
  have rights : Rights m.nextblock m mf := Rights.store put
  have size : 5 ≤ mf.nextblock := rights.next
  refine ⟨mf,by decide,by decide,ready.through rights,by decide,by decide,
    by exact Nat.lt_of_lt_of_le (by decide : 3 < 5) size,
    by exact Nat.lt_of_lt_of_le (by decide : 4 < 5) size,
    by decide,by decide,by decide,writable_after (used.writable rfl) put,
    writable_after (off.writable rfl) put,?_⟩
  intro i hi
  have : i = 0 := Nat.eq_zero_of_le_zero (Nat.le_of_lt_succ hi)
  subst i
  exact ⟨1,rfl,Nat.lt_of_lt_of_le (by decide : 1 < 5) size,by decide,by decide,by decide,
    by decide,Mem.load_store_same (by decide) put,rfl⟩
end Mini.Public
