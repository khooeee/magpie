import Magpie.Proofs.Order

/-! `ORDER BY` returns the same rows it was given, in the order asked for. -/

namespace Magpie.Engine

theorem keysLe_total (ds : List Bool) (as bs : List Value) :
    (keysLe ds as bs || keysLe ds bs as) = true := by
  induction ds generalizing as bs with
  | nil => simp [keysLe]
  | cons d ds ih =>
    cases as <;> cases bs <;> simp [keysLe]
    case cons.cons a as b bs =>
      have h := Value.le_total a b
      have t := ih as bs
      cases d <;> cases hab : a.le b <;> cases hba : b.le a <;> simp_all

theorem keysLe_trans (ds : List Bool) (as bs cs : List Value) :
    keysLe ds as bs = true → keysLe ds bs cs = true → keysLe ds as cs = true := by
  induction ds generalizing as bs cs with
  | nil => simp [keysLe]
  | cons d ds ih =>
    cases as <;> cases bs <;> cases cs <;> simp [keysLe]
    case cons.cons.cons a as b bs c cs =>
      have t := ih as bs cs
      have h1 := Value.le_trans a b c
      have h2 := Value.le_trans c b a
      have h3 := Value.le_trans b c a
      have h4 := Value.le_trans c a b
      have h5 := Value.le_trans b a c
      have h6 := Value.le_trans a c b
      cases d <;> cases hab : a.le b <;> cases hba : b.le a <;> cases hbc : b.le c <;>
        cases hcb : c.le b <;> cases hac : a.le c <;> cases hca : c.le a <;> simp_all

variable {ρ : Type}

/-- Sorting only reorders rows: none are lost, added or changed. -/
theorem sortRows_perm (ds : List Bool) (keys : ρ → List Value) (rows : List ρ) :
    (sortRows ds keys rows).Perm rows := by
  unfold sortRows
  split
  · exact .refl _
  · have h := (List.mergeSort_perm (rows.map fun r => (keys r, r))
      fun a b => keysLe ds a.1 b.1).map (·.2)
    simpa [List.map_map, Function.comp_def] using h

/-- Every row comes before all the rows whose keys sort after its own. -/
theorem sortRows_sorted (ds : List Bool) (keys : ρ → List Value) (rows : List ρ) :
    (sortRows ds keys rows).Pairwise fun a b => keysLe ds (keys a) (keys b) = true := by
  unfold sortRows
  split
  · next h =>
    have : ds = [] := by simpa using h
    subst this
    simp [keysLe, List.pairwise_iff_forall_sublist]
  · have sorted := List.pairwise_mergeSort
      (le := fun a b : List Value × ρ => keysLe ds a.1 b.1)
      (fun a b c => keysLe_trans ds a.1 b.1 c.1) (fun a b => keysLe_total ds a.1 b.1)
      (rows.map fun r => (keys r, r))
    rw [List.pairwise_map]
    refine sorted.imp_of_mem fun {a b} ha hb h => ?_
    have key (x) (hx : x ∈ (rows.map fun r => (keys r, r)).mergeSort
        fun a b => keysLe ds a.1 b.1) : keys x.2 = x.1 := by
      have := (List.mergeSort_perm _ _).mem_iff.mp hx
      simp only [List.mem_map] at this
      obtain ⟨r, _, rfl⟩ := this
      rfl
    rw [key a ha, key b hb]
    exact h

end Magpie.Engine
