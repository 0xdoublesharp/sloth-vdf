import Sloth

/-! A Lucas primality certificate for RandomVDFv2's fixed modulus. -/
namespace Sloth

private def Prime (p : Nat) : Prop :=
  1 < p ∧ ∀ a b, a * b % p = 0 → a % p = 0 ∨ b % p = 0

variable {p g m d : Nat}

-- Every nontrivial divisor of a factored number contains a listed prime.
private theorem factor (qs : List Nat) (primes : ∀ q ∈ qs, Prime q)
    (big : 1 < d) (dvd : d ∣ qs.prod) : ∃ q ∈ qs, q ∣ d := by
  induction qs generalizing d with
  | nil =>
    have := Nat.le_of_dvd (by decide : 0 < 1) dvd
    omega
  | cons q qs ih =>
    have hq := primes q (by simp)
    obtain ⟨k, hk⟩ := dvd
    rw [List.prod_cons] at hk
    rcases hq.2 d k (by rw [← hk, Nat.mul_mod_right]) with h | h
    · exact ⟨q, by simp, Nat.dvd_of_mod_eq_zero h⟩
    obtain ⟨r, rfl⟩ := Nat.dvd_of_mod_eq_zero h
    rw [Nat.mul_left_comm d] at hk
    have div : d ∣ qs.prod := ⟨r, Nat.eq_of_mul_eq_mul_left (by have := hq.1; omega) hk⟩
    obtain ⟨a, ha, hd⟩ := ih (fun z hz => primes z (by simp [hz])) big div
    exact ⟨a, by simp [ha], hd⟩

private theorem multiple (h : g^d % p = 1) (k : Nat) (hp : 1 < p) :
    g^(d*k) % p = 1 := by
  rw [Nat.pow_mul, Nat.pow_mod, h, Nat.one_pow, Nat.mod_eq_of_lt hp]

-- The smallest positive exponent returning 1 divides every such exponent.
private theorem period (hp : 1 < p) (pos : 0 < m) (h : g^m % p = 1) :
    ∃ r, 0 < r ∧ g^r % p = 1 ∧ ∀ n, g^n % p = 1 → r ∣ n := by
  induction m using Nat.strongRecOn with
  | ind m ih =>
    by_cases small : ∃ r, 0 < r ∧ r < m ∧ g^r % p = 1
    · obtain ⟨r, hr, lt, eq⟩ := small
      exact ih r lt hr eq
    refine ⟨m, pos, h, fun n hn => Nat.dvd_of_mod_eq_zero ?_⟩
    apply Classical.byContradiction
    intro nz
    refine small ⟨n % m, Nat.pos_of_ne_zero nz, Nat.mod_lt n pos, ?_⟩
    have eq := Nat.div_add_mod n m
    conv at hn => lhs; arg 1; arg 2; rw [← eq]
    rw [Nat.pow_add, ← Nat.mod_mul_mod, multiple h _ hp, Nat.one_mul] at hn
    exact hn

private theorem fullOrder (hp : 1 < p) (qs : List Nat) (fac : qs.prod = p - 1)
    (primes : ∀ q ∈ qs, Prime q) (h : g^(p-1) % p = 1)
    (test : ∀ q ∈ qs, g^((p-1)/q) % p ≠ 1) :
    ∀ n, g^n % p = 1 → p - 1 ∣ n := by
  obtain ⟨r, pos, hr, divides⟩ := period hp (by omega : 0 < p - 1) h
  obtain ⟨k, eq⟩ := divides _ h
  suffices k = 1 by
    rw [this, Nat.mul_one] at eq
    rwa [eq]
  have nz : k ≠ 0 := by intro z; rw [z, Nat.mul_zero] at eq; omega
  apply Classical.byContradiction
  intro ne
  have dvd : k ∣ qs.prod := by rw [fac, eq]; exact Nat.dvd_mul_left _ _
  obtain ⟨q, hq, t, ht⟩ := factor qs primes (by omega) dvd
  apply test q hq
  rw [eq, ht, Nat.mul_left_comm, Nat.mul_div_cancel_left _ (by have := (primes q hq).1; omega)]
  exact multiple hr t hp

