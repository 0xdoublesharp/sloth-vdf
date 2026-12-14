import { spawnSync } from 'node:child_process';
import {
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  realpathSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { join } from 'node:path';
import { build, env, linkOutput, reports, root } from './paths.mjs';

const [task, ...args] = process.argv.slice(2);
function run(command, parameters, cwd = root, environment = env) {
  const result = spawnSync(command, parameters, { cwd, env: environment, stdio: 'inherit' });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`${command} exited with ${result.status ?? result.signal}`);
}
function tsc(parameters) {
  run('pnpm', ['exec', 'tsc', ...parameters]);
}
function forge(parameters) {
  // Compiler overrides can emit a second artifact for the same contract. Keep
  // these test runs out of the directory consumed by abi-typegen and Anvil.
  const useIndex = parameters.indexOf('--use');
  const compiler =
    useIndex === -1 ? parameters.find((arg) => arg.startsWith('--use='))?.slice(6) : parameters[useIndex + 1];
  if (compiler) {
    const suffix = compiler.replace(/[^a-zA-Z0-9.-]/g, '_');
    run('forge', parameters, root, {
      ...env,
      FOUNDRY_OUT: join(build, 'out-' + suffix),
      FOUNDRY_CACHE_PATH: join(build, 'cache-' + suffix),
    });
    return;
  }
  run('forge', parameters);
}
function compile() {
  forge(['build']);
}
function typegen() {
  linkOutput('sdk', join(build, 'generated'));
  if (!existsSync(join(build, 'node_modules')))
    symlinkSync(join(root, 'node_modules'), join(build, 'node_modules'), 'dir');
  run('pnpm', [
    'exec',
    'abi-typegen',
    'generate',
    '--config',
    'abi-typegen.toml',
    '--artifacts',
    env.FOUNDRY_OUT,
    '--out',
    join(root, 'sdk'),
    '--clean',
  ]);
}
// The TypeScript compiler and cpSync both leave deleted or renamed files behind.
function freshOutput(name) {
  const directory = join(build, name);
  if (realpathSync(build) !== build || (existsSync(directory) && realpathSync(directory) !== directory)) {
    throw new Error(`Refusing to clear linked build output: ${directory}`);
  }
  rmSync(directory, { recursive: true, force: true });
  mkdirSync(directory);
  return directory;
}
function buildPackage() {
  compile();
  typegen();
  const dist = freshOutput('dist');
  linkOutput('dist', dist);
  tsc(['--project', 'tsconfig.json', '--outDir', dist]);
  tsc(['--project', 'tsconfig.contracts.json', '--outDir', join(dist, 'contracts')]);
}
// The npm archive omits development sources. Keep links pinned to this release.
function packageReadme(version) {
  const source = `https://github.com/0xdoublesharp/sloth-vdf/blob/v${version}/`;
  return readFileSync(join(root, 'README.md'), 'utf8').replace(
    /\]\(((?:verification|scripts|\.github)\/[^)]+)\)/g,
    (_, path) => {
      if (!existsSync(join(root, path))) throw new Error(`Missing README target: ${path}`);
      return `](${source}${path})`;
    },
  );
}
function checkPackage({ name, version }) {
  const tarball = join(build, 'packages', `${name.slice(1).replace('/', '-')}-${version}.tgz`);
  const consumer = mkdtempSync(join(env.TMPDIR, 'package-check-'));
  try {
    // Resolve the extracted package as a consumer would. The build's node_modules supplies viem.
    const installed = join(consumer, 'node_modules', name);
    mkdirSync(installed, { recursive: true });
    run('tar', ['-xzf', tarball, '--strip-components=1', '-C', installed]);
    if (!readFileSync(join(installed, 'LICENSE')).equals(readFileSync(join(root, 'LICENSE')))) {
      throw new Error('Packaged license differs from the source.');
    }
    if (readFileSync(join(installed, 'README.md'), 'utf8') !== packageReadme(version)) {
      throw new Error('Packaged README differs from the release documentation.');
    }
    const files = readdirSync(join(installed, 'dist'), { recursive: true });
    if (files.some((file) => file.endsWith('.map'))) {
      throw new Error('Omit source maps pointing outside the published package.');
    }
    const sources = ['check-package.mts', 'check-package.cts'].map((file) => {
      const copy = join(consumer, file);
      cpSync(join(root, 'scripts', file), copy);
      return copy;
    });
    tsc(['--ignoreConfig', '--module', 'NodeNext', '--strict', '--skipLibCheck', '--types', 'node', ...sources]);
    run(process.execPath, ['check-package.mjs'], consumer);
    run(process.execPath, ['check-package.cjs'], consumer);
  } finally {
    rmSync(consumer, { recursive: true, force: true });
  }
}
function typescript(coverage = false) {
  run('pnpm', ['exec', 'vitest', 'run', '--configLoader', 'runner', ...(coverage ? ['--coverage'] : [])]);
}
function checkSolidityCoverage(file) {
  const entries = readFileSync(file, 'utf8')
    .split('end_of_record')
    .filter((record) => /SF:.*contracts\//.test(record));
  if (entries.length !== 2) throw new Error(`Expected coverage for both production files; found ${entries.length}.`);
  for (const record of entries) {
    for (const [found, hit] of [
      ['LF', 'LH'],
      ['FNF', 'FNH'],
      ['BRF', 'BRH'],
    ]) {
      const foundMetric = record.match(new RegExp(`^${found}:(\\d+)`, 'm'));
      const hitMetric = record.match(new RegExp(`^${hit}:(\\d+)`, 'm'));
      if (!foundMetric || !hitMetric) throw new Error(`Missing ${found}/${hit} coverage metrics.`);
      const total = Number(foundMetric[1]);
      const covered = Number(hitMetric[1]);
      if (covered !== total)
        throw new Error(`Incomplete ${found} coverage in ${record.match(/SF:(.*)/)?.[1]}: ${covered}/${total}`);
    }
  }
}

switch (task) {
  case 'compile':
    compile();
    break;
  case 'typegen':
    compile();
    typegen();
    break;
  case 'build':
    buildPackage();
    break;
  case 'typecheck':
    buildPackage();
    tsc(['--project', 'tsconfig.test.json']);
    break;
  case 'typescript':
    buildPackage();
    typescript();
    break;
  case 'solidity':
    forge(['test', ...args]);
    break;
  case 'fuzz':
    forge(['test', '--match-test', 'testFuzz', ...args]);
    break;
  case 'invariant':
    forge(['test', '--match-contract', 'RandomVDFInvariantTest', ...args]);
    break;
  case 'test':
    buildPackage();
    tsc(['--project', 'tsconfig.test.json']);
    typescript();
    forge(['test', ...args]);
    break;
  case 'coverage': {
    buildPackage();
    typescript(true);
    mkdirSync(join(reports, 'solidity'), { recursive: true });
    const file = join(reports, 'solidity/lcov.info');
    forge(['coverage', '--exclude-tests', '--report', 'lcov', '--report-file', file, ...args]);
    checkSolidityCoverage(file);
    console.log(`100% production Solidity line, function, and branch coverage. Reports: ${reports}`);
    break;
  }
  case 'benchmark':
    buildPackage();
    run('node', ['scripts/benchmark.cjs', ...args]);
    break;
  case 'pack': {
    buildPackage();
    const staging = freshOutput('package');
    const manifest = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8'));
    delete manifest.scripts;
    delete manifest.devDependencies;
    writeFileSync(join(staging, 'package.json'), `${JSON.stringify(manifest, null, 2)}\n`);
    cpSync(join(build, 'dist'), join(staging, 'dist'), { recursive: true });
    cpSync(join(root, 'contracts'), join(staging, 'contracts'), { recursive: true });
    writeFileSync(join(staging, 'README.md'), packageReadme(manifest.version));
    cpSync(join(root, 'LICENSE'), join(staging, 'LICENSE'));
    cpSync(join(root, 'CHANGELOG.md'), join(staging, 'CHANGELOG.md'));
    cpSync(join(root, 'sloth.svg'), join(staging, 'sloth.svg'));
    run('pnpm', ['pack', '--pack-destination', join(build, 'packages')], staging);
    checkPackage(manifest);
    break;
  }
  default:
    throw new Error(`Unknown project task: ${task}`);
}
