import Sloth

open Sloth

-- Emit one row per input. A zero result denotes a rejected computation.
-- The remaining columns pair candidate proofs with the model's verdict.
private def emit (p seed n : Nat) : IO Unit := do
  let y := if valid p seed n then compute p seed n else 0
  let mut line := s!"{p} {seed} {n} {y}"
  for candidate in [y, p - y, 0, p, 1].eraseDups do
    let accepted := decide (accepts p seed n candidate)
    line := line ++ s!" {candidate} {accepted}"
  IO.println line

def main : IO Unit := do
  for p in [7, 11, 19] do
    for seed in [1:p] do
      for n in [1, 3] do
        emit p seed n
  for seed in [1, 2, 123456789, 2^128 - 1, examplePrime - 1, limit - 1] do
    for n in [1, 4] do
      emit examplePrime seed n
  for (p, seed, n) in [(11, 13, 4), (0, 1, 1), (3, 1, 1), (5, 1, 1),
                        (11, 0, 1), (11, 11, 1), (11, 1, 0)] do
    emit p seed n
