import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { env, root } from './paths.mjs';

// Check Forge's actual counters. An empty filter result or a shorter campaign
// must never be reported as a successful million-call run.
const runs = 8192;
const depth = 128;
const fuzzRuns = 4096;
const seed = '0x5107';
const result = spawnSync('forge', ['test', '--match-test', '^(testFuzz_|invariant_)', '--fuzz-seed', seed, '--json'], {
  cwd: root,
  env: {
    ...env,
    FOUNDRY_PROFILE: 'deep',
    FOUNDRY_FUZZ_RUNS: String(fuzzRuns),
    FOUNDRY_INVARIANT_RUNS: String(runs),
    FOUNDRY_INVARIANT_DEPTH: String(depth),
    FOUNDRY_INVARIANT_FAIL_ON_REVERT: 'true',
    FOUNDRY_INVARIANT_SHOW_METRICS: 'true',
  },
  stdio: ['ignore', 'pipe', 'inherit'],
  encoding: 'utf8',
  maxBuffer: 16 * 1024 * 1024,
});
if (result.error) throw result.error;
if (result.status !== 0) {
  console.error(result.stdout);
  throw new Error(`Forge campaign failed (${result.signal ?? result.status})`);
}

const required = new Set([
  'testFuzz_RoundTripAndReference',
  'testFuzz_ProofAcceptanceMatchesIndependentOracle',
  'testFuzz_ModularExponentiation',
  'testFuzz_SharedSeedAndProof',
  'invariant_ContractMatchesIndependentLifecycleModel',
]);
for (const suite of Object.values(JSON.parse(result.stdout))) {
  for (const [signature, test] of Object.entries(suite.test_results)) {
    const name = signature.split('(')[0];
    assert.equal(test.status, 'Success', `${name}: ${test.reason ?? test.status}`);
    if (name.startsWith('testFuzz_')) {
      assert.equal(test.kind.Fuzz.runs, fuzzRuns, name);
      console.log(`${name}: ${fuzzRuns} cases`);
    } else {
      const stats = test.kind.Invariant;
      assert.equal(stats.runs, runs, name);
      assert.equal(stats.calls, runs * depth, name);
      assert.equal(stats.reverts, 0, name);
      for (const action of ['advance', 'finalize', 'prove', 'restart']) {
        const entry = Object.entries(stats.metrics).find(([id]) => id.endsWith(`RandomVDFHandler.${action}`));
        assert(entry && entry[1].calls > 0, `No calls to ${action}`);
      }
      console.log(`${name}: ${stats.calls} calls, ${stats.reverts} handler reverts`);
    }
    required.delete(name);
  }
}
assert.equal(required.size, 0, `Missing Forge properties: ${[...required].join(', ')}`);
