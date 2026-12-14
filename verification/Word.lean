import Sloth

/-! A fixed-width model of Solidity evaluation and verification, including MULMOD's wide
    intermediate and the unchecked subtraction. Inputs are decoded words. -/
namespace Sloth.Word

abbrev U256 := BitVec 256
def word := BitVec.ofNat 256

theorem fit {x : Nat} (h : x < limit) : (word x).toNat = x :=
  (BitVec.toNat_ofNat _ _).trans (Nat.mod_eq_of_lt h)

def mulmod (a b p : U256) : U256 :=
  ((a.setWidth 512 * b.setWidth 512) % p.setWidth 512).setWidth 256

set_option exponentiation.threshold 512 in
set_option maxRecDepth 4096 in
theorem product (a b p : U256) (pos : 0 < p.toNat) :
    (mulmod a b p).toNat = a.toNat * b.toNat % p.toNat := by
  have wide (x : U256) : (x.setWidth 512).toNat = x.toNat := by
    rw [BitVec.toNat_setWidth, Nat.mod_eq_of_lt (BitVec.toNat_lt_twoPow_of_le (by decide))]
  have bound : a.toNat * b.toNat < 2^512 := by
    rw [show 512 = 256+256 by rfl, Nat.pow_add]
    exact Nat.mul_lt_mul_of_lt_of_lt a.isLt b.isLt
  rw [mulmod, BitVec.toNat_setWidth, BitVec.toNat_umod, BitVec.toNat_mul,
      wide, wide, wide, Nat.mod_eq_of_lt bound,
      Nat.mod_eq_of_lt (Nat.lt_trans (Nat.mod_lt _ pos) p.isLt)]

def decode (p y : U256) : U256 :=
  let z := mulmod y y p
  if y &&& 1 = 0 then z else p - z

private theorem lowBit (y : U256) : (y &&& 1 = 0) ↔ y.toNat % 2 = 0 := by
  rw [BitVec.toNat_eq, BitVec.toNat_and]
  exact congrArg (· = 0) (Nat.and_one_is_mod y.toNat) |>.to_iff

theorem parity (p y : U256) (pos : 0 < p.toNat) :
    (decode p y).toNat = signedSquare p.toNat y.toNat := by
  have le : mulmod y y p ≤ p := by
    change (mulmod y y p).toNat ≤ p.toNat
    rw [product _ _ _ pos]
    exact Nat.le_of_lt (Nat.mod_lt _ pos)
  have even := lowBit y
  unfold decode signedSquare square
  simp only [even]
  split <;> simp only [BitVec.toNat_sub_of_le le, product _ _ _ pos]

def mix (p m y : U256) : U256 :=
  let flipped := y ^^^ m
  if flipped = 0 ∨ flipped ≥ p then y else flipped

theorem mix_eq (p m y : U256) :
    (mix p m y).toNat = permute p.toNat m.toNat y.toNat := by
  have zero : (y ^^^ m = 0) ↔ (y.toNat ^^^ m.toNat = 0) := by
    rw [BitVec.toNat_eq, BitVec.toNat_xor]
    rfl
  have ge : (y ^^^ m ≥ p) ↔ p.toNat ≤ y.toNat ^^^ m.toNat := by
    rw [← BitVec.toNat_xor]
    rfl
  unfold mix permute
  simp only [zero, ge]
  split <;> simp [BitVec.toNat_xor]

def undo (p m : U256) : Nat → U256 → U256
  | 0, y => y
  | n+1, y => undo p m n (mix p m (decode p y))

theorem undo_eq (p m y : U256) (n : Nat) (pos : 0 < p.toNat) :
    (undo p m n y).toNat = rounds (backward p.toNat m.toNat) n y.toNat := by
  induction n generalizing y with
  | zero => rfl
  | succ n ih => rw [undo, ih, mix_eq, parity _ _ pos, round_succ, backward]

