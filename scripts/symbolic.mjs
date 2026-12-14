import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { build, env, root } from './paths.mjs';

// Require the success and rejection cases of state transitions, and all
// ten field elements of the forward check. Counts are lower bounds because
// branching strategies can vary between compiler and solver versions.
const minPaths = {
  check_badParameters: 1,
  check_badProof: 1,
  check_beforeFinalization: 2,
  check_constructor: 2,
  check_finalization: 3,
  check_reverse: 2,
  check_settlement: 1,
  check_smallRound: 10,
  check_submission: 2,
  check_zeroSeed: 1,
};

// Halmos invokes "forge build" itself. Never reuse the package's artifacts
// or let the symbolic-only test harness leak into normal and release builds.
const tmp = mkdtempSync(join(env.TMPDIR, 'symbolic-'));
const out = join(tmp, 'out');
const report = join(tmp, 'results.json');
try {
  execFileSync(
    'uvx',
    [
      '--python',
      '3.12',
      '--from',
      'halmos==0.3.3',
      'halmos',
      '--contract',
      'SlothSymbolic',
      '--forge-build-out',
      out,
      '--solver',
      'z3',
      '--solver-threads',
      env.COMPUTE_JOBS || '2',
      '--solver-timeout-branching',
      '25ms',
      '--solver-timeout-assertion',
      '30s',
      '--panic-error-codes',
      '*',
      '--loop',
      '8',
      '--json-output',
      report,
      '--no-status',
    ],
    {
      cwd: root,
      stdio: 'inherit',
      env: {
        ...env,
        TMPDIR: tmp,
        UV_CACHE_DIR: join(build, 'halmos-uv'),
        UV_PYTHON_DOWNLOADS: 'never',
        FOUNDRY_OUT: out,
        FOUNDRY_CACHE_PATH: join(tmp, 'cache'),
        FOUNDRY_TEST: 'verification/halmos',
        // Preserve CREATE. Forge's dynamic test linking replaces it with
        // vm.deployCode, a Foundry-specific call that Halmos cannot execute.
        FOUNDRY_DYNAMIC_TEST_LINKING: 'false',
      },
    }
  );

  // A successful exit alone can include loop truncation. Require every
  // property, at least one successful path each, and zero incomplete paths.
  const result = JSON.parse(readFileSync(report, 'utf8'));
  assert.equal(result.exitcode, 0);
  const checks = Object.values(result.test_results).flat();
  const name = (test) => test.name.split('(')[0];
  assert.deepEqual(checks.map(name).sort(), Object.keys(minPaths).sort());
  for (const test of checks) {
    assert.equal(test.exitcode, 0, test.name);
    assert.equal(test.num_models, 0, test.name);
    assert.equal(test.num_bounded_loops, 0, test.name);
    const [, successful, blocked] = test.num_paths;
    assert.equal(blocked, 0, test.name);
    assert.ok(successful >= minPaths[name(test)], `${test.name} had only ${successful} successful paths`);
  }
  console.log(`Halmos checked ${checks.length} properties without loop truncation or blocked paths.`);
} finally {
  rmSync(tmp, { recursive: true, force: true });
}
