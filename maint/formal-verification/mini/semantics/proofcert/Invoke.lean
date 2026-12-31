import App
import Continuations

open CompCert CompCert.Cstrategy SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 1600000
set_option maxRecDepth 5000

variable {S : ExtSpec} {e : CEnv} {m ma mf : Mem} {id : Ident} {b j : Block}
  {f : CompCert.Function} {v : Val} {args : List Val} {es : Exprlist} {ts : List CType}
  {t : CType}

abbrev invoke (id : Ident) (ts : List CType) (t : CType) (es : Exprlist) :=
  Expr.Ecall (readVar id (.Tfunction ts t ccDefault)) es t

theorem callExpr (link : Linked id b f) (global : e.get id = none)
    (ty : typeOfFunction f = .Tfunction ts t ccDefault)
    (h : EvalFuncall S globals m (.Internal f) args E0 ma v)
    (pureArgs : EvalExprlist S globals e m es E0 m es)
    (simple : EvalSimpleList globals e m es ts args) :
    EvalExpr S globals e m .RV (invoke id ts t es) E0 ma (.Eval v t) := by
  refine .eval_call _ _ _ _ _ E0 m (readVar id (.Tfunction ts t ccDefault)) E0 m es
    (.Vptr b 0) _ _ _ _ _ E0 _ _ ?_ pureArgs
    (.esr_rvalof _ _ _ _ _ _ (.esl_var_global _ _ _ global link.symbol) rfl rfl
      (.deref_loc_reference rfl)) simple rfl link.fn ty h
  pureExpr

theorem pureCons {a : Expr} (h : EvalExpr S globals e m .RV a E0 m a)
    (k : EvalExprlist S globals e m es E0 m es) :
    EvalExprlist S globals e m (.Econs a es) E0 m (.Econs a es) :=
  .eval_cons _ _ _ _ E0 _ _ E0 _ _ h k

