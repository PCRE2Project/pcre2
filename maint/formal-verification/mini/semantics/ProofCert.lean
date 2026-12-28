import CompCert.Driver.Load
import SafeCompCert.CsemDirect.Exec.Run

open CompCert SafeCompCert.CallRun SafeCompCert.CsemDirect.Exec

def zeroStatus : Val → Bool
  | .Vint x => x == 0
  | _ => false

theorem checkedTrace (S : ExtSpec) (p : CsyntaxProgram)
    (ok : checkMainReturns noExt p 100000 zeroStatus = true) :
    ∃ s t v m, InitialState p s ∧
      RunUntil (Step S (globalenvC p)) (fun q => ∃ x h, q = .Returnstate x .Kstop h)
        s t (.Returnstate v .Kstop m) ∧ zeroStatus v = true :=
  mainReturns_of_check (noExt_sound S) ok

-- Reject any external call. Success requires a return of main, not just
-- reaching the converter or exhausting the supplied number of steps.
def main (args : List String) : IO Unit := do
  let [file] := args | throw (IO.userError "expected a Csyntax .sexp file")
  let .ok loaded := Load.loadString (← IO.FS.readFile file)
    | throw (IO.userError "invalid Csyntax input")
  let ok := checkMainReturns noExt loaded.prog 100000 zeroStatus
  unless ok do
    throw (IO.userError "ProofCert: no successful main return within the step budget")
