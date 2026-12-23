import Magpie.Proofs.Aggregate
import Magpie.Proofs.Group

/-! The engine gives exactly the answers the specification asks for. -/

namespace Magpie.Engine
open Plan

theorem stepAll_foldl (aggs : List Agg) (rows : List Row) : ∀ accs : List Accumulator,
    rows.foldl (stepAll aggs) accs = List.zipWith
      (fun agg acc => (rows.map fun row => eval row agg.arg).foldl Accumulator.step acc)
      aggs accs ∨ aggs.length ≠ accs.length := by
  induction rows with
  | nil =>
    intro accs
    by_cases h : aggs.length = accs.length
    · left
      apply List.ext_getElem <;> simp [h]
    · exact .inr h
  | cons row rows ih =>
    intro accs
    by_cases h : aggs.length = accs.length
    · left
      rcases ih (stepAll aggs accs row) with e | e
      · rw [List.foldl_cons, e]
        apply List.ext_getElem <;> simp [stepAll]
      · simp [stepAll, h] at e
    · exact .inr h

theorem group_finish (aggs : List Agg) (rows : List Row) :
    (rows.foldl (stepAll aggs) (aggs.map fun a => Accumulator.init a.fn)).map (·.finish) =
      aggs.map fun a => Spec.aggregate a.fn (rows.map fun row => eval row a.arg) := by
  rcases stepAll_foldl aggs rows (aggs.map fun a => Accumulator.init a.fn) with e | e
  · rw [e]
    apply List.ext_getElem
    · simp
    · intro i _ _
      simp only [List.getElem_map, List.getElem_zipWith, Accumulator.foldl_finish]
  · simp at e

theorem runGrouping_eq_spec (g : Grouping) (rows : List Row) :
    runGrouping g rows = Spec.grouping g rows := by
  unfold runGrouping Spec.grouping
  by_cases h : g.keys = []
  · simp [h, Spec.groupRow, group_finish]
  · simp [h, HashGroup.run_eq, Spec.groupRow, group_finish]

/-- For every query and every table, the engine's answer is the specified answer. -/
theorem run_eq_spec (q : Query) (rows : List Row) : run q rows = Spec.run q rows := by
  unfold run Spec.run
  cases q.grouping <;> simp [runGrouping_eq_spec]

end Magpie.Engine
