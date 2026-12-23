import Magpie.Engine.Spec
import Magpie.Proofs.Order

/-! Folding an accumulator over a group gives the aggregate of the whole group. -/

namespace Magpie.Engine
open Plan

namespace Spec

theorem distinctCount_append (vs : List Value) (v : Value) :
    distinctCount (vs ++ [v]) =
      if v ∈ vs then distinctCount vs else distinctCount vs + 1 := by
  induction vs with
  | nil => simp [distinctCount]
  | cons w ws ih =>
    by_cases hw : w ∈ ws <;> by_cases hv : v ∈ ws <;> by_cases e : v = w <;>
      simp_all [distinctCount, eq_comm]

/-- `least` is one of the values, and none sorts before it. -/
theorem least_spec (vs : List Value) (h : vs ≠ []) :
    least vs ∈ vs ∧ ∀ v ∈ vs, (least vs).le v = true := by
  induction vs with
  | nil => contradiction
  | cons w ws ih =>
    unfold least
    split
    · next all => simp_all [Value.le_refl]
    · next notAll =>
      have ne : ws ≠ [] := by rintro rfl; simp at notAll
      obtain ⟨mem, low⟩ := ih ne
      refine ⟨List.mem_cons_of_mem _ mem, fun v hv => ?_⟩
      rcases List.mem_cons.mp hv with rfl | hv
      · simp only [List.all_eq_true, Classical.not_forall] at notAll
        obtain ⟨x, hx, hvx⟩ := notAll
        have := Value.le_total v x
        exact Value.le_trans _ _ _ (low x hx) (by simp_all)
      · exact low v hv

/-- `greatest` is one of the values, and sorts before none. -/
theorem greatest_spec (vs : List Value) (h : vs ≠ []) :
    greatest vs ∈ vs ∧ ∀ v ∈ vs, v.le (greatest vs) = true := by
  induction vs with
  | nil => contradiction
  | cons w ws ih =>
    unfold greatest
    split
    · next all => simp_all [Value.le_refl]
    · next notAll =>
      have ne : ws ≠ [] := by rintro rfl; simp at notAll
      obtain ⟨mem, high⟩ := ih ne
      refine ⟨List.mem_cons_of_mem _ mem, fun v hv => ?_⟩
      rcases List.mem_cons.mp hv with rfl | hv
      · simp only [List.all_eq_true, Classical.not_forall] at notAll
        obtain ⟨x, hx, hxv⟩ := notAll
        have := Value.le_total v x
        exact Value.le_trans _ _ _ (by simp_all) (high x hx)
      · exact high v hv

theorem least_unique {vs : List Value} {m : Value} (mem : m ∈ vs)
    (low : ∀ v ∈ vs, m.le v = true) : least vs = m := by
  have ⟨mem', low'⟩ := least_spec vs (List.ne_nil_of_mem mem)
  exact Value.le_antisymm _ _ (low' m mem) (low _ mem')

theorem greatest_unique {vs : List Value} {m : Value} (mem : m ∈ vs)
    (high : ∀ v ∈ vs, v.le m = true) : greatest vs = m := by
  have ⟨mem', high'⟩ := greatest_spec vs (List.ne_nil_of_mem mem)
  exact Value.le_antisymm _ _ (high _ mem') (high' m mem)

end Spec

namespace Accumulator
open Spec

/-- What an accumulator must hold after seeing exactly the non-null values `vs`. -/
def Holds : AggFn → List Value → Accumulator → Prop
  | .count, vs, .count n => n = vs.length
  | .countDistinct, vs, .distinct seen =>
    seen.size = distinctCount vs ∧ ∀ v, v ∈ seen ↔ v ∈ vs
  | .sum, vs, .sum n t | .avg, vs, .avg n t => n = vs.length ∧ t = total vs
  | .min, vs, .min best => best.getD .null = least vs ∧ (best = none ↔ vs = [])
  | .max, vs, .max best => best.getD .null = greatest vs ∧ (best = none ↔ vs = [])
  | _, _, _ => False

theorem holds_init (fn : AggFn) : Holds fn [] (init fn) := by
  cases fn <;> simp [Holds, init, distinctCount, total, least, greatest]