theorem mask_fit (p : U256) (pos : 0 < p.toNat) : mask p.toNat < limit := by
  have bits := (Nat.log2_lt (Nat.ne_of_gt pos)).mpr p.isLt
  have h := Nat.pow_le_pow_right (n := 2) (by decide) (show (p.toNat.log2+1)/2 ≤ 128 by omega)
  unfold mask limit
  omega

def makeMask (p : U256) : U256 :=
  word (if p.toNat >>> 255 ≠ 0 then 2^128 - 1 else 2^(bitCount p.toNat / 2) - 1)

theorem makeMask_eq (p : U256) (pos : 0 < p.toNat) :
    (makeMask p).toNat = mask p.toNat := by
  rw [makeMask, solidity_mask pos p.isLt, fit (mask_fit p pos)]

def verify (p s n y : U256) : Bool :=
  if p ≤ 3 ∨ p % 4 ≠ 3 ∨ n = 0 then false
  else if s % p = 0 ∨ y = 0 ∨ y ≥ p then false
  else decide (s % p = undo p (makeMask p) n.toNat y)

theorem verify_eq (p s n y : U256) :
    verify p s n y = true ↔ accepts p.toNat s.toNat n.toNat y.toNat := by
  have lt (x : U256) : x.toNat < limit := x.isLt
  have zero (x : U256) : x = 0 ↔ x.toNat = 0 := BitVec.toNat_eq
  have small : p ≤ 3 ↔ p.toNat ≤ 3 := Iff.rfl
  have shape : (p % 4 = 3) ↔ p.toNat % 4 = 3 := by rw [BitVec.toNat_eq, BitVec.toNat_umod]; rfl
  have ge : y ≥ p ↔ p.toNat ≤ y.toNat := Iff.rfl
  unfold verify accepts valid Canon
  simp only [small, ne_eq, shape, zero, ge, BitVec.toNat_umod, lt]
  split
  · simp; omega
  · split
    · simp; omega
    · have pos : 0 < p.toNat := by omega
      rw [decide_eq_true_eq, BitVec.toNat_eq, BitVec.toNat_umod, undo_eq _ _ _ _ pos, makeMask_eq p pos]
      have nz : s.toNat ≠ 0 := by
        intro h
        have eq : s.toNat % p.toNat = 0 := by rw [h, Nat.zero_mod]
        omega
      constructor
      · intro eq
        exact ⟨by simp only [true_and]; omega, by omega, eq.symm⟩
      · exact fun h => h.2.2.symm

-- Use natural loop counters after decoding the words. Every decrement or
-- right shift is taken on a positive counter and strictly decreases it.
def power (p acc base : U256) (e : Nat) : U256 :=
  if e = 0 then acc else
    power p (if e &&& 1 = 1 then mulmod acc base p else acc) (mulmod base base p) (e >>> 1)
termination_by e
decreasing_by rw [Nat.shiftRight_eq_div_pow]; omega

theorem power_eq (p acc base : U256) (e : Nat) (pos : 0 < p.toNat) :
    (power p acc base e).toNat = powLoop p.toNat acc.toNat base.toNat e := by
  induction e using Nat.strongRecOn generalizing acc base with
  | ind e ih =>
    rw [power, powLoop]
    split
    · rfl
    · rw [Nat.shiftRight_eq_div_pow, ih _ (by omega), product _ _ _ pos, Nat.and_one_is_mod]
      split <;> simp only [product _ _ _ pos, square, Nat.reducePow]

def step (p m x : U256) : U256 :=
  let u := mix p m x
  let r := power p 1 u ((p >>> 2) + 1).toNat
  if decide (r &&& 1 = 0) != decide (mulmod r r p = u) then p - r else r

