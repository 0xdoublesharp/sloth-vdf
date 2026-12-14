import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import sloth from '../dist/esm.mjs';
import { env, root } from './paths.mjs';

const args = process.argv.slice(2);
const smoke = args.length === 1 && args[0] === '--smoke';
if (args.length && !smoke) throw new Error('Usage: node scripts/differential.mjs [--smoke]');
const count = smoke ? 322 : 100_226;
const tmp = mkdtempSync(join(env.TMPDIR, 'differential-'));
const fixture = join(tmp, 'vectors.bin');

function checkPackage() {
  const data = readFileSync(fixture);
  const size = 5 * 32;
  assert.equal(data.length, count * size, 'Incomplete Python vectors');
  const word = (offset) => BigInt('0x' + data.toString('hex', offset, offset + 32));
  const primes = new Set();
  for (let i = 0; i < count; i++) {
    const offset = i * size;
    const seed = word(offset);
    const prime = word(offset + 32);
    const rounds = word(offset + 64);
    const proof = word(offset + 96);
    const wrong = word(offset + 128);
    primes.add(prime);
    const label = `case ${i} (seed ${seed}, prime ${prime}, rounds ${rounds})`;
    assert.equal(sloth.computeBeacon(seed, prime, rounds), proof, label);
    assert.equal(sloth.verifyBeacon(proof, seed, prime, rounds), true, `${label} rejected ${proof}`);
    assert.equal(sloth.verifyBeacon(wrong, seed, prime, rounds), false, `${label} accepted ${wrong}`);
  }
  assert.equal(primes.size, smoke ? 9 : 83);
  console.log(`TypeScript matches Python for ${count} inputs across ${primes.size} primes.`);
}

function checkSolidity() {
  // Keep fixture permissions and the high gas limit for the entire batch local
  // to this test. Reuse the project's compiler and optimization settings.
  for (const file of ['contracts/SlothVDF.sol', 'verification/differential/Differential.t.sol']) {
    mkdirSync(join(tmp, dirname(file)), { recursive: true });
    copyFileSync(join(root, file), join(tmp, file));
  }
  const config = readFileSync(join(root, 'foundry.toml'), 'utf8');
  writeFileSync(
    join(tmp, 'foundry.toml'),
    config +
      `
[profile.differential]
test = "verification/differential"
gas_limit = 50000000000
fs_permissions = [{access = "read", path = "./vectors.bin"}]
`,
  );
  const forgeEnv = {
    ...env,
    FOUNDRY_PROFILE: 'differential',
    FOUNDRY_OUT: join(tmp, 'out'),
    FOUNDRY_CACHE_PATH: join(tmp, 'cache'),
    FOUNDRY_TEST_FAILURES_FILE: join(tmp, 'cache/test-failures'),
    SLOTH_DIFFERENTIAL_COUNT: String(count),
  };
  const report = JSON.parse(
    execFileSync('forge', ['test', '--root', tmp, '--json', '-j', env.COMPUTE_JOBS || '2'], {
      env: forgeEnv,
      cwd: tmp,
      encoding: 'utf8',
    }),
  );
  const results = Object.values(report).map((suite) => suite.test_results['test_pythonVectors()']?.status);
  assert.deepEqual(results, ['Success'], 'Expected one successful Solidity vector test');
  console.log(
    `Solidity matches Python for all ${count} inputs. Both implementations checked valid and invalid proofs.`,
  );
}

try {
  execFileSync('python3', ['-B', join(root, 'verification/differential/reference.py'), fixture, ...args], {
    env,
    stdio: 'inherit',
  });
  checkPackage();
  checkSolidity();
} finally {
  rmSync(tmp, { recursive: true, force: true });
}
