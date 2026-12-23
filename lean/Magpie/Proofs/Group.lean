import Magpie.Engine.Spec

/-! Hash grouping builds the same groups as filtering the rows once per key. -/

namespace Magpie.Engine
open Spec

theorem distinctKeys_append {κ : Type} [DecidableEq κ] (ks : List κ) (k : κ) :
    distinctKeys (ks ++ [k]) =
      if k ∈ ks then distinctKeys ks else distinctKeys ks ++ [k] := by
  induction ks with
  | nil => simp [distinctKeys]
  | cons j js ih =>
    by_cases e : k = j
    · subst e
      by_cases h : k ∈ js <;> simp [distinctKeys, ih, h]
    · by_cases h : k ∈ js <;> simp [distinctKeys, ih, h, e]

namespace HashGroup
variable {κ σ ρ : Type} [DecidableEq κ] [BEq κ] [LawfulBEq κ] [Hashable κ]

/-- The groups after seeing exactly `rows`. -/
structure Holds (init : σ) (step : σ → ρ → σ) (key : ρ → κ) (rows : List ρ)
    (g : HashGroup κ σ) : Prop where
  order : g.order.toList = distinctKeys (rows.map key)
  states : ∀ k, g.states[k]? =
    if k ∈ rows.map key then some ((rows.filter (key · = k)).foldl step init) else none

variable {init : σ} {step : σ → ρ → σ} {key : ρ → κ}

theorem holds_add {rows : List ρ} {g : HashGroup κ σ} (row : ρ)
    (h : Holds init step key rows g) :
    Holds init step key (rows ++ [row]) (add init step key g row) := by
  obtain ⟨order, states⟩ := h
  have seen : g.states.contains (key row) = decide (key row ∈ rows.map key) := by
    rw [Std.HashMap.contains_eq_isSome_getElem?, states]
    by_cases m : key row ∈ rows.map key <;> simp only [m, ite_true, ite_false] <;> simp
  constructor
  · simp only [add, seen, List.map_append, List.map_cons, List.map_nil, distinctKeys_append]
    by_cases m : key row ∈ rows.map key <;> simp [m, order]
  · intro k
    simp only [add, Std.HashMap.getElem?_alter, states, List.map_append, List.filter_append,
      List.foldl_append]
    by_cases e : key row = k
    · subst e
      by_cases m : key row ∈ rows.map key
      · simp [m]
      · have none : rows.filter (key · = key row) = [] := by
          simp only [List.filter_eq_nil_iff, decide_eq_true_eq]
          exact fun r hr e => m (e ▸ List.mem_map_of_mem hr)
        simp [m, none]
    · simp [e, Ne.symm e]

theorem holds_foldl (rows : List ρ) : ∀ {seen : List ρ} {g : HashGroup κ σ},
    Holds init step key seen g →
    Holds init step key (seen ++ rows) (rows.foldl (add init step key) g) := by
  induction rows with
  | nil => intro seen g h; simpa using h
  | cons row rows ih => intro seen g h; simpa using ih (holds_add row h)

omit [BEq κ] [LawfulBEq κ] [Hashable κ] in
theorem mem_distinctKeys {k : κ} {ks : List κ} : k ∈ distinctKeys ks ↔ k ∈ ks := by
  induction ks with
  | nil => simp [distinctKeys]
  | cons j js ih => by_cases e : k = j <;> simp [distinctKeys, ih, e]

/-- One pass over the rows gives, for each distinct key, the fold over its rows. -/
theorem run_eq (rows : List ρ) :
    run init step key rows = (distinctKeys (rows.map key)).map fun k =>
      (k, (rows.filter (key · = k)).foldl step init) := by
  have h : Holds init step key rows (rows.foldl (add init step key) empty) := by
    simpa using holds_foldl rows (seen := []) (g := empty)
      ⟨by simp [empty, distinctKeys], by simp [empty]⟩
  simp only [run, h.order]
  refine List.map_congr_left fun k hk => ?_
  rw [h.states, ite_eq_left (mem_distinctKeys.mp hk)]
  rfl

end HashGroup
end Magpie.Engine