theorem step_eq (p m x : U256) (hp : Field p.toNat) :
    (step p m x).toNat = forward p.toNat m.toNat x.toNat := by
  have size := hp.size
  have pos : 0 < p.toNat := by omega
  have exp : ((p >>> 2) + 1).toNat = p.toNat / 4 + 1 := by
    rw [BitVec.toNat_add, BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
    change (p.toNat / 4 + 1) % 2^256 = _
    exact Nat.mod_eq_of_lt (by omega)
  let u := mix p m x
  let r := power p 1 u ((p >>> 2) + 1).toNat
  have eq : r.toNat = root p.toNat u.toNat := by
    unfold r root
    rw [power_eq _ _ _ _ pos, exp]
    rfl
  have le : r ≤ p := by
    change r.toNat ≤ p.toNat
    rw [eq, root, powLoop_eq _ _ _ _ (by omega)]
    exact Nat.le_of_lt (Nat.mod_lt _ pos)
  have even := lowBit r
  have residue : (mulmod r r p = u) ↔ square p.toNat r.toNat = u.toNat := by
    rw [BitVec.toNat_eq, product _ _ _ pos, square]
  unfold forward
  rw [← mix_eq]
  change (if decide (r &&& 1 = 0) != decide (mulmod r r p = u) then p - r else r).toNat =
    selectRoot p.toNat u.toNat (root p.toNat u.toNat)
  rw [← eq, selectRoot]
  simp only [even, residue]
  split <;> simp only [BitVec.toNat_sub_of_le le]

def evaluate (p m : U256) : Nat → U256 → U256
  | 0, x => x
  | n+1, x => evaluate p m n (step p m x)

theorem evaluate_eq (p m x : U256) (n : Nat) (hp : Field p.toNat) :
    (evaluate p m n x).toNat = rounds (forward p.toNat m.toNat) n x.toNat := by
  induction n generalizing x with
  | zero => rfl
  | succ n ih => rw [evaluate, ih, step_eq _ _ _ hp, round_succ]

theorem exact_result (p s n y : U256) (hp : Field p.toNat) :
    verify p s n y = true ↔ valid p.toNat s.toNat n.toNat ∧
      y = evaluate p (makeMask p) n.toNat (s % p) := by
  have pos : 0 < p.toNat := by have := hp.size; omega
  rw [verify_eq, api_exact hp, BitVec.toNat_eq (x := y), evaluate_eq _ _ _ _ hp,
      makeMask_eq p pos, BitVec.toNat_umod, compute]


-- The TypeScript path uses an unbounded addition before the shift and
-- selects the fixed addition chain only for the example field.
def bigintStep (p x : Nat) :=
  let u := permute p (mask p) x
  let r := if p = examplePrime then chain (squareAndMultiply p) u
           else powLoop p 1 u ((p + 1) >>> 2)
  selectRoot p u r

theorem bigint_eq (p x : Nat) (hp : Field p) (hx : Canon p x) :
    bigintStep p x = forward p (mask p) x := by
  unfold bigintStep forward
  simp only
  split
  · subst p
    rw [example_chain (xor_walk _ hx).1.2]
  · rw [Nat.shiftRight_eq_div_pow, root, show (p + 1) / 2^2 = p / 4 + 1 by have := hp.shape; omega]

theorem alignment (p s n : U256) (hp : Field p.toNat) (ok : valid p.toNat s.toNat n.toNat) :
    (evaluate p (makeMask p) n.toNat (s % p)).toNat =
      rounds (bigintStep p.toNat) n.toNat (s.toNat % p.toNat) := by
  have pos : 0 < p.toNat := by have := hp.size; omega
  have hx : Canon p.toNat (s.toNat % p.toNat) :=
    ⟨Nat.pos_of_ne_zero ok.2.2.2.2.2.2.2, Nat.mod_lt _ pos⟩
  rw [evaluate_eq _ _ _ _ hp, makeMask_eq p pos, BitVec.toNat_umod]
  generalize n.toNat = k
  induction k with
  | zero => rfl
  | succ k ih =>
    simp only [rounds, ← ih]
    rw [bigint_eq _ _ hp (compute_correct hp _ k hx).1]

#print axioms exact_result
#print axioms alignment

end Sloth.Word
