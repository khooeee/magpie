import Magpie.Like

/-! What `LIKE` means, and that the matcher decides it. -/

namespace Magpie.Like

/-- `%` matches any run of characters, `_` any single one, and the rest themselves. -/
inductive Matches : List Tok → List Char → Prop where
  | nil : Matches [] []
  | char {c p s} : Matches p s → Matches (.char c :: p) (c :: s)
  | one {c p s} : Matches p s → Matches (.one :: p) (c :: s)
  | any {p s} (skipped : List Char) : Matches p s → Matches (.any :: p) (skipped ++ s)

theorem run_iff (p : List Tok) (s : List Char) : run p s = true ↔ Matches p s := by
  fun_induction run p s with
  | case1 => simp [Matches.nil]
  | case2 => simp only [Bool.false_eq_true, false_iff]; intro h; cases h
  | case3 c p d s ih =>
    simp only [Bool.and_eq_true, beq_iff_eq, ih]
    constructor
    · rintro ⟨rfl, h⟩; exact .char h
    · intro h; cases h with | char h => exact ⟨rfl, h⟩
  | case4 => simp only [Bool.false_eq_true, false_iff]; intro h; cases h
  | case5 p d s ih =>
    rw [ih]
    constructor
    · exact .one
    · intro h; cases h with | one h => exact h
  | case6 => simp only [Bool.false_eq_true, false_iff]; intro h; cases h
  | case7 p ih =>
    rw [ih]
    constructor
    · exact fun h => .any [] h
    · intro h
      generalize e : ([] : List Char) = s at h
      cases h with
      | any skipped h => simp_all
  | case8 p d s ih1 ih2 =>
    rw [Bool.or_eq_true, ih1, ih2]
    constructor
    · rintro (h | h)
      · exact .any [] h
      · generalize e : s = t at h
        cases h with
        | any skipped h => subst e; exact .any (d :: skipped) h
    · intro h
      generalize e : d :: s = t at h
      cases h with
      | any skipped h =>
        cases skipped with
        | nil => left; simpa [e] using h
        | cons c rest =>
          simp only [List.cons_append, List.cons.injEq] at e
          right; rw [e.2]; exact .any rest h

end Magpie.Like
