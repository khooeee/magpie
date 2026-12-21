import Magpie.Engine.Sort

/-! `Value.le` is a total order, so sorting and `MIN`/`MAX` have one right answer. -/

namespace Magpie.Value

theorem le_total (a b : Value) : (a.le b || b.le a) = true := by
  cases a <;> cases b <;> simp [le, rank]
  case bool.bool a b => cases a <;> cases b <;> simp
  case int.int => omega
  case ratio.ratio => exact Rat.le_total
  case date.date => omega
  case timestamp.timestamp => omega
  case text.text => exact Std.le_total

theorem le_trans (a b c : Value) : a.le b = true → b.le c = true → a.le c = true := by
  cases a <;> cases b <;> cases c <;> simp [le, rank]
  case bool.bool.bool a b c => cases a <;> cases b <;> cases c <;> simp
  case int.int.int => omega
  case ratio.ratio.ratio => exact Rat.le_trans
  case date.date.date => omega
  case timestamp.timestamp.timestamp => omega
  case text.text.text => exact Std.le_trans

theorem le_antisymm (a b : Value) : a.le b = true → b.le a = true → a = b := by
  cases a <;> cases b <;> simp [le, rank]
  case bool.bool a b => cases a <;> cases b <;> simp
  case int.int => omega
  case ratio.ratio => exact Rat.le_antisymm
  case date.date => omega
  case timestamp.timestamp => omega
  case text.text => exact Std.le_antisymm

theorem le_refl (a : Value) : a.le a = true := by
  have := le_total a a; simpa using this

end Magpie.Value
