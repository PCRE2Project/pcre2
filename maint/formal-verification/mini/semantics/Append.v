
Definition counted (rest : heap) (u : N) : heap :=
  fun b => if block_eq_dec b count then [Some u] else rest b.

Definition atAppend rest u lim n buf (k : nat) vs :=
  let env := [ptr buf; num lim; ptr count; ptr temp; num n; unset] in
  State (Frame (appendPC + k) env vs) [] (counted rest u).

Theorem append_guard mx u lim n fuel buf rest :
  u <= lim ->
  let here := atAppend rest u lim n buf in
  run program mx (fuel+7) (here 0%nat []) =
    run program mx fuel (here 7%nat [flag (lim-u <? n)]).
Proof.
  intros valid here. rewrite Nat.add_comm.
  change ((let! s := step mx minus (here 6%nat [num u; num lim; num n]) in
            run program mx (S fuel) s) =
          run program mx fuel (here 7%nat [flag (lim-u <? n)])).
  assert (sub : step mx minus (here 6%nat [num u; num lim; num n]) =
                Some (here 6%nat [num (lim-u); num n])).
  { cbn [here atAppend step binary]. apply N.leb_le in valid. rewrite valid. reflexivity. }
  rewrite sub. reflexivity.
Qed.

Theorem append_reject mx u lim n buf rest :
  u <= lim -> lim < u + n ->
  run program mx 10 (atAppend rest u lim n buf 0%nat []) = Some (0, counted rest u).
Proof.
  intros valid full. replace 10%nat with (3+7)%nat by reflexivity.
  assert (lt : (lim-u <? n) = true) by (apply N.ltb_lt; lia).
  rewrite (append_guard mx u lim n 3 buf rest valid), lt. reflexivity.
Qed.

Theorem append_query mx u lim n rest :
  u+n <= lim -> lim <= mx ->
  run program mx 22 (atAppend rest u lim n null 0%nat []) =
    Some (1, counted (counted rest u) (u+n)).
Proof.
  intros fits bound. replace 22%nat with (15+7)%nat by reflexivity.
  assert (ge : (lim-u <? n) = false) by (apply N.ltb_ge; lia).
  rewrite (append_guard mx u lim n 15 null rest ltac:(lia)), ge.
  pose (here := atAppend rest u lim n null).
  change ((let! s := step mx plus (here 41%nat [num n; num u; num 0; ptr count]) in
            run program mx 3 s) = Some (1, counted (counted rest u) (u+n))).
  assert (add : step mx plus (here 41%nat [num n; num u; num 0; ptr count]) =
                Some (here 41%nat [num (u+n); num 0; ptr count])).
  { assert (ok : (u+n <=? mx) = true) by (apply N.leb_le; lia).
    cbn [here atAppend step binary]. rewrite ok. reflexivity. }
  rewrite add. reflexivity.
Qed.
