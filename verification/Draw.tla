----------------------------- MODULE Draw -----------------------------
EXTENDS Naturals

\* One successfully deployed RandomVDFv2. Block height is relative to
\* deployment. The constructor fixes the target, commitment and round count.
\* Seed and proof values are abstract nonzero field elements. Expected is
\* the unique result for these rounds, as characterized by Sloth.example_exact.
CONSTANTS Seeds, Expected
VARIABLES height, seed, proof, lockedAt
vars == <<height, seed, proof, lockedAt>>

Target == 1
Deadline == Target + 256
Window == Target < height /\ height <= Deadline
Expired == seed = 0 /\ height > Deadline
Proven == proof # 0

Init == height = 0 /\ seed = 0 /\ proof = 0 /\ lockedAt = 0

Advance == /\ height' = height + 1
           /\ UNCHANGED <<seed, proof, lockedAt>>

\* A successful call needs a nonzero target block hash. Abstract the
\* derived digest by allowing every seed. Missing entropy, unsuccessful
\* calls and inactivity leave storage unchanged (stuttering in Spec).
Finalize(hasHash) ==
            /\ seed = 0 /\ Window /\ hasHash
            /\ seed' \in Seeds
            /\ lockedAt' = height
            /\ UNCHANGED <<height, proof>>

Submit(y) == /\ ~Proven /\ seed # 0 /\ y = Expected[seed]
             /\ proof' = y
             /\ UNCHANGED <<height, seed, lockedAt>>

Prove == \E y \in Seeds : Submit(y)
Next == Advance \/ Finalize(TRUE) \/ Prove
Spec == Init /\ [][Next]_vars

Consistent ==
  /\ height \in Nat
  /\ IF seed = 0 THEN lockedAt = 0 /\ proof = 0
        ELSE /\ seed \in Seeds
             /\ lockedAt \in Nat /\ Target < lockedAt
             /\ lockedAt <= Deadline /\ lockedAt <= height
             /\ proof = 0 \/ proof = Expected[seed]

Preserved ==
  /\ (seed # 0 => UNCHANGED <<seed, lockedAt>>)
  /\ (Proven => UNCHANGED proof)
  /\ (Expired => Expired' /\ UNCHANGED <<seed, proof>>)
  /\ (seed' # seed => seed = 0 /\ Window /\ seed' \in Seeds)
  /\ (proof' # proof => ~Proven /\ seed # 0 /\ proof' = Expected[seed])

Finality == [][Preserved]_vars

=============================================================================
