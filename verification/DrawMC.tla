---------------------------- MODULE DrawMC ----------------------------
EXTENDS Draw

\* Keep every height through the first expired block. After that point
\* further advances have no effect on the guards. Two seeds with distinct
\* results allow checking a valid proof for the wrong seed.
Values == {1, 2}
Results == [s \in Values |-> 3 - s]
Mine == height <= Deadline /\ Advance
Tick == Mine \/ Finalize(TRUE) \/ Prove \/ UNCHANGED vars
FairSpec == Init /\ [][Tick]_vars /\ WF_vars(Mine) /\ WF_vars(Prove)

\* Check availability as well as safety, so disabling a call is observable.
Availability ==
  /\ (ENABLED Finalize(TRUE)) <=> (seed = 0 /\ height \in 2..257)
  /\ ~ENABLED Finalize(FALSE)
  /\ (ENABLED Prove) <=> (seed # 0 /\ proof = 0)
  /\ \A y \in 0..3 :
       (ENABLED Submit(y)) <=> (seed # 0 /\ proof = 0 /\ y = 3 - seed)

Terminal == <>[](Expired \/ Proven)
=============================================================================
