theory Mini imports Main
begin

datatype token = BeginT | EndT | One | Many | Lit nat

fun fragment :: "token \<Rightarrow> nat list" where
  "fragment BeginT = @START@"
| "fragment EndT = @STOP@"
| "fragment One = @ONE@"
| "fragment Many = @MANY@"
| "fragment (Lit c) = (if c \<in> set @SPECIAL@ then @QUOTED@ else @PLAIN@)"

datatype rx = BeginR | EndR | Except nat | RepeatExcept nat | Exact nat

fun compile_token :: "token \<Rightarrow> rx" where
  "compile_token BeginT = BeginR"
| "compile_token EndT = EndR"
| "compile_token One = Except 47"
| "compile_token Many = RepeatExcept 47"
| "compile_token (Lit c) = Exact c"

fun spell :: "rx \<Rightarrow> nat list" where
  "spell BeginR = [92,65]"
| "spell EndR = [92,122]"
| "spell (Except c) = [91,94,c,93]"
| "spell (RepeatExcept c) = [91,94,c,93,42]"
| "spell (Exact c) = (if c \<in> set [92,63,42,43,124,46,94,36,123,125,91,93,40,41]
                      then [92,c] else [c])"

lemma fragment_ok: "fragment t = spell (compile_token t)"
  by (cases t) simp_all

fun pass :: "nat \<Rightarrow> nat \<Rightarrow> token list \<Rightarrow> nat list option" where
  "pass lim used [] = Some []"
| "pass lim used (t # ts) =
    (let w = fragment t in
     if length w \<le> lim - used then
       map_option ((@) w) (pass lim (used + length w) ts)
     else None)"

lemma store_safe:
  fixes used lim n i :: nat
  assumes "used \<le> lim" "n \<le> lim - used" "i < n"
  shows "used + i < lim \<and> used + n \<le> lim"
  using assms by arith

definition render where "render ts = concat (map spell (map compile_token ts))"

lemma pass_ok:
  assumes "used \<le> lim"
  shows "pass lim used ts =
    (if used + length (render ts) \<le> lim then Some (render ts) else None)"
  using assms
proof (induction ts arbitrary: used)
  case Nil
  then show ?case by (simp add: render_def)
next
  case (Cons t ts)
  have step: "render (t # ts) = fragment t @ render ts"
    by (simp add: render_def fragment_ok)
  show ?case
  proof (cases "length (fragment t) \<le> lim - used")
    case True
    have fit: "used + length (fragment t) \<le> lim" using Cons.prems True by arith
    show ?thesis by (simp add: step Let_def True Cons.IH[OF fit] add.assoc split: if_splits)
  next
    case False
    then have "lim < used + (length (fragment t) + length (render ts))" by arith
    then show ?thesis by (simp add: step Let_def False)
  qed
qed

fun glob_chunk :: "token \<Rightarrow> nat list \<Rightarrow> bool" where
  "glob_chunk BeginT s = (s = [])"
| "glob_chunk EndT s = (s = [])"
| "glob_chunk One s = (\<exists>x. s = [x] \<and> x \<noteq> 47)"
| "glob_chunk Many s = (47 \<notin> set s)"
| "glob_chunk (Lit c) s = (s = [c])"

fun regex_chunk :: "rx \<Rightarrow> nat list \<Rightarrow> bool" where
  "regex_chunk BeginR s = (s = [])"
| "regex_chunk EndR s = (s = [])"
| "regex_chunk (Except c) s = (\<exists>x. s = [x] \<and> x \<noteq> c)"
| "regex_chunk (RepeatExcept c) s = (\<forall>x \<in> set s. x \<noteq> c)"
| "regex_chunk (Exact c) s = (s = [c])"

fun accepts :: "('a \<Rightarrow> nat list \<Rightarrow> bool) \<Rightarrow> 'a list \<Rightarrow> nat list \<Rightarrow> bool" where
  "accepts f [] s = (s = [])"
| "accepts f (a # rest) s = (\<exists>u v. s = u @ v \<and> f a u \<and> accepts f rest v)"

lemma meaning:
  "accepts glob_chunk ts s \<longleftrightarrow> accepts regex_chunk (map compile_token ts) s"
proof -
  have atom: "glob_chunk a u \<longleftrightarrow> regex_chunk (compile_token a) u" for a u
    by (cases a) auto
  show ?thesis by (induction ts arbitrary: s) (simp_all add: atom)
qed

theorem conversion:
  assumes "length (render ts) \<le> lim"
  shows "pass lim 0 ts = Some (render ts) \<and>
         (accepts glob_chunk ts s \<longleftrightarrow> accepts regex_chunk (map compile_token ts) s)"
  by (simp add: pass_ok assms meaning)

