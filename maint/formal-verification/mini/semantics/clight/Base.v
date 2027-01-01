From compcert Require Import Globalenvs Memdata.
Import ListNotations.
Local Open Scope list_scope.
Local Open Scope Z_scope.

Definition sz z := sizeVal (Word.repr z).
Definition num z := Vint (Int.repr z).
Definition fits z := 0 <= z <= Word.max_unsigned.
Definition valid z := 0 <= z < two_p width.
Definition len (xs : list Z) := Z.of_nat (List.length xs).
Definition null := sz 0.
Definition ge := globalenv Pipeline.two.
Local Abbreviation run := (exec_stmt function_entry2 ge).
Local Abbreviation call := (eval_funcall function_entry2 ge).
Definition ret z := Out_return (Some (num z,tint)).
Definition ptr (b : block) (x : Z) := Vptr b (Ptrofs.repr x).
Definition addr b x i := ptr b (x + stride * i).
Definition wr m b x i c m' := Mem.storev unitChunk m (addr b x i) (num c) = Some m'.
Inductive writes b x : mem -> Z -> list Z -> mem -> Prop :=
| writes_nil m i : writes b x m i [] m
| writes_cons m i c m' cs m'' :
    wr m b x i c m' -> writes b x m' (i+1) cs m'' ->
    writes b x m i (c::cs) m''.

Lemma len_cons c xs : len (c::xs) = 1 + len xs.
Proof. unfold len. cbn [List.length]. lia. Qed.
Lemma len_cat xs ys : len (xs ++ ys) = len xs + len ys.
Proof. unfold len. rewrite length_app. lia. Qed.
Lemma len_pos xs : 0 <= len xs.
Proof. unfold len. lia. Qed.
Lemma valid_int c : valid c -> 0 <= c <= Int.max_unsigned.
Proof.
  unfold valid. assert (two_p width <= Int.max_unsigned + 1) by (vm_compute; discriminate).
  lia.
Qed.
Lemma char_cast c m : valid c ->
  sem_cast (num c) unitType unitType m = Some (num c) /\
  Val.load_result unitChunk (num c) = num c.
Proof.
  intros H. split; try reflexivity.
  all: first [change (Some (Vint (Int.zero_ext width (Int.repr c))) = Some (num c))
    | change (Vint (Int.zero_ext width (Int.repr c)) = num c)].
  all: assert (E : Int.zero_ext width (Int.repr c) = Int.repr c);
    [ rewrite <- (Int.repr_unsigned (Int.zero_ext _ _)), Int.zero_ext_mod
        by (compute; split; discriminate || reflexivity);
      rewrite Int.unsigned_repr by (apply valid_int; auto);
      rewrite Z.mod_small by exact H; reflexivity
    | rewrite E; reflexivity ].
Qed.
Lemma char_eq c d m : valid c -> valid d ->
  sem_binary_operation ge Oeq (num c) unitType (num d) tint m =
    Some (Val.of_bool (Z.eqb c d)).
Proof.
  intros H K.
  change (Some (Val.of_bool (Int.eq (Int.repr c) (Int.repr d))) =
    Some (Val.of_bool (Z.eqb c d))).
  unfold Int.eq. rewrite !Int.unsigned_repr by (apply valid_int; auto).
  destruct (zeq c d); [subst; rewrite Z.eqb_refl|rewrite (proj2 (Z.eqb_neq _ _) n)]; auto.
Qed.
Lemma index_op b x i m : fits i ->
  sem_binary_operation ge Oadd (ptr b x) (tptr unitType) (sz i) sizeType m =
    Some (addr b x i).
Proof.
  intros H.
  change (Some (Vptr b (Ptrofs.add (Ptrofs.repr x)
    (Ptrofs.mul (Ptrofs.repr stride) (Ptrofs.repr (Word.unsigned (Word.repr i)))))) =
    Some (addr b x i)).
  rewrite Word.unsigned_repr by assumption.
  unfold addr, ptr, Ptrofs.add, Ptrofs.mul.
  f_equal. f_equal. apply Ptrofs.eqm_samerepr, Ptrofs.eqm_add; auto with ints.
Qed.
Lemma add_op a b m : fits a -> fits b ->
  sem_binary_operation ge Oadd (sz a) sizeType (sz b) sizeType m = Some (sz (a+b)).
Proof.
  intros Ha Hb. change (Some (sizeVal (Word.add (Word.repr a) (Word.repr b))) = Some (sz (a+b))).
  unfold Word.add. rewrite !Word.unsigned_repr by assumption. reflexivity.
Qed.
Lemma inc_op a m : fits a ->
  sem_binary_operation ge Oadd (sz a) sizeType (num 1) tint m = Some (sz (a+1)).
Proof. intro H. apply (add_op a 1 m); [exact H|compute; split; discriminate]. Qed.
Lemma lt_op a b m : fits a -> fits b ->
  sem_binary_operation ge Olt (sz a) sizeType (sz b) sizeType m =
  Some (Val.of_bool (a <? b)).
Proof.
  intros Ha Hb.
  change (Some (Val.of_bool (Word.ltu (Word.repr a) (Word.repr b))) =
    Some (Val.of_bool (a <? b))).
  unfold Word.ltu. rewrite !Word.unsigned_repr by assumption.
  destruct (zlt a b); destruct (a <? b) eqn:E; auto;
    [apply Z.ltb_ge in E | apply Z.ltb_lt in E]; lia.
Qed.

Ltac lookup :=
  first [eassumption | apply PTree.gss | rewrite PTree.gso by discriminate; lookup
        | reflexivity].
Ltac temp := apply eval_Etempvar; lookup.
Ltac seq := eapply exec_Sseq_1 with (t1:=E0) (t2:=E0).
Ltac early := eapply exec_Sseq_2; [|discriminate].
Ltac branch flag := eapply exec_Sifthenelse with (v1:=Val.of_bool flag) (b:=flag);
  [ | reflexivity | ].
Ltac const := apply eval_Econst_int.
Ltac norep :=
  repeat (apply list_norepet_cons;
    [cbn [In]; intuition discriminate |]); apply list_norepet_nil.
Ltac entry :=
  eapply function_entry2_intro;
  [norep | norep |
    repeat (apply list_disjoint_cons_l; [|simpl; intuition discriminate]);
    let h := fresh in intros ? ? h; inversion h
  |constructor|reflexivity].
