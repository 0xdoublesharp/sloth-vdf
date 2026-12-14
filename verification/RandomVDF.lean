import Prime

/-! Successful calls of RandomVDFv2, with failed calls represented by none.
    Inputs are decoded uint256s. The block hash and the digest of the encoded
    draw data are inputs, so these lemmas make no randomness assumption. -/
namespace Sloth.Draw

structure State where
  iterations : Nat
  commitment : Nat
  target : Nat
  seed : Nat := 0
  proof : Nat := 0

def deploy (height n commitment : Nat) : Option State :=
  if n = 0 ∨ 10000 < n then none
  else if commitment = 0 then none
  else if height + 1 ≥ limit then none
  else some ⟨n, commitment, height + 1, 0, 0⟩

def finalize (d : State) (height entropy digest : Nat) : Option State :=
  if d.seed ≠ 0 then none
  else if height ≤ d.target then none
  else if d.target + 256 ≥ limit ∨ height > d.target + 256 then none
  else if entropy = 0 then none
  else some { d with seed := deriveSeed digest }

def prove (d : State) (y : Nat) : Option State :=
  if d.proof ≠ 0 then none
  else if d.seed = 0 then none
  else if accepts examplePrime d.seed d.iterations y then some { d with proof := y }
  else none

theorem deployment (height n commitment : Nat) (d : State) :
    deploy height n commitment = some d ↔
    1 ≤ n ∧ n ≤ 10000 ∧ commitment ≠ 0 ∧ height + 1 < limit ∧
    d = ⟨n, commitment, height + 1, 0, 0⟩ := by
  unfold deploy
  grind

theorem finalization (d next : State) (height entropy digest : Nat) :
    finalize d height entropy digest = some next ↔
    d.seed = 0 ∧ d.target < height ∧ height ≤ d.target + 256 ∧
    d.target + 256 < limit ∧ entropy ≠ 0 ∧ next = { d with seed := deriveSeed digest } := by
  unfold finalize
  grind

theorem settlement (d next : State) (digest y : Nat)
    (lo : 1 ≤ d.iterations) (hi : d.iterations ≤ 10000) (locked : d.seed = deriveSeed digest) :
    prove d y = some next ↔ d.proof = 0 ∧
    y = compute examplePrime d.seed d.iterations ∧ next = { d with proof := y } := by
  have nz : d.seed ≠ 0 := by rw [locked, deriveSeed]; omega
  have exactProof := example_exact digest d.iterations y lo hi
  rw [← locked] at exactProof
  unfold prove
  by_cases h : d.proof = 0
  · simp only [h, ne_eq, not_true_eq_false, nz, ↓reduceIte]
    split <;> simp_all [eq_comm]
  · simp [h]

-- End-to-end characterization from deployment through proof submission.
-- A finalized draw has no deadline for its proof.
theorem success (start n c height entropy digest y : Nat) :
    (∃ initial locked settled,
      deploy start n c = some initial ∧
      finalize initial height entropy digest = some locked ∧
      prove locked y = some settled) ↔
    1 ≤ n ∧ n ≤ 10000 ∧ c ≠ 0 ∧ start + 257 < limit ∧
    start + 1 < height ∧ height ≤ start + 257 ∧ entropy ≠ 0 ∧
    y = compute examplePrime (deriveSeed digest) n := by
  constructor
  · rintro ⟨initial, locked, settled, hd, hf, hpv⟩
    obtain ⟨lo, hi, hc, _, rfl⟩ := (deployment ..).mp hd
    obtain ⟨_, afterTarget, inTime, safe, he, rfl⟩ := (finalization ..).mp hf
    exact ⟨lo, hi, hc, safe, afterTarget, inTime, he,
      ((settlement _ _ digest y lo hi rfl).mp hpv).2.1⟩
  · rintro ⟨lo, hi, hc, safe, afterTarget, inTime, he, hy⟩
    let initial : State := ⟨n, c, start+1, 0, 0⟩
    let locked := { initial with seed := deriveSeed digest }
    refine ⟨initial, locked, { locked with proof := y }, ?_, ?_, ?_⟩
    · exact (deployment ..).mpr ⟨lo, hi, hc, by omega, rfl⟩
    · exact (finalization ..).mpr ⟨rfl, afterTarget, inTime, safe, he, rfl⟩
    · exact (settlement locked _ digest y lo hi rfl).mpr ⟨rfl, hy, rfl⟩

#print axioms success

end Sloth.Draw