inductive reads_glob :: "nat list \<Rightarrow> token list \<Rightarrow> bool" where
  "reads_glob [] []"
| "reads_glob g ts \<Longrightarrow> reads_glob (92 # c # g) (Lit c # ts)"
| "reads_glob g ts \<Longrightarrow> reads_glob (63 # g) (One # ts)"
| "reads_glob g ts \<Longrightarrow> reads_glob (42 # g) (Many # ts)"
| "c \<noteq> 92 \<Longrightarrow> c \<noteq> 63 \<Longrightarrow> c \<noteq> 42 \<Longrightarrow> reads_glob g ts \<Longrightarrow> reads_glob (c # g) (Lit c # ts)"

fun scan :: "nat list \<Rightarrow> token list option" where
  "scan [] = Some []"
| "scan (c # rest) =
    (if c = @ESC@ then
       (case rest of [] \<Rightarrow> None | x # xs \<Rightarrow> map_option ((#) (Lit x)) (scan xs))
     else
       map_option ((#) (if c = @ONE_TEST@ then One else if c = @MANY_TEST@ then Many else Lit c))
         (scan rest))"

lemma scan_ok: "reads_glob g ts \<Longrightarrow> scan g = Some ts"
  by (induction rule: reads_glob.induct) simp_all

lemma trailing: "reads_glob g ts \<Longrightarrow> scan (g @ [92]) = None"
  by (induction rule: reads_glob.induct) simp_all

datatype result = Error | Query nat | Short nat | Written "nat list"

definition convert :: "nat list \<Rightarrow> nat \<Rightarrow> nat option \<Rightarrow> result" where
  "convert g lim cap =
   (case scan g of None \<Rightarrow> Error | Some ts \<Rightarrow>
    (let tokens = BeginT # ts @ [EndT] in
     case pass lim 0 tokens of None \<Rightarrow> Error | Some w \<Rightarrow>
     (case cap of None \<Rightarrow> Query (length w) | Some n \<Rightarrow>
      (if n \<le> length w then Short (length w) else
       case pass (n - 1) 0 tokens of None \<Rightarrow> Error | Some v \<Rightarrow> Written (v @ [0])))))"

definition expected where
  "expected w cap =
   (case cap of None \<Rightarrow> Query (length w) | Some n \<Rightarrow>
    if length w < n then Written (w @ [0]) else Short (length w))"

theorem overflow:
  assumes "reads_glob g ts" "lim < length (render (BeginT # ts @ [EndT]))"
  shows "convert g lim cap = Error"
  using assms by (simp add: convert_def Let_def scan_ok pass_ok del: pass.simps)

theorem end_to_end:
  assumes "reads_glob g ts" "length (render (BeginT # ts @ [EndT])) \<le> lim"
  shows "convert g lim cap = expected (render (BeginT # ts @ [EndT])) cap \<and>
         (accepts glob_chunk ts s \<longleftrightarrow> accepts regex_chunk (map compile_token ts) s)"
  using assms by (cases cap) (auto simp: convert_def expected_def Let_def scan_ok
    pass_ok meaning split: if_splits simp del: pass.simps)

type_synonym cells = "nat option list"

fun copy_cells :: "nat list \<Rightarrow> cells \<Rightarrow> cells option" where
  "copy_cells [] m = Some m"
| "copy_cells (x # xs) [] = None"
| "copy_cells (x # xs) (y # ys) = map_option ((#) (Some x)) (copy_cells xs ys)"

lemma copy_ok:
  "length w \<le> length m \<Longrightarrow> copy_cells w m = Some (map Some w @ drop (length w) m)"
proof (induction w arbitrary: m)
  case Nil
  then show ?case by simp
next
  case (Cons x xs)
  then show ?case by (cases m) auto
qed

fun apply_result :: "result \<Rightarrow> cells \<Rightarrow> cells option" where
  "apply_result (Written w) m = copy_cells w m"
| "apply_result _ m = Some m"

theorem buffer_correct:
  assumes "reads_glob g ts" "length (render (BeginT # ts @ [EndT])) \<le> lim"
  defines "w \<equiv> render (BeginT # ts @ [EndT])"
  shows "apply_result (convert g lim (Some (length m))) m =
    (if length w < length m then Some (map Some (w @ [0]) @ drop (length w + 1) m)
     else Some m)"
proof -
  have eq: "convert g lim (Some (length m)) = expected w (Some (length m))"
    using end_to_end[OF assms(1,2)] by (simp add: w_def)
  show ?thesis
  proof (cases "length w < length m")
    case True
    then have "length (w @ [0]) \<le> length m" by simp
    then show ?thesis by (simp add: eq expected_def True copy_ok)
  next
    case False
    then show ?thesis by (simp add: eq expected_def)
  qed
qed

end
