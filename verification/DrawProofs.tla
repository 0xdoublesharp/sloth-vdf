-------------------------- MODULE DrawProofs --------------------------
EXTENDS Draw, TLAPS

ASSUME FieldValues == Seeds # {} /\ 0 \notin Seeds /\ Expected \in [Seeds -> Seeds]

THEOREM Initial == Init => Consistent
  BY SMT DEF Init, Consistent, Target, Deadline

THEOREM Inductive == Consistent /\ [Next]_vars => Consistent'
  BY FieldValues, SMT DEF Consistent, Next, Advance, Finalize, Prove,
     Submit, Proven, Window, Target, Deadline, vars

THEOREM Safe == Spec => []Consistent
  BY Initial, Inductive, PTL DEF Spec

THEOREM Step == Consistent /\ [Next]_vars => [Preserved]_vars
  BY SMT DEF Consistent, Next, Advance, Finalize, Prove, Submit, Proven,
     Window, Expired, Preserved, Target, Deadline, vars

THEOREM Immutable == Spec => Finality
  BY Safe, Step, PTL DEF Spec, Finality

THEOREM CanFinalize ==
  \A available \in BOOLEAN :
    (ENABLED Finalize(available)) <=> (seed = 0 /\ Window /\ available)
  BY FieldValues, ExpandENABLED, SMT DEF Finalize

THEOREM ExactSubmission ==
  \A y : (ENABLED Submit(y)) <=> (~Proven /\ seed # 0 /\ y = Expected[seed])
  BY ExpandENABLED, SMT DEF Submit

Pending == seed # 0 /\ ~Proven

THEOREM CanProve == Consistent /\ Pending => ENABLED <<Prove>>_vars
  BY FieldValues, ExpandENABLED, SMT DEF Pending, Consistent, Proven, Prove, Submit, vars

THEOREM PendingStep == Pending /\ [Next]_vars => Pending' \/ Proven'
  BY SMT DEF Pending, Next, Advance, Finalize, Prove, Submit, Proven, vars

THEOREM Completion == Consistent /\ Pending /\ Prove => Proven'
  BY FieldValues, SMT DEF Consistent, Pending, Prove, Submit, Proven

THEOREM EventuallyProven ==
    Spec /\ WF_vars(Prove) => (Pending ~> Proven)
  BY Safe, CanProve, PendingStep, Completion, PTL DEF Spec
=============================================================================
