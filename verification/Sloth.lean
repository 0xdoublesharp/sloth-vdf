import Std

/-! Arithmetic shared by SlothVDF.sol and src/index.ts. No external libraries. -/
namespace Sloth

def Canon (p x : Nat) : Prop := 0 < x ∧ x < p

-- Primality in Euclid's lemma form. The API checks size and shape only.
structure Field (p : Nat) : Prop where
  size : 3 < p
  shape : p % 4 = 3
  prime : ∀ a b, a * b % p = 0 → a % p = 0 ∨ b % p = 0

variable {p a b x : Nat}

private def elems (p : Nat) := List.range' 1 (p - 1)

private theorem mem_elems : x ∈ elems p ↔ Canon p x := by
  simp only [elems, List.mem_range', Nat.one_mul, Canon]
  constructor
  · rintro ⟨i, hi, rfl⟩
    omega
  · intro h
    exact ⟨x - 1, by omega, by omega⟩

-- An injection into the same finite interval hits every value.
private theorem perm_of_inj (f : Nat → Nat)
    (closed : ∀ x, Canon p x → Canon p (f x))
    (inj : ∀ x y, Canon p x → Canon p y → f x = f y → x = y) :
    ((elems p).map f).Perm (elems p) := by
  have nd : (elems p).Nodup := List.nodup_range' 1
  have sub : (elems p).map f ⊆ elems p := by
    intro v hv
    obtain ⟨u, hu, rfl⟩ := List.mem_map.mp hv
    exact mem_elems.mpr (closed u (mem_elems.mp hu))
  have distinct : ((elems p).map f).Nodup := by
    apply List.pairwise_map.mpr
    exact List.Pairwise.imp_of_mem (fun ha hb h eq =>
      h (inj _ _ (mem_elems.mp ha) (mem_elems.mp hb) eq)) nd
  apply (List.perm_ext_iff_of_nodup distinct nd).mpr
  intro v
  refine ⟨fun h => sub h, fun hv => ?_⟩
  apply Classical.byContradiction
  intro missing
  have bound := (List.nodup_cons.mpr ⟨missing, distinct⟩).length_le_of_subset
    (List.cons_subset.mpr ⟨hv, sub⟩)
  simp at bound
  omega

theorem onto_of_inj (f : Nat → Nat)
    (closed : ∀ u, Canon p u → Canon p (f u))
    (inj : ∀ u v, Canon p u → Canon p v → f u = f v → u = v) (hx : Canon p x) :
    ∃ i, Canon p i ∧ f i = x := by
  have perm := perm_of_inj f closed inj
  obtain ⟨i, hi, eq⟩ := List.mem_map.mp (perm.mem_iff.mpr (mem_elems.mpr hx))
  exact ⟨i, mem_elems.mp hi, eq⟩

private theorem diff_zero (h : a % p = b % p) : (a - b) % p = 0 := by
  have eq : a - b = p * (a / p) - p * (b / p) := by
    have := Nat.mod_add_div a p
    have := Nat.mod_add_div b p
    omega
  rw [eq, ← Nat.mul_sub, Nat.mul_mod_right]

private theorem cancel (hp : Field p) (hx : x % p ≠ 0)
    (h : x * a % p = x * b % p) : a % p = b % p := by
  suffices aux : ∀ u v, u < p → x * u % p = x * v % p → u ≤ v by
    have pos : 0 < p := by have := hp.size; omega
    exact Nat.le_antisymm (aux _ _ (Nat.mod_lt _ pos) (by simpa using h))
      (aux _ _ (Nat.mod_lt _ pos) (by simpa using h.symm))
  intro u v hu huv
  have d := diff_zero huv
  rw [← Nat.mul_sub] at d
  have z := (hp.prime _ _ d).resolve_left hx
  rwa [Nat.mod_eq_of_lt (show u - v < p by omega), Nat.sub_eq_zero_iff_le] at z

private theorem map_prod (xs : List Nat) (x p : Nat) :
    (xs.map (fun y => x * y % p)).prod % p = x ^ xs.length * xs.prod % p := by
  induction xs with
  | nil => simp
  | cons y ys ih =>
    simp only [List.map_cons, List.prod_cons, List.length_cons, Nat.pow_succ]
    rw [Nat.mod_mul_mod, ← Nat.mul_mod_mod, ih, Nat.mul_mod_mod]
    congr 1
    ac_rfl

theorem fermat (hp : Field p) (hx : Canon p x) : x ^ (p - 1) % p = 1 := by
  have size := hp.size
  have nz : ∀ y, Canon p y → y % p ≠ 0 := fun y hy => by
    rw [Nat.mod_eq_of_lt hy.2]
    exact Nat.ne_of_gt hy.1
  have perm := perm_of_inj (p := p) (fun y => x * y % p)
    (fun y hy => ⟨Nat.pos_of_ne_zero (fun h =>
      nz y hy ((hp.prime _ _ h).resolve_left (nz x hx))), Nat.mod_lt _ (by omega)⟩)
    (fun u v hu hv h => by
      simpa only [Nat.mod_eq_of_lt hu.2, Nat.mod_eq_of_lt hv.2] using cancel hp (nz x hx) h)
  have nonzero : ∀ xs : List Nat, (∀ y ∈ xs, Canon p y) → xs.prod % p ≠ 0 := by
    intro xs
    induction xs with
    | nil => simp [Nat.mod_eq_of_lt (show 1 < p by omega)]
    | cons y ys ih =>
      intro all h
      exact ih (fun z hz => all z (by simp [hz]))
        ((hp.prime y ys.prod h).resolve_left (nz y (all y (by simp))))
  have h := map_prod (elems p) x p
  rw [perm.prod_nat, Nat.mul_comm, show (elems p).length = p - 1 from List.length_range'] at h
  have eq := cancel (a := x ^ (p - 1)) (b := 1) hp
    (nonzero (elems p) (fun _ => mem_elems.mp)) (by simpa using h.symm)
  rwa [Nat.mod_eq_of_lt (show 1 < p by omega)] at eq

def square (p x : Nat) := x * x % p

private theorem square_eq (hp : Field p) (ha : a < p) (hb : b < p)
    (h : square p a = square p b) : a = b ∨ a + b = p := by
  suffices aux : ∀ u v, v ≤ u → u < p → square p u = square p v → u = v ∨ u + v = p by
    rcases Nat.le_total b a with le | le
    · exact aux a b le ha h
    · have := aux b a le hb h.symm
      omega
  intro u v le lt eq
  have d := diff_zero eq
  have mul : u * u - v * v = (u + v) * (u - v) := by
    rw [Nat.mul_sub, Nat.add_mul, Nat.add_mul, Nat.mul_comm v u]
    omega
  rw [mul] at d
  rcases hp.prime _ _ d with sum | diff
  · by_cases small : u + v < p
    · rw [Nat.mod_eq_of_lt small] at sum
      omega
    rw [Nat.mod_eq_sub_mod (by omega), Nat.mod_eq_of_lt (by omega)] at sum
    omega
  · rw [Nat.mod_eq_of_lt (by omega)] at diff
    omega

private theorem neg_square (hx : x < p) : square p (p - x) = square p x := by
  unfold square
  apply Nat.mod_eq_mod_iff.mpr
  refine ⟨x + x, p, ?_⟩
  have eq := Nat.sub_add_cancel (Nat.le_of_lt hx)
  conv => rhs; arg 2; rw [← eq]
  conv => lhs; arg 2; arg 2; rw [← eq]
  simp only [Nat.add_mul, Nat.mul_add, Nat.mul_comm x (p - x)]
  ac_rfl

-- The loop accumulator and the two public implementations' common exponent.
def powLoop (p acc base e : Nat) : Nat :=
  if e = 0 then acc else
    powLoop p (if e % 2 = 1 then acc * base % p else acc) (square p base) (e / 2)
termination_by e
decreasing_by omega

theorem powLoop_eq (p acc base e : Nat) (h : acc < p) :
    powLoop p acc base e = acc * base ^ e % p := by
  induction e using Nat.strongRecOn generalizing acc base with
  | ind e ih =>
    rw [powLoop]
    split
    · subst e
      simp [Nat.mod_eq_of_lt h]
    · rw [ih (e / 2) (by omega) _ _ (by split; exact Nat.mod_lt _ (by omega); exact h)]
      unfold square
      rw [← Nat.mul_mod_mod, ← Nat.pow_mod, Nat.mul_mod_mod, ← Nat.pow_two, ← Nat.pow_mul]
      split
      · rw [Nat.mod_mul_mod, Nat.mul_assoc, ← Nat.pow_succ', show (2 * (e / 2)).succ = e by omega]
      · rw [show 2 * (e / 2) = e by omega]

-- Solidity starts at 1 % m, including when m = 1 or e = 0.
theorem bexmod (base e m : Nat) (pos : 0 < m) :
    powLoop m (1 % m) base e = base^e % m := by
  rw [powLoop_eq _ _ _ _ (Nat.mod_lt _ pos), Nat.mod_mul_mod, Nat.one_mul]

def root (p x : Nat) := powLoop p 1 x (p / 4 + 1)

theorem exponent (hp : Field p) (bound : p < 2^256) :
    (p >>> 2) + 1 = (p + 1) / 4 ∧ p / 4 + 1 ≤ 2^254 := by
  rw [Nat.shiftRight_eq_div_pow]
  have := hp.shape
  omega

theorem root_rule (hp : Field p) (hx : Canon p x) :
    Canon p (root p x) ∧
    (square p (root p x) = x ∨ square p (root p x) + x = p) := by
  have size := hp.size
  have shape := hp.shape
  have r : root p x = x ^ (p / 4 + 1) % p := by
    rw [root, powLoop_eq _ _ _ _ (by omega), Nat.one_mul]
  have lt : root p x < p := r ▸ Nat.mod_lt _ (by omega)
  have pos : 0 < root p x := by
    apply Nat.pos_of_ne_zero
    rw [r]
    intro z
    have h := fermat hp hx
    rw [show p - 1 = (p / 4 + 1) + (p - 1 - (p / 4 + 1)) by omega, Nat.pow_add,
        Nat.mul_mod, z] at h
    simp at h
  refine ⟨⟨pos,lt⟩, square_eq hp (Nat.mod_lt _ (by omega)) hx.2 ?_⟩
  unfold square
  rw [r]
  simp only [Nat.mul_mod_mod, Nat.mod_mul_mod, ← Nat.pow_add]
  rw [show p / 4 + 1 + (p / 4 + 1) + (p / 4 + 1 + (p / 4 + 1)) = p - 1 + 2 by omega,
      Nat.pow_add, ← Nat.mod_mul_mod, fermat hp hx, Nat.one_mul, Nat.pow_two]

def permute (p mask x : Nat) :=
  let flipped := x ^^^ mask
  if flipped = 0 ∨ p ≤ flipped then x else flipped

theorem xor_walk (mask : Nat) (hx : Canon p x) :
    Canon p (permute p mask x) ∧ permute p mask (permute p mask x) = x := by
  unfold Canon at hx
  unfold permute Canon
  dsimp
  split
  · simp [hx.1, hx.2]
  · simp only [Nat.xor_assoc, Nat.xor_self, Nat.xor_zero]
    split <;> omega

def selectRoot (p x r : Nat) :=
  if decide (r % 2 = 0) != decide (square p r = x) then p - r else r

def signedSquare (p y : Nat) :=
  if y % 2 = 0 then square p y else p - square p y

theorem sign_rule (hp : Field p) (hx : Canon p x) :
    let y := selectRoot p x (root p x)
    Canon p y ∧ signedSquare p y = x := by
  obtain ⟨⟨pos, lt⟩, choices⟩ := root_rule hp hx
  have shape := hp.shape
  unfold selectRoot signedSquare Canon
  dsimp
  by_cases residue : square p (root p x) = x <;>
    by_cases even : root p x % 2 = 0 <;>
    simp [residue, even, neg_square lt] <;> (try split) <;> omega

def forward (p mask x : Nat) :=
  let u := permute p mask x
  selectRoot p u (root p u)

def backward (p mask y : Nat) := permute p mask (signedSquare p y)

theorem round_trip (hp : Field p) (mask : Nat) (hx : Canon p x) :
    Canon p (forward p mask x) ∧ backward p mask (forward p mask x) = x := by
  obtain ⟨valid, inv⟩ := xor_walk mask hx
  obtain ⟨out, decode⟩ := sign_rule hp valid
  exact ⟨out, (congrArg (permute p mask) decode).trans inv⟩

def rounds (f : Nat → Nat) : Nat → Nat → Nat
  | 0, v => v
  | n+1, v => f (rounds f n v)

theorem round_succ (f : Nat → Nat) (n v : Nat) :
    rounds f (n+1) v = rounds f n (f v) := by
  induction n with
  | zero => rfl
  | succ n ih => exact congrArg f ih

theorem compute_correct (hp : Field p) (mask n : Nat) (hx : Canon p x) :
    Canon p (rounds (forward p mask) n x) ∧
    rounds (backward p mask) n (rounds (forward p mask) n x) = x := by
  induction n with
  | zero => exact ⟨hx, rfl⟩
  | succ n ih =>
    obtain ⟨valid, inv⟩ := round_trip hp mask ih.1
    refine ⟨valid, ?_⟩
    rw [round_succ, rounds, inv, ih.2]

-- The left inverse makes compute injective. Finiteness then gives the right
-- inverse too, ruling out extra canonical proofs for the same reduced seed.
theorem verify_exact (hp : Field p) (mask n y : Nat) (hx : Canon p x) :
    (Canon p y ∧ rounds (backward p mask) n y = x) ↔
    y = rounds (forward p mask) n x := by
  have inv := fun {v : Nat} => compute_correct (x := v) hp mask n
  constructor
  · rintro ⟨hy, eq⟩
    obtain ⟨z, hz, rfl⟩ := onto_of_inj (rounds (forward p mask) n)
      (fun _ h => (inv h).1)
      (fun u v hu hv h => (inv hu).2.symm.trans
        ((congrArg (rounds (backward p mask) n) h).trans (inv hv).2)) hy
    rw [(inv hz).2] at eq
    rw [eq]
  · rintro rfl
    exact inv hx

/- TypeScript's optimized path. Interpret the same program both on residues
   and on exponents, then show that evaluation commutes with each step. -/
def examplePrime : Nat := 2^256 - 189

def chain (step : Nat → Nat → Nat → Nat) (v : Nat) :=
  let m2 := step v 1 v
  let m3 := step m2 1 v
  let m4 := step m3 1 v
  let m7 := step m4 3 m3
  let m14 := step m7 7 m7
  let m28 := step m14 14 m14
  let m31 := step m28 3 m3
  let m62 := step m31 31 m31
  let m124 := step m62 62 m62
  let m248 := step m124 124 m124
  step (step m248 5 v) 1 m4

def combine (a bits b : Nat) := a * 2^bits + b

def squareAndMultiply (p v bits factor : Nat) :=
  rounds (square p) bits v * factor % p

private theorem squares (p x a bits : Nat) :
    rounds (square p) bits (x^a % p) = x^(a * 2^bits) % p := by
  induction bits with
  | zero => simp [rounds]
  | succ n ih =>
    rw [rounds, ih, square, Nat.mod_mul_mod, Nat.mul_mod_mod, ← Nat.pow_add,
        Nat.pow_succ, ← Nat.mul_assoc, Nat.mul_two]

private theorem chain_step (p x a bits b : Nat) :
    squareAndMultiply p (x^a % p) bits (x^b % p) = x^(combine a bits b) % p := by
  rw [squareAndMultiply, squares, Nat.mod_mul_mod, Nat.mul_mod_mod, ← Nat.pow_add, combine]

theorem example_chain (hx : x < examplePrime) :
    chain (squareAndMultiply examplePrime) x = root examplePrime x := by
  have e : chain combine 1 = examplePrime / 4 + 1 := by decide
  have base : x^1 % examplePrime = x := by rw [Nat.pow_one, Nat.mod_eq_of_lt hx]
  rw [root, powLoop_eq _ _ _ _ (by decide), Nat.one_mul, ← e]
  conv => lhs; arg 2; rw [← base]
  simp only [chain, chain_step]

/- The guard is shared between the two entry points. A natural number above
   the uint256 limit represents an out-of-range bigint argument. -/
def limit : Nat := 2^256

def mask (p : Nat) := 2 ^ ((p.log2 + 1) / 2) - 1

def bitCount (n : Nat) : Nat :=
  if n = 0 then 0 else bitCount (n / 2) + 1
termination_by n
decreasing_by omega

theorem bit_count (h : 0 < p) : bitCount p = p.log2 + 1 := by
  induction p using Nat.strongRecOn with
  | ind p ih =>
    rw [bitCount, ite_eq_right (by omega), Nat.log2_def]
    split
    · rw [ih (p / 2) (by omega) (by omega)]
    · have : p / 2 = 0 := by omega
      rw [this, bitCount, ite_eq_left rfl]

theorem solidity_mask (h : 0 < p) (bound : p < limit) :
    (if p >>> 255 ≠ 0 then 2^128 - 1 else 2^(bitCount p / 2) - 1) = mask p := by
  rw [Nat.shiftRight_eq_div_pow, bit_count h, mask]
  split
  · have bits : p.log2 = 255 := (Nat.log2_eq_iff (by omega)).mpr ⟨by omega, bound⟩
    rw [bits]
  · rfl

def valid (p seed n : Nat) : Prop :=
  3 < p ∧ p < limit ∧ p % 4 = 3 ∧ 0 < n ∧ n < limit ∧
  0 < seed ∧ seed < limit ∧ seed % p ≠ 0

instance (p seed n : Nat) : Decidable (valid p seed n) := by
  unfold valid
  infer_instance

def compute (p seed n : Nat) := rounds (forward p (mask p)) n (seed % p)

def accepts (p seed n y : Nat) : Prop :=
  valid p seed n ∧ Canon p y ∧ rounds (backward p (mask p)) n y = seed % p

instance (p seed n y : Nat) : Decidable (accepts p seed n y) := by
  unfold accepts Canon
  infer_instance

theorem api_exact (hp : Field p) (seed n y : Nat) :
    accepts p seed n y ↔ valid p seed n ∧ y = compute p seed n := by
  apply and_congr_right
  intro ok
  have nz := ok.2.2.2.2.2.2.2
  exact verify_exact hp (mask p) n y
    ⟨Nat.pos_of_ne_zero nz, Nat.mod_lt _ (by have := hp.size; omega)⟩

theorem seed_binding (hp : Field p) {s t n : Nat} (ok : valid p s n) :
    accepts p t n (compute p s n) ↔ valid p t n ∧ t % p = s % p := by
  obtain ⟨_, canonical, eq⟩ := (api_exact hp s n _).mpr ⟨ok, rfl⟩
  simp only [accepts, canonical, eq, true_and, eq_comm (a := s % p)]

def deriveSeed (digest : Nat) := 1 + digest % (examplePrime - 1)

theorem draw_exact (hp : Field examplePrime) (digest n y : Nat) (lo : 1 ≤ n) (hi : n ≤ 10000) :
    accepts examplePrime (deriveSeed digest) n y ↔ y = compute examplePrime (deriveSeed digest) n := by
  have lt := Nat.mod_lt digest (show 0 < examplePrime - 1 by decide)
  have canon : Canon examplePrime (deriveSeed digest) := by
    unfold Canon deriveSeed
    omega
  have bound : examplePrime < limit := by decide
  have ok : valid examplePrime (deriveSeed digest) n :=
    ⟨hp.size, bound, hp.shape, lo, Nat.lt_of_le_of_lt hi (by decide), canon.1,
      Nat.lt_trans canon.2 bound, by rw [Nat.mod_eq_of_lt canon.2]; exact Nat.ne_of_gt canon.1⟩
  rw [api_exact hp, and_iff_right ok]

end Sloth
