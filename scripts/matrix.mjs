import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { build, env, root } from './paths.mjs';

if (!env.SLOTH_LEAN_VECTORS) throw new Error('Run pnpm test:deep to generate the Lean cases.');

const matrix = [
  // solc, EVM target, optimizer runs. Reuse the release artifacts from test:formal.
  ['0.8.19', 'paris', 999999],
  ['0.8.4', 'istanbul', 200],
  ['0.8.19', 'paris', 200],
  ['0.9.0', 'paris', 999999],
  ['0.9.0', 'cancun', 200],
];

function checkArtifact(out, name, version, target, runs) {
  const path = join(out, `${name}.sol`, `${name}.json`);
  const { metadata, bytecode } = JSON.parse(readFileSync(path, 'utf8'));
  assert.equal(metadata.compiler.version.split('+')[0], version, name);
  assert.equal(metadata.settings.evmVersion, target, name);
  assert.equal(metadata.settings.optimizer.enabled, true, name);
  assert.equal(metadata.settings.optimizer.runs, runs, name);
  assert(bytecode.object.length > 2, `Empty bytecode for ${name}`);
}

function check(version, target, runs, release) {
  console.log(`Solidity ${version}, ${target}, optimizer runs ${runs}`);
  const libraryOnly = version === '0.8.4';
  const tmp = mkdtempSync(join(env.TMPDIR, 'matrix-'));
  const out = join(release ? build : tmp, 'out');
  const isolated = {
    ...env,
    FOUNDRY_OUT: out,
    FOUNDRY_CACHE_PATH: join(tmp, 'cache'),
    FOUNDRY_TEST_FAILURES_FILE: join(tmp, 'failures'),
    FOUNDRY_FUZZ_FAILURE_PERSIST_DIR: join(tmp, 'fuzz'),
    FOUNDRY_INVARIANT_FAILURE_PERSIST_DIR: join(tmp, 'invariant'),
    SLOTH_MATRIX_OUT: out,
    SLOTH_MATRIX_LIBRARY_ONLY: libraryOnly ? '1' : '0',
    // The Istanbul-targeted harness runs on Paris, with EIP-1559 transaction support.
    SLOTH_MATRIX_FORK: libraryOnly ? 'paris' : target,
  };
  const options = { cwd: root, env: isolated, stdio: 'inherit' };
  try {
    if (!release) {
      const args = libraryOnly ? ['build', 'test/solidity/helpers/SlothHarness.sol'] : ['test'];
      execFileSync(
        'forge',
        [
          ...args,
          '--use',
          version,
          '--evm-version',
          target,
          '--optimize',
          'true',
          '--optimizer-runs',
          String(runs),
          '-j',
          env.COMPUTE_JOBS || '2',
        ],
        options,
      );
    }
    checkArtifact(out, 'SlothHarness', version, target, runs);
    if (!libraryOnly) checkArtifact(out, 'RandomVDFv2', version, target, runs);
    execFileSync(
      'pnpm',
      [
        'exec',
        'vitest',
        'run',
        '--configLoader',
        'runner',
        '--reporter=verbose',
        '--disableConsoleIntercept',
        'test/typescript/integration.test.ts',
      ],
      options,
    );
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
}

for (const [i, [version, target, runs]] of matrix.entries()) check(version, target, runs, i === 0);