-- A generator of order p-1 enumerates all nonzero residues. Each therefore
-- has a multiplicative inverse, so their product cannot be zero.
private theorem generator (hp : 1 < p) (h : g^(p-1) % p = 1)
    (order : ∀ n, g^n % p = 1 → p - 1 ∣ n) : Prime p := by
  have inverse : ∀ i, Canon p i → (g^i % p) * g^(p-1-i) % p = 1 := by
    intro i hi
    rw [Nat.mod_mul_mod, ← Nat.pow_add, Nat.add_sub_of_le (by have := hi.2; omega), h]
  have closed : ∀ i, Canon p i → Canon p (g^i % p) := by
    intro i hi
    refine ⟨Nat.pos_of_ne_zero ?_, Nat.mod_lt _ (by omega)⟩
    intro z
    have eq := inverse i hi
    simp [z] at eq
  have le : ∀ i j, Canon p i → Canon p j → g^i % p = g^j % p → j ≤ i := by
    intro i j hi hj eq
    unfold Canon at hi hj
    by_cases less : i < j
    · have hj' := inverse i hi
      rw [eq, Nat.mod_mul_mod, ← Nat.pow_add,
          show j + (p-1-i) = p-1 + (j-i) by omega, Nat.pow_add, ← Nat.mod_mul_mod,
          h, Nat.one_mul] at hj'
      have := Nat.le_of_dvd (by omega : 0 < j-i) (order _ hj')
      omega
    · omega
  refine ⟨hp, fun a b zero => ?_⟩
  by_cases nz : a % p = 0
  · exact Or.inl nz
  right
  have ha : Canon p (a % p) := ⟨Nat.pos_of_ne_zero nz, Nat.mod_lt _ (by omega)⟩
  obtain ⟨i, hi, eq⟩ := onto_of_inj (fun j => g^j % p) closed
    (fun u v hu hv e => Nat.le_antisymm (le v u hv hu e.symm) (le u v hu hv e)) ha
  have unit := inverse i hi
  rw [eq, Nat.mod_mul_mod] at unit
  rw [← Nat.one_mul b, ← unit, Nat.mod_mul_mod, Nat.mul_right_comm,
      ← Nat.mod_mul_mod, zero, Nat.zero_mul, Nat.zero_mod]

private theorem lucas (p g : Nat) (qs : List Nat) (hp : 1 < p) (fac : qs.prod = p - 1)
    (primes : ∀ q ∈ qs, Prime q)
    (h : powLoop p 1 g (p-1) = 1)
    (test : qs.all (fun q => powLoop p 1 g ((p-1)/q) != 1) = true) : Prime p := by
  rw [powLoop_eq _ _ _ _ hp, Nat.one_mul] at h
  apply generator hp h (fullOrder hp qs fac primes h ?_)
  intro q hq
  have eq := List.all_eq_true.mp test q hq
  simpa [powLoop_eq _ _ _ _ hp] using eq

-- Each row gives the modulus, a generator, and all prime factors of p-1
-- with multiplicity. Every factor must have been certified by an earlier row.
private abbrev Row := Nat × Nat × List Nat

private def check (target : Nat) (known : List Nat) : List Row → Bool
  | [] => known.contains target
  | (n, a, qs) :: rows =>
    decide (1 < n) && qs.prod == n-1 && qs.all known.contains &&
    powLoop n 1 a (n-1) == 1 && qs.all (fun q => powLoop n 1 a ((n-1)/q) != 1) &&
    check target (n :: known) rows

private theorem sound (target : Nat) (known : List Nat) (rows : List Row)
    (prev : ∀ q ∈ known, Prime q) (ok : check target known rows = true) : Prime target := by
  induction rows generalizing known with
  | nil => exact prev target (by simpa [check] using ok)
  | cons row rows ih =>
    obtain ⟨n, a, qs⟩ := row
    simp only [check, Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at ok
    obtain ⟨⟨⟨⟨⟨gt, prod⟩, factors⟩, pow⟩, tests⟩, rest⟩ := ok
    apply ih (n :: known) _ rest
    intro q hq
    rcases List.mem_cons.mp hq with rfl | old
    · exact lucas q a qs gt prod
        (fun f hf => prev f (by simpa using List.all_eq_true.mp factors f hf)) pow tests
    · exact prev q old

private def certificate : List Row := [
  (2, 1, []),
  (3, 2, [2]),
  (5, 2, [2,2]),
  (7, 3, [2,3]),
  (11, 2, [2,5]),
  (13, 2, [2,2,3]),
  (17, 3, [2,2,2,2]),
  (23, 5, [2,11]),
  (29, 2, [2,2,7]),
  (31, 3, [2,3,5]),
  (37, 2, [2,2,3,3]),
  (41, 6, [2,2,2,5]),
  (43, 3, [2,3,7]),
  (47, 5, [2,23]),
  (59, 2, [2,29]),
  (73, 5, [2,2,2,3,3]),
  (83, 2, [2,41]),
  (173, 2, [2,2,43]),
  (193, 5, [2,2,2,2,2,2,3]),
  (241, 7, [2,2,2,2,3,5]),
  (293, 2, [2,2,73]),
  (587, 2, [2,293]),
  (1223, 5, [2,13,47]),
  (1297, 10, [2,2,2,2,3,3,3,3]),
  (2221, 2, [2,2,3,5,37]),
  (3659, 2, [2,31,59]),
  (3761, 3, [2,2,2,2,5,47]),
  (36151, 3, [2,3,5,5,241]),
  (87881, 3, [2,2,2,5,13,13,13]),
  (222587, 2, [2,7,13,1223]),
  (371951, 13, [2,5,5,43,173]),
  (526583, 5, [2,7,29,1297]),
  (702529, 23, [2,2,2,2,2,2,3,3659]),
  (973591, 13, [2,3,5,17,23,83]),
  (1521613, 2, [2,2,3,3,3,73,193]),
  (4463413, 2, [2,2,3,371951]),
  (10262543633, 3, [2,2,2,2,11,83,702529]),
  (246301047193, 5, [2,2,2,3,10262543633]),
  (1219974856409, 6, [2,2,2,7,11,3761,526583]),
  (68964293214041, 12, [2,2,2,5,7,246301047193]),
  (23236691026952546459, 2, [2,7,41,587,68964293214041]),
  (14220365526706201077871, 6, [2,3,3,5,23,2221,87881,36151,973591]),
  (440208639276132997491800604758226661590679912188273141493, 2,
    [2,2,3,7,13,1219974856409,14220365526706201077871,23236691026952546459]),
  (examplePrime, 2, [2,3,29,222587,1521613,4463413,
    440208639276132997491800604758226661590679912188273141493])
]

set_option maxRecDepth 8192 in
set_option maxHeartbeats 4000000 in
theorem example_field : Field examplePrime := by
  have prime := sound examplePrime [] certificate (by simp) (by decide +kernel)
  exact ⟨by decide, by decide, prime.2⟩

theorem example_exact (digest n y : Nat) (lo : 1 ≤ n) (hi : n ≤ 10000) :
    accepts examplePrime (deriveSeed digest) n y ↔
      y = compute examplePrime (deriveSeed digest) n :=
  draw_exact example_field digest n y lo hi


end Sloth