macro "pureArgs" : tactic =>
  `(tactic| (repeat' first | apply pureCons | apply EvalExprlist.eval_nil
                            | (pureExpr; done)))

theorem assignCall {a : Expr} {ch : MemoryChunk}
    (call : EvalExpr S globals e m .RV a E0 ma (.Eval v t))
    (get : e.get id = some (b,t)) (cast : semCast v a.typeof t ma = some v)
    (access : accessMode t = .By_value ch) (vol : typeIsVolatile t = false)
    (put : ma.store ch b 0 v = some mf) :
    ExecStmt S globals e m (.Sdo (.Eassign (.Evar id t) a t)) E0 mf .normal :=
  .exec_Sdo _ _ _ _ _ v (.eval_expression_intro _ _ _ _ _ _ _
    (.eval_assign _ _ _ _ _ E0 m (.Evar id t) E0 ma (.Eval v t) b Ptrofs.zero .Full v v v
      E0 _ (.eval_var _ _ _ _) call (.esl_var_local _ _ _ get) (.esr_val _ _) cast
      (.assign_loc_value _ _ _ access vol put) rfl) (.esr_val _ _))

theorem textArg : EvalSimpleRvalue globals (scanEnv j) m (readVar 45 arrayTy) (.Vptr (j+6) 0) :=
  .esr_rvalof _ _ _ _ _ _ (.esl_var_local _ _ _ (by getLocal)) rfl rfl (.deref_loc_reference rfl)

abbrev fragTypes := [T7,unitTy,ptrTy]
abbrev fragExpr (k c : Expr) := invoke 41 fragTypes T3
  (.Econs k (.Econs c (.Econs (readVar 45 arrayTy) .Enil)))
abbrev fragStmt (k c : Expr) := Statement.Sdo (.Eassign (.Evar 46 T3) (fragExpr k c) T3)
abbrev callToken := fragStmt (readVar 38 T7) (readVar 39 unitTy)
abbrev anchor (x : I32) := fragStmt (intConst x) (intConst 0)

theorem fragInvoke {k c : Expr} {t : Token} {x : I32} {n : Nat}
    (hk : EvalSimpleRvalue globals (scanEnv j) m k (.Vint t.kind))
    (hc : EvalSimpleRvalue globals (scanEnv j) m c (.Vint x))
    (ck : semCast (.Vint t.kind) k.typeof T7 m = some (.Vint t.kind))
    (cc : semCast (.Vint x) c.typeof unitTy m = some (.Vint x))
    (pk : EvalExpr S globals (scanEnv j) m .RV k E0 m k)
    (pc : EvalExpr S globals (scanEnv j) m .RV c E0 m c)
    (call : EvalFuncall S globals m (.Internal fn_fragment)
      [.Vint t.kind,.Vint x,.Vptr (j+6) 0] E0 ma (.Vlong (word n)))
    (put : ma.store .Mint64 (j+7) 0 (.Vlong (word n)) = some mf) :
    ExecStmt S globals (scanEnv j) m (fragStmt k c) E0 mf .normal := by
  refine assignCall (callExpr linkFrag (by getLocal) rfl call
    (pureCons pk (pureCons pc ?_))
    (.esrl_cons _ _ _ _ _ _ _ hk ck (.esrl_cons _ _ _ _ _ _ _ hc cc
      (.esrl_cons _ _ _ _ _ _ _ textArg rfl .esrl_nil))))
    (by getLocal) rfl rfl rfl put
  pureArgs

abbrev appTypes := [ptrTy,T3,sizePtr,ptrTy,T3]
abbrev appendExpr := invoke 48 appTypes T7
  (.Econs (readVar 42 ptrTy) (.Econs (readVar 43 T3) (.Econs (readVar 44 sizePtr)
    (.Econs (readVar 45 arrayTy) (.Econs (readVar 46 T3) .Enil)))))
abbrev appendTest := Statement.Sifthenelse (.Eunop .Onotbool appendExpr T7)
  (.Sreturn (some (intConst 2))) .Sskip

theorem ptr_cast (d : Option Block) :
    semCast (ptr d) ptrTy ptrTy m = some (ptr d) := by cases d <;> rfl

theorem appInvoke {d : Option Block} {q l n : Nat} {ok : Prop} [Decidable ok]
    (buf : localVal (scanEnv j) m 42 ptrTy .Mint64 (ptr d))
    (lim : localVal (scanEnv j) m 43 T3 .Mint64 (.Vlong (word l)))
    (used : localVal (scanEnv j) m 44 sizePtr .Mint64 (.Vptr q 0))
    (num : localVal (scanEnv j) m 46 T3 .Mint64 (.Vlong (word n)))
    (call : EvalFuncall S globals m (.Internal fn_append) (appArgs d (j+6) q l n)
      E0 ma (.Vint (if ok then 1 else 0))) :
    ExecStmt S globals (scanEnv j) m appendTest E0 ma (if ok then .normal else ret 2) := by
  have he : EvalExpr S globals (scanEnv j) m .RV appendExpr E0 ma
      (.Eval (.Vint (if ok then 1 else 0)) T7) := by
    refine callExpr linkAppend (by getLocal) rfl call ?_
      (.esrl_cons _ _ _ _ _ _ _ (buf.read rfl rfl) (ptr_cast d)
      (.esrl_cons _ _ _ _ _ _ _ (lim.read rfl rfl) rfl
      (.esrl_cons _ _ _ _ _ _ _ (used.read rfl rfl) rfl
      (.esrl_cons _ _ _ _ _ _ _ textArg rfl
      (.esrl_cons _ _ _ _ _ _ _ (num.read rfl rfl) rfl .esrl_nil)))))
    pureArgs
  split at he <;> rename_i cond
  · rw [ite_eq_left cond]
    exact branch (d := false) (v := .Vint 0)
      (.eval_expression_intro _ _ _ _ _ _ _ (.eval_unop _ _ _ _ _ _ _ _ he)
        (.esr_unop _ _ _ _ _ (.esr_val _ _) rfl)) rfl (.exec_Sskip _ _)
  · rw [ite_eq_right cond]
    exact branch (d := true) (v := .Vint 1)
      (.eval_expression_intro _ _ _ _ _ _ _ (.eval_unop _ _ _ _ _ _ _ _ he)
        (.esr_unop _ _ _ _ _ (.esr_val _ _) rfl)) rfl (returnInt 2)

end Mini
