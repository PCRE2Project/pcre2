(* Connect the scalar result to real CompCert calls for the pure examples. *)
From Stdlib Require Import List ZArith.
From compcert Require Import Coqlib Integers Values AST Globalenvs Memory Events
  Ctypes Cop Csyntax Csyntaxdefs Csem Cstrategy.
Require Import Canary.
Import ListNotations.
Local Open Scope Z_scope.

Local Abbreviation g := (globalenv prog).
Definition result n := Vint (Int.repr n).
Definition pure f n :=
  forall m, eval_funcall g m (Internal f) [] E0 m (result n).
Ltac enter n :=
  let m := fresh "m" in
  intro m; eapply eval_funcall_internal with (e:=empty_env) (m1:=m) (m2:=m) (m3:=m)
    (out:=Out_return (Some (result n,tint)));
    [constructor|constructor|constructor|apply exec_Sreturn_some; econstructor|
     split; [discriminate|reflexivity]|reflexivity].

Lemma pure_f : pure f_f 3.
Proof. enter 3; constructor. Qed.
Lemma pure_g : pure f_g 5.
Proof. enter 5; constructor. Qed.

Definition reference id :=
  let ty := Tfunction [] tint cc_default in
  Ecall (Evalof (Evar id ty) ty) Enil tint.
Lemma invoke id f b n m :
  Genv.find_symbol g id = Some b ->
  Genv.find_funct_ptr g b = Some (Internal f) ->
  type_of_function f = Tfunction [] tint cc_default -> pure f n ->
  eval_expr g empty_env m RV (reference id) E0 m (Eval (result n) tint).
Proof.
  intros S F T R.
  eapply eval_call with (t1:=E0) (t2:=E0) (t3:=E0) (m1:=m) (m2:=m)
    (vf:=Vptr b Ptrofs.zero) (vargs:=[]) (targs:=[]) (tres:=tint)
    (cconv:=cc_default) (fd:=Internal f).
  - apply eval_valof; [reflexivity|constructor].
  - constructor.
  - eapply esr_rvalof with (b:=b) (ofs:=Ptrofs.zero) (bf:=Full);
      [apply esl_var_global; [reflexivity|exact S]|reflexivity|reflexivity|
       apply deref_loc_reference; reflexivity].
  - constructor.
  - reflexivity.
  - rewrite Genv.find_funct_find_funct_ptr. exact F.
  - exact T.
  - apply R.
Qed.

Ltac add_calls id1 left n id2 right k :=
  eapply eval_binop with (t1:=E0) (t2:=E0)
    (a1':=Eval (result n) tint) (a2':=Eval (result k) tint);
  [eapply invoke with (id:=id1); [vm_compute; reflexivity|vm_compute; reflexivity|
    reflexivity|exact left]
  |eapply invoke with (id:=id2); [vm_compute; reflexivity|vm_compute; reflexivity|
    reflexivity|exact right]].
Theorem pure_sum : pure f_sum 8.
Proof.
  enter 8.
  - add_calls _f pure_f 3 _g pure_g 5.
  - econstructor; [constructor|constructor|reflexivity].
Qed.
Theorem pure_nested : pure f_nested 11.
Proof.
  enter 11.
  - add_calls _sum pure_sum 8 _f pure_f 3.
  - econstructor; [constructor|constructor|reflexivity].
Qed.
