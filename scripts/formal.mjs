import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { chainTheorem } from './chain.mjs';
import { env, root } from './paths.mjs';

const source = join(root, 'verification');
const jar = resolve(env.TLA2TOOLS_JAR || join(homedir(), '.local/share/tla2tools/tla2tools.jar'));
const workers = env.COMPUTE_JOBS || '2';
const deep = process.argv.includes('--deep');
const tmp = mkdtempSync(join(env.TMPDIR, 'formal-'));
const options = { cwd: source, env: { ...env, TMPDIR: tmp, LEAN_PATH: tmp }, stdio: 'inherit' };

try {
  const lean = ['-j', workers, '-DwarningAsError=true'];
  for (const module of ['Sloth', 'Prime']) {
    execFileSync('lean', [...lean, '-o', join(tmp, `${module}.olean`), `${module}.lean`], options);
  }
  execFileSync('lean', [...lean, 'Word.lean'], options);
  execFileSync('lean', [...lean, '--stdin'], {
    ...options,
    input: chainTheorem(),
    stdio: ['pipe', 'inherit', 'inherit'],
  });
  execFileSync('lean', [...lean, 'RandomVDF.lean'], options);
  const vectors = execFileSync('lean', [...lean, '--run', 'Vectors.lean'], {
    ...options,
    stdio: ['ignore', 'pipe', 'inherit'],
    encoding: 'utf8',
  }).trim();
  if (vectors.split('\n').length < 87) throw new Error('Incomplete Lean test cases.');
  console.log(`Lean proofs passed. Generated ${vectors.split('\n').length} input cases.`);

  execFileSync('tlapm', ['--threads', workers, '--nofp', '--cache-dir', join(tmp, 'tlaps'), 'DrawProofs.tla'], options);
  execFileSync(
    'java',
    [
      `-Djava.io.tmpdir=${tmp}`,
      `-XX:ActiveProcessorCount=${workers}`,
      '-XX:+UseParallelGC',
      '-Xmx768m',
      '-cp',
      jar,
      'tlc2.TLC',
      '-workers',
      workers,
      '-metadir',
      join(tmp, 'states'),
      '-config',
      join(source, 'DrawMC.cfg'),
      join(source, 'DrawMC.tla'),
    ],
    { ...options, cwd: tmp },
  );

  execFileSync(process.execPath, ['scripts/tasks.mjs', 'test'], {
    cwd: root,
    env: { ...env, SLOTH_LEAN_VECTORS: vectors },
    stdio: 'inherit',
  });
  if (deep) {
    // Reuse the release build, generated bindings and the same Lean cases.
    for (const step of ['matrix', 'campaign', 'differential', 'mutations', 'symbolic']) {
      console.log(`\nRunning ${step} validation`);
      execFileSync(process.execPath, [`scripts/${step}.mjs`], {
        cwd: root,
        env: step === 'matrix' ? { ...env, SLOTH_LEAN_VECTORS: vectors } : env,
        stdio: 'inherit',
      });
    }
    console.log('All deep validation checks passed.');
  }
} finally {
  rmSync(tmp, { recursive: true, force: true });
}
