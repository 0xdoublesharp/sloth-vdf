import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { draw, solidity, typescript } from '../verification/mutations/cases.mjs';
import { env, root } from './paths.mjs';

// Compile each language in one batch. Mirror the source and test layout per
// variant so the real imports, entry points and assertions stay unchanged.
const tmp = mkdtempSync(join(env.TMPDIR, 'mutations-'));
const isolated = {
  ...env,
  TMPDIR: tmp,
  FOUNDRY_OUT: join(tmp, 'out'),
  FOUNDRY_CACHE_PATH: join(tmp, 'cache'),
  FOUNDRY_TEST_FAILURES_FILE: join(tmp, 'cache/test-failures'),
  FOUNDRY_FUZZ_FAILURE_PERSIST_DIR: join(tmp, 'cache/fuzz'),
  FOUNDRY_INVARIANT_FAILURE_PERSIST_DIR: join(tmp, 'cache/invariant'),
  SLOTH_VITE_CACHE_DIR: join(tmp, 'vite'),
  SLOTH_MODULE_CACHE_DIR: join(tmp, 'vitest-cache'),
};

function run(command, args, expected = 0) {
  const result = spawnSync(command, args, {
    cwd: tmp,
    env: isolated,
    encoding: 'utf8',
    timeout: 120_000,
    killSignal: 'SIGKILL',
    maxBuffer: 32 * 1024 * 1024,
  });
  if (result.error) throw result.error;
  if (result.status !== expected) {
    throw new Error(
      `${command} exited with ${result.status ?? result.signal}\n${result.stderr}\n${result.stdout.slice(0, 2000)}`,
    );
  }
  return result.stdout;
}

function prepare(prefix, file, tests, cases) {
  assert(cases.length > 0);
  const source = readFileSync(join(root, file), 'utf8');
  for (const [id, before, after] of [['baseline'], ...cases]) {
    const dir = join(tmp, prefix, id);
    let variant = source;
    if (id !== 'baseline') {
      assert.equal(source.split(before).length, 2, `${prefix}/${id}: expected exactly one source match`);
      variant = source.replace(before, () => after);
      assert.notEqual(variant, source);
    }
    mkdirSync(dirname(join(dir, file)), { recursive: true });
    writeFileSync(join(dir, file), variant, { flag: 'wx' });
    for (const path of tests) {
      mkdirSync(dirname(join(dir, path)), { recursive: true });
      copyFileSync(join(root, path), join(dir, path));
    }
  }
}

function check(label, cases, results) {
  const baseline = results('baseline');
  assert(baseline.size > 0, `${label}: no baseline tests`);
  for (const [test, error] of baseline) assert.equal(error, null, `${label} baseline failed: ${test} ${error}`);
  for (const [id, , , test] of cases) {
    const actual = results(id);
    assert.deepEqual([...actual.keys()].sort(), [...baseline.keys()].sort(), `${label}/${id}: incomplete test run`);
    assert(baseline.has(test), `${label}/${id}: missing test ${test}`);
    const error = actual.get(test);
    assert(error, `${label}/${id} survived ${test}`);
    assert.match(
      error,
      /AssertionError|assertion failed|next call did not revert|Error != expected error/i,
      `${label}/${id}: unexpected failure in ${test}: ${error}`,
    );
  }
  console.log(`${label}: clean baseline, ${cases.length}/${cases.length} mutations detected.`);
}

function testTypescript() {
  const prefix = 'test/typescript';
  const test = 'test/typescript/sloth.test.ts';
  prepare(prefix, 'src/index.ts', ['src/esm.mts', test, 'test/typescript/reference.ts'], typescript);
  const bin = join(root, 'node_modules/.bin');
  writeFileSync(
    join(tmp, 'tsconfig.json'),
    JSON.stringify({
      extends: join(root, 'tsconfig.json'),
      include: ['test/typescript/*/src/**/*'],
      compilerOptions: { noEmit: true, rootDir: tmp },
    }),
  );
  run(join(bin, 'tsc'), ['--project', 'tsconfig.json']);
  const report = join(tmp, 'vitest.json');
  run(
    join(bin, 'vitest'),
    [
      'run',
      '--configLoader',
      'runner',
      '--reporter=json',
      '--outputFile',
      report,
      '--testNamePattern',
      '^(?!.*randomized)',
    ],
    1,
  );
  const { testResults } = JSON.parse(readFileSync(report, 'utf8'));
  assert.equal(testResults.length, typescript.length + 1);
  check('TypeScript', typescript, (id) => {
    const suite = testResults.find((entry) => entry.name === join(tmp, prefix, id, test));
    assert(suite, `Missing TypeScript results: ${id}`);
    const results = new Map();
    for (const result of suite.assertionResults) {
      if (result.title.includes('randomized')) continue;
      assert(['passed', 'failed'].includes(result.status), `Skipped: ${result.title}`);
      const error = result.status === 'failed' ? result.failureMessages.join('\n') : null;
      assert(!/timed out|timeout exceeded/i.test(error), `Timeout: ${id}/${result.title}`);
      results.set(result.title, error);
    }
    return results;
  });
}

function testSolidity() {
  const library = 'contracts/SlothVDF.sol';
  const reference = 'test/solidity/helpers/SlothReference.sol';
  const mathTest = 'test/solidity/SlothVDF.t.sol';
  const drawTest = 'test/solidity/RandomVDFv2.t.sol';
  prepare('test/solidity/math', library, [mathTest, reference, 'test/solidity/helpers/SlothHarness.sol'], solidity);
  prepare('test/solidity/draw', 'contracts/examples/RandomVDFv2.sol', [drawTest, reference, library], draw);
  const suites = JSON.parse(
    run('forge', ['test', '--json', '--no-match-test', '^testFuzz', '--threads', env.COMPUTE_JOBS || '2'], 1),
  );
  assert.equal(Object.keys(suites).length, solidity.length + draw.length + 2);
  function results(path) {
    const suite = suites[`test/solidity/${path}`];
    assert(suite, `Missing Solidity results: ${path}`);
    return new Map(
      Object.entries(suite.test_results).map(([test, result]) => {
        assert(['Success', 'Failure'].includes(result.status), `Skipped: ${test}`);
        return [test, result.status === 'Success' ? null : (result.reason ?? 'Failed without a reason')];
      }),
    );
  }
  check('Solidity', solidity, (id) => results(`math/${id}/${mathTest}:SlothVDFTest`));
  check('RandomVDFv2', draw, (id) => results(`draw/${id}/${drawTest}:RandomVDFv2Test`));
}

try {
  symlinkSync(join(root, 'node_modules'), join(tmp, 'node_modules'), 'dir');
  for (const file of ['foundry.toml', 'vitest.config.mts']) copyFileSync(join(root, file), join(tmp, file));
  testTypescript();
  testSolidity();
} finally {
  rmSync(tmp, { recursive: true, force: true });
}
