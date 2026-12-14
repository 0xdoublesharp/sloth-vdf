// Each single-site change must fail the named existing test. Ambiguous or
// obsolete source patterns are setup errors, never successful detections.
const fields = 'matches the independent definition over complete small fields';
const vector = 'preserves the example prime proof format for the documented seed';
const maximal = 'handles maximal uint256 seeds and reduces inputs modulo the prime';
const unique = 'accepts exactly one output for each seed';

export const typescript = [
  ['root-sign', '!== residue', '=== residue', fields],
  ['root-exponent', '(prime + 1n) >> 2n', 'prime >> 2n', fields],
  ['addition-chain', 'm248, 5, x', 'm248, 4, x', vector],
  ['pow-step', '(base * base) % modulus', '(base + base) % modulus', fields],
  ['xor', 'value ^ mask', 'value', fields],
  ['zero-fallback', 'flipped === 0n || ', '', fields],
  ['upper-fallback', ' || flipped >= prime', '', fields],
  ['seed-reduction', 'let beacon = seed % prime', 'let beacon = seed', maximal],
  ['compute-rounds', 'const input =', 'if (i === 0n) continue; const input =', fields],
  ['proof-bound', ' || beacon >= prime', '', 'rejects a noncanonical proof with identical parity and square'],
  ['verify-sign', '? squared : prime - squared', '? prime - squared : squared', unique],
  ['verify-permute', 'beacon = permute(beacon, mask, prime);', '', unique],
  ['verify-rounds', 'const squared =', 'if (i === 0n) continue; const squared =', unique],
  ['verify-seed', 'return seed % prime === beacon', 'return seed === beacon', maximal],
];

const small = 'test_ExhaustiveSmallFieldsMatchReferenceAndHaveUniqueOutputs()';
const boundary = 'test_FieldBoundariesAndSeedReduction()';

export const solidity = [
  ['root-sign', '!= residue', '== residue', small],
  ['root-exponent', '(_prime >> 2) + 1', '(_prime >> 2)', small],
  ['full-width-mask', 'type(uint128).max', 'type(uint120).max', boundary],
  ['pow-step', 'b = mulmod(b, b, m)', 'b = addmod(b, b, m)', 'test_ModularExponentiation()'],
  ['xor', 'value ^ mask', 'value', small],
  ['zero-fallback', 'flipped == 0 || ', '', small],
  ['upper-fallback', ' || flipped >= _prime', '', small],
  ['seed-guard', 'if (_seed == 0) revert InvalidSeed();', '', 'test_InvalidParametersAndSeeds()'],
  ['compute-rounds', '_i != 0;', '_i > 1;', small],
  ['proof-bound', ' || _proof >= _prime', '', 'test_RejectsNoncanonicalAndOppositeProofs()'],
  ['verify-sign', '? squared : _prime - squared', '? _prime - squared : squared', small],
  ['verify-permute', '_proof = permute(_proof, mask, _prime);', '', small],
  ['verify-rounds', 'while (_iterations != 0)', 'while (_iterations > 1)', small],
  ['verify-seed', '_seed %= _prime;\n        if (_seed == 0 ||', 'if (_seed == 0 ||', boundary],
];

const settle = 'test_AnyoneCanFinalizeAtDeadlineAndAnotherAccountCanProveLater()';
const expires = 'test_UnclaimedDrawExpiresPermanentlyEvenWithKnownProof()';

export const draw = [
  ['min-rounds', '_iterations == 0 || ', '', 'test_RejectsZeroIterations()'],
  ['max-rounds', ' || _iterations > MAX_ITERATIONS', '', 'test_RejectsExcessiveIterations()'],
  ['commitment', 'if (_commitment == bytes32(0)) revert InvalidCommitment();', '', 'test_RejectsEmptyCommitment()'],
  ['target', 'block.number + 1', 'block.number + 2', 'test_DeploymentLocksOneDraw()'],
  [
    'zero-hash',
    'if (entropy == bytes32(0)) revert SeedNotReady();',
    '',
    'test_RequiresCompletedTargetAndAvailableHash()',
  ],
  ['early-expiry', 'block.number > seedBlock + 256', 'block.number >= seedBlock + 256', expires],
  ['late-expiry', 'seedBlock + 256', 'seedBlock + 257', expires],
  ['expire-locked', 'seed == 0 && ', '', settle],
  ['seed-lock', 'if (seed != 0) revert SeedAlreadyFinalized();', '', settle],
  ['draw-binding', 'block.chainid, commitment, seedBlock', 'block.chainid, seedBlock', settle],
  ['seed-range', 'seed = 1 + uint256', 'seed = uint256', settle],
  [
    'proof-check',
    'if (!SlothVDF.verify(_proof, finalized, prime, iterations)) revert InvalidProof();',
    '',
    'test_RejectsOtherDrawAndNoncanonicalProofs()',
  ],
  ['proof-lock', 'if (proven()) revert AlreadyProven();', '', settle],
  ['proof-storage', 'proof = _proof;', 'proof = finalized;', settle],
];
