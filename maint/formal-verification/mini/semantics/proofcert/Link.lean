import Stack
open CompCert SafeCompCert.CsemDirect.Bigstep
namespace Mini
set_option maxHeartbeats 3500000
set_option maxRecDepth 6000

def program : CsyntaxProgram := ⟨defs,pub,mainId,types,PTree.empty⟩
theorem imported : makeProgram types defs pub mainId = .OK program := rfl
abbrev globals := globalenvC program

structure Linked (id : Ident) (b : Block) (f : CompCert.Function) : Prop where
  symbol : Genv.findSymbol globals.genvGenv id = some b
  fn : Genv.findFunct globals.genvGenv (.Vptr b 0) = some (.Internal f)

theorem link_def {b : Block} {f : CompCert.Function}
    (h : globals.genvGenv.genvDefs.get b = some (.Gfun (.Internal f))) :
    Genv.findFunct globals.genvGenv (.Vptr b 0) = some (.Internal f) := by
  change Genv.findFunctPtr globals.genvGenv b = _
  unfold Genv.findFunctPtr Genv.findDef
  rw [h]

macro "proveLink" : tactic =>
  `(tactic| (constructor
             · change PTree.get _ (PTree.set 57 _ (PTree.set 52 _
                 (PTree.set 48 _ (PTree.set 41 _ _)))) = _
               simp (disch := decide) only [PTree.get_set_ne, PTree.get_set_same]
               rfl
             · apply link_def
               change PTree.get _ (PTree.set 60 _ (PTree.set 59 _
                  (PTree.set 58 _ (PTree.set 57 _ _)))) = _
               simp (disch := decide) only [PTree.get_set_ne, PTree.get_set_same]
               try rfl))

theorem linkFrag : Linked 41 57 fn_fragment := by proveLink
theorem linkAppend : Linked 48 58 fn_append := by proveLink
theorem linkScan : Linked 52 59 fn_scan := by proveLink
theorem linkAPI : Linked 57 60 fn_pcre2_mini_convert := by proveLink

abbrev arrayTy := CType.Tarray unitTy 5 noattr
abbrev scratchBytes := unitChunk.size * 5
def appEnv (j : Block) := mkEnv emptyEnv j
  [(42,ptrTy),(43,T3),(44,sizePtr),(45,ptrTy),(46,T3),(47,T3)]
def scanEnv (j : Block) := mkEnv emptyEnv j
  [(49,ptrTy),(50,T3),(42,ptrTy),(43,T3),(44,sizePtr),(51,sizePtr),
   (45,arrayTy),(46,T3),(47,T3),(39,unitTy),(38,T7)]
def apiEnv (j : Block) := mkEnv emptyEnv j
  [(49,ptrTy),(50,T3),(42,ptrTy),(53,T3),(54,sizePtr),(55,sizePtr),(43,T3),(56,T7)]

abbrev appSizes : List Int := [8,8,8,8,8,8]
abbrev scanSizes : List Int := [8,8,8,8,8,8,scratchBytes,8,8,unitChunk.size,4]
abbrev apiSizes : List Int := [8,8,8,8,8,8,8,4]

macro "getLocal" : tactic =>
  `(tactic| (simp (disch := decide) only [appEnv,scanEnv,apiEnv,mkEnv,emptyEnv,
    PTree.get_set_ne,PTree.get_set_same]; try rfl))

variable {j : Block} {m : Mem}

theorem appBlocks : blocksOfEnv globals (appEnv j) =
    [(j+2,0,8),(j,0,8),(j+4,0,8),(j+3,0,8),(j+1,0,8),(j+5,0,8)] := by
  simp [appEnv,mkEnv,emptyEnv,PTree.empty,PTree.set]
  rfl
theorem scanBlocks : blocksOfEnv globals (scanEnv j) =
    [(j+4,0,8),(j+1,0,8),(j+2,0,8),(j+10,0,4),(j+7,0,8),(j,0,8),
     (j+6,0,scratchBytes),(j+5,0,8),(j+3,0,8),(j+9,0,unitChunk.size),(j+8,0,8)] := by
  simp [scanEnv,mkEnv,emptyEnv,PTree.empty,PTree.set]
  rfl
theorem apiBlocks : blocksOfEnv globals (apiEnv j) =
    [(j+7,0,4),(j+1,0,8),(j+2,0,8),(j+4,0,8),(j,0,8),(j+3,0,8),(j+6,0,8),(j+5,0,8)] := by
  simp [apiEnv,mkEnv,emptyEnv,PTree.empty,PTree.set]
  rfl

macro "releaseStack " hp:ident : tactic =>
  `(tactic| (apply release_all $hp
             simp only [CanFree, List.mem_cons, List.not_mem_nil, or_false,
               forall_eq_or_imp, forall_eq, and_true,
               true_and, Block, Positive]
             repeat' first | assumption | apply And.intro | omega | exact fun _ h => h.elim))

theorem releaseApp (hp : 1 ≤ j) (stk : Stack m j appSizes) :
    ∃ mf, m.freeList (blocksOfEnv globals (appEnv j)) = some mf ∧ Frame j m mf := by
  rw [appBlocks]
  obtain ⟨_,_,_,_,_,_,_⟩ := stk
  releaseStack hp

theorem releaseScan (hp : 1 ≤ j) (stk : Stack m j scanSizes) :
    ∃ mf, m.freeList (blocksOfEnv globals (scanEnv j)) = some mf ∧ Frame j m mf := by
  rw [scanBlocks]
  obtain ⟨_,_,_,_,_,_,_,_,_,_,_,_⟩ := stk
  releaseStack hp

theorem releaseApi (hp : 1 ≤ j) (stk : Stack m j apiSizes) :
    ∃ mf, m.freeList (blocksOfEnv globals (apiEnv j)) = some mf ∧ Frame j m mf := by
  rw [apiBlocks]
  obtain ⟨_,_,_,_,_,_,_,_,_⟩ := stk
  releaseStack hp

end Mini