theorem smaller_eq {best : Option Value} {vs : List Value} (v : Value)
    (h : best.getD .null = least vs) (e : best = none ↔ vs = []) :
    smaller best v = least (vs ++ [v]) := by
  symm
  cases best with
  | none => simp [e.mp rfl, smaller, least]
  | some b =>
    have ne : vs ≠ [] := fun h => by simpa using e.mpr h
    obtain ⟨mem, low⟩ := least_spec vs ne
    simp only [Option.getD_some] at h
    subst h
    have tot := Value.le_total (least vs) v
    simp only [smaller]
    split
    · next hle => exact least_unique (by simp [mem]) (by simp_all; grind)
    · next hle =>
      have hv : v.le (least vs) = true := by simp_all
      refine least_unique (by simp) fun w hw => ?_
      rcases List.mem_append.mp hw with hw | hw
      · exact Value.le_trans _ _ _ hv (low w hw)
      · simp_all [Value.le_refl]

theorem larger_eq {best : Option Value} {vs : List Value} (v : Value)
    (h : best.getD .null = greatest vs) (e : best = none ↔ vs = []) :
    larger best v = greatest (vs ++ [v]) := by
  symm
  cases best with
  | none => simp [e.mp rfl, larger, greatest]
  | some b =>
    have ne : vs ≠ [] := fun h => by simpa using e.mpr h
    obtain ⟨mem, high⟩ := greatest_spec vs ne
    simp only [Option.getD_some] at h
    subst h
    have tot := Value.le_total (greatest vs) v
    simp only [larger]
    split
    · next hle => exact greatest_unique (by simp [mem]) (by simp_all; grind)
    · next hle =>
      have hv : (greatest vs).le v = true := by simp_all
      refine greatest_unique (by simp) fun w hw => ?_
      rcases List.mem_append.mp hw with hw | hw
      · exact Value.le_trans _ _ _ (high w hw) hv
      · simp_all [Value.le_refl]

theorem holds_step {fn : AggFn} {vs : List Value} {acc : Accumulator} (v : Value)
    (hv : v.isNull = false) (h : Holds fn vs acc) : Holds fn (vs ++ [v]) (acc.step v) := by
  cases fn <;> cases acc <;> simp only [Holds] at h <;> simp only [step, hv, Holds] <;> try trivial
  case count.count => simp [h]
  case countDistinct.distinct seen =>
    obtain ⟨size, mem⟩ := h
    refine ⟨?_, fun w => ?_⟩
    · simp [Std.HashSet.size_insert, distinctCount_append, size, mem]
    · rw [Std.HashSet.mem_insert, mem, List.mem_append, List.mem_singleton, beq_iff_eq,
        or_comm, eq_comm (a := v)]
  case sum.sum => simp [h, total]
  case avg.avg => simp [h, total]
  case min.min => simp [smaller_eq v h.1 h.2]
  case max.max => simp [larger_eq v h.1 h.2]

theorem holds_foldl {fn : AggFn} (vs : List Value) : ∀ {seen : List Value} {acc : Accumulator},
    Holds fn seen acc → Holds fn (seen ++ vs.filter (!·.isNull)) (vs.foldl step acc) := by
  induction vs with
  | nil => intro seen acc h; simpa using h
  | cons v vs ih =>
    intro seen acc h
    cases hv : v.isNull with
    | true => simpa [step, hv] using ih h
    | false => simpa [hv] using ih (holds_step v hv h)

theorem finish_eq {fn : AggFn} {vs : List Value} {acc : Accumulator}
    (nn : ∀ v ∈ vs, v.isNull = false) (h : Holds fn vs acc) : acc.finish = aggregate fn vs := by
  have keep : vs.filter (!·.isNull) = vs := List.filter_eq_self.mpr (by simpa using nn)
  simp only [aggregate, keep]
  clear keep nn
  cases fn <;> cases acc <;> simp only [Holds] at h <;>
    simp [finish, h, List.length_eq_zero_iff]

/-- One pass with an accumulator gives the aggregate of all the values. -/
theorem foldl_finish (fn : AggFn) (vs : List Value) :
    (vs.foldl step (init fn)).finish = aggregate fn vs := by
  have h := holds_foldl vs (holds_init fn)
  rw [finish_eq (by simp) h]
  simp [aggregate, List.filter_filter]

end Accumulator
end Magpie.Engine
