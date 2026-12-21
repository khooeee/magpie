import Magpie.Proofs.Like
import Magpie.Proofs.Query
import Magpie.Proofs.Sort

/-! What is proved about the engine, and that each proof is complete. The checks
below fail the build if a proof is skipped or leans on an unproved assumption. -/

/-- info: 'Magpie.Engine.run_eq_spec' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms Magpie.Engine.run_eq_spec

/-- info: 'Magpie.Engine.sortRows_perm' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms Magpie.Engine.sortRows_perm

/-- info: 'Magpie.Engine.sortRows_sorted' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms Magpie.Engine.sortRows_sorted

/-- info: 'Magpie.Like.run_iff' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms Magpie.Like.run_iff
