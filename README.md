<p align="center">
  <img src="./sloth.svg" width="88" height="88" alt="A sloth hanging from a branch" />
</p>

<h1 align="center">Sloth VDF</h1>

<p align="center">Commit a choice. Reveal a future seed. Compute a delayed, verifiable result.</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#using-the-library">Usage</a> ·
  <a href="#testing">Testing</a> ·
  <a href="#formal-verification">Formal verification</a>
</p>

Sloth VDF pairs an off-chain TypeScript evaluator with a Solidity verifier. It lets an EVM application lock choices before a future seed becomes available and verify the result on-chain. Both evaluation time and verification gas grow with the iteration count.

**Version 0.1.0 replaces the example contract and its bindings.** The library still accepts proofs from `0.0.3` and `0.0.4`. Recompute older proofs. See the [migration notes](CHANGELOG.md).

## Quick start

### Install the package

```sh
pnpm add @0xdoublesharp/sloth-vdf@0.1.1
```

The package includes the TypeScript evaluator, Solidity sources, and generated viem bindings. Install `viem` if you use the generated bindings. Foundry is only needed for development.

### Develop from source

Use a supported even-numbered release of **Node.js 22.12+**, **pnpm 12.29.0**, and [Foundry](https://getfoundry.sh/introduction/installation/) with `forge` and `anvil` on your PATH. The [release workflow](.github/workflows/publish.yml) pins the toolchain and tests both Solidity 0.8.19 and 0.9.0.

```sh
pnpm install --frozen-lockfile
pnpm build
pnpm test
```

The build compiles Solidity, runs **abi-typegen** to generate viem bindings, and builds the TypeScript package. The `dist` and `sdk` links expose the compiled package and generated bindings.

The package supports native ESM and CommonJS. From CommonJS, use `const sloth = require('@0xdoublesharp/sloth-vdf').default`.

## How it works

```text
Lock choices       Record the seed      Compute off-chain      Verify on-chain
deploy v2     ──►  finalizeSeed()  ──►  computeBeacon()   ──►  prove()
```

A Sloth round applies a reversible bit permutation, then a modular square-root permutation. Each round depends on the previous output. Verification runs backwards using a modular square and the inverse permutation. The signed root convention gives each seed a unique accepted output.

The [example contract](contracts/examples/RandomVDFv2.sol) represents **one draw per deployment**.

1. Lock the complete set of choices and rules. For example, hash the ABI encoding of a unique draw ID, the ordered entries and the payout rules. Deploy `RandomVDFv2(iterations, commitment)` with this nonzero `bytes32` hash. Bind your application to that deployment in the same transaction.
2. The target `seedBlock()` is the block after deployment. Anyone can call `finalizeSeed()` from target + 1 through target + 256 inclusive. The contract hashes its address, chain ID, commitment, target height and target block hash into one shared nonzero seed.
3. Anyone can read `seed()`, compute the result and call `prove(result)`. Only the unique valid proof can close the draw. The submitter has no special rights. A finalized seed remains usable after the block hash window closes.

**The computation can begin as soon as the target hash is known.** Arrange for an independent party to finalize promptly. If nobody finalizes in time, `expired()` stays true permanently. Define a terminal policy such as refunds before accepting entries. Never replace a missed draw with a fresh attempt for the same entries.

## Using the library

### TypeScript

```ts
import sloth from '@0xdoublesharp/sloth-vdf';

const prime = (1n << 256n) - 189n;
const iterations = 1000n; // Example only. Calibrate this count before deployment.
const seed = 123456789n;

const result = sloth.computeBeacon(seed, prime, iterations);
const valid = sloth.verifyBeacon(result, seed, prime, iterations);
```

### Solidity

```solidity
import {SlothVDF} from '@0xdoublesharp/sloth-vdf/contracts/SlothVDF.sol';

bool valid = SlothVDF.verify(result, seed, prime, iterations);
```

Both implementations require a **trusted prime** greater than 3 and congruent to 3 modulo 4. They check its shape without testing primality. Use a large field for delay applications. Small fields can have short cycles.

- Supply positive uint256 iterations and a uint256 seed that is nonzero modulo the prime. A canonical result lies between `1` and `prime - 1`.
- Pass every JavaScript argument as a `bigint`. Invalid inputs cause `computeBeacon` to throw a `RangeError` and `verifyBeacon` to return `false`.
- Bound untrusted iteration counts before calling either synchronous method. Use a worker for long evaluations. Solidity integrations should also cap iterations before calling the library.

`SlothVDF.compute()` is available for integrations that need on-chain evaluation. Off-chain evaluation saves gas.

### Generated viem bindings

Use the address of the draw that was bound to the application at deployment. The example assumes configured viem clients, a signer and a chain.

```ts
import sloth from '@0xdoublesharp/sloth-vdf';
import { getRandomVDFv2Contract } from '@0xdoublesharp/sloth-vdf/contracts';

const reads = getRandomVDFv2Contract(address, publicClient);
const writes = getRandomVDFv2Contract(address, walletClient);
const target = await reads.read.seedBlock();

while ((await publicClient.getBlockNumber({ cacheTime: 0 })) <= target) {
  await new Promise((resolve) => setTimeout(resolve, 1000));
}
if (await reads.read.expired()) throw new Error('Draw expired');
if ((await reads.read.seed()) === 0n) {
  const hash = await writes.write.finalizeSeed({ account, chain });
  const receipt = await publicClient.waitForTransactionReceipt({ hash });
  if (receipt.status !== 'success') throw new Error('Finalization reverted');
}

if (!(await reads.read.proven())) {
  const seed = await reads.read.seed();
  const prime = await reads.read.prime();
  const iterations = await reads.read.iterations();
  if (iterations > 10_000n) throw new Error('Unexpected work limit');
  const result = sloth.computeBeacon(seed, prime, iterations);
  const hash = await writes.write.prove([result], { account, chain });
  const receipt = await publicClient.waitForTransactionReceipt({ hash });
  if (receipt.status !== 'success') throw new Error('Proof submission reverted');
}
const outcome = await reads.read.proof();
```

If another account finalizes or proves first, your write can revert. Read the same draw again and resume from its current state.

## Choosing a delay

Iterations measure work. Start with a local measurement.

```sh
pnpm benchmark 1000
```

Increase the count to increase sequential work. Then benchmark optimized native solvers, account for specialized hardware and known cryptanalytic speedups, and choose a safety margin for your application. JavaScript timings cannot establish a guaranteed minimum delay.

The v2 example accepts 1 through 10,000 iterations and targets a 3 million gas budget for verification. The library leaves that policy to the caller. Measure `prove()` on the target network. HyperEVM has separate small and large block gas budgets, so a transaction that fits one may not fit the other. See the [HyperEVM block documentation](https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/hyperevm/dual-block-architecture).

## Testing

```sh
pnpm test                 # Typecheck, TypeScript tests, Anvil integration, Solidity tests
pnpm coverage             # Require full production-source coverage in both languages
pnpm test:fuzz            # Foundry fuzz tests, 512 cases per property
pnpm test:invariant       # Stateful lifecycle model, 128 runs × 64 calls
FOUNDRY_PROFILE=deep pnpm test:fuzz
FOUNDRY_PROFILE=deep pnpm test:invariant
```

The suites cover the following behaviors.

- Agreement with an independent mathematical implementation, including exhaustive small fields and 256-bit boundary inputs.
- Exact proof acceptance, malformed inputs, canonical output rules, and modular exponentiation.
- Future-block timing, expiry boundaries, permissionless settlement, locked seeds, and single-result finality.
- Randomized sequences of block advances, finalizations, submissions, and new example deployments against a separate lifecycle model.
- TypeScript/Solidity agreement and gas budgets at 1,000 and 10,000 rounds through generated viem bindings on local Anvil.

Coverage commands fail if production TypeScript statements, lines, functions, or branches are uncovered, or production Solidity lines, functions, or branches are uncovered. Coverage measures exercised code. The delay assumption requires independent analysis.

Use `pnpm run pack` to create a publishable tarball in `.sloth/build/packages/` by default. The command extracts the archive and checks both TypeScript declarations and runtime imports with native ESM and CommonJS consumers.

## Formal verification

For valid inputs, the Lean model proves that **verification accepts exactly the result of computation**. At the same prime and round count, two valid seeds give the same proof exactly when they are equal modulo that prime.

Lean [proves the example modulus `2^256 - 189` is prime](verification/Prime.lean) by checking a recursive Lucas certificate in the kernel. For custom moduli, callers must supply a trusted prime greater than 3 and congruent to 3 modulo 4. The runtime checks only its size and congruence.

| Check | Guarantee |
| --- | --- |
| [Lean 4 arithmetic](verification/Sloth.lean) | Every round stays in `1..p-1` and reverses exactly, including both XOR fallback cases and both root signs. The proofs cover arbitrary round counts, modular exponentiation, Solidity's mask and exponent shortcuts, and the TypeScript addition chain. |
| [Lean 4 implementation models](verification/Word.lean) | For valid inputs, the 256-bit evaluator agrees with the bigint evaluator. The verifier's acceptance condition agrees with the arithmetic model for all decoded words. The proof accounts for the 512-bit intermediate in `mulmod`, parity, XOR and unchecked subtraction. A [source check](scripts/chain.mjs) translates the TypeScript `exampleRoot` operations into Lean and checks their equality with the proved addition chain. |
| [Lean 4 draw](verification/RandomVDF.lean) | The `success` theorem characterizes when deployment, finalization and settlement all succeed. It covers the 1–10,000 iteration limit, nonzero commitment and block hash, checked block arithmetic, seed reduction and the exact proof for any digest. |
| [TLA+](verification/Draw.tla) and [TLAPS proofs](verification/DrawProofs.tla) | For one deployed draw, finalization requires an available hash and a call from target + 1 through target + 256. Expiry is permanent. A locked seed cannot change. Only its unique proof can settle the draw, even after the window closes. Once recorded, the proof cannot change. |
| [TLC model checking](verification/DrawMC.tla) | Explores every height through target + 257 with two possible seeds and distinct results. Checks which calls are enabled, including missing hashes and incorrect proofs. With advancing blocks and fair proof submission, every draw eventually expires or settles. |

The TLA+ model uses unbounded block heights and represents verification by the unique result proved in Lean. Its safety proofs allow indefinite inactivity. Eventual settlement of a finalized draw assumes weak fairness, meaning that a continuously enabled valid submission eventually happens. There is no assumption that anyone finalizes in time.

### Run locally

Follow [Develop from source](#develop-from-source). Install Elan with the [pinned Lean toolchain](verification/lean-toolchain), TLAPS (`tlapm` with the SMT and PTL backends), Java 21 and `tla2tools.jar`. Set `TLA2TOOLS_JAR` to the path of that JAR.

```sh
pnpm run test:formal
```

This opt-in command checks the proofs, explores the model, and runs `pnpm test` with additional [Lean-generated cases](verification/Vectors.lean). The cases compare both evaluation and proof acceptance with TypeScript and compiled Solidity on local Anvil. They include complete small fields, reduced seeds, invalid inputs and 256-bit boundaries.

The Lean and TLA+ proofs cover models. They treat the block hash and Keccak digest as inputs. They do not establish whole-program or compiler equivalence, entropy quality, resistance to reorgs, gas costs, or a minimum solving time.

### Deep validation

Run `pnpm run test:deep` for the formal checks above and the additional checks below. This local command also needs Python 3.12, `uvx` and the Solidity compilers listed below. The first run can download Halmos and the compilers. The ordinary test and publish commands do not run this suite.

| Check | Coverage |
| --- | --- |
| [Compiler and gas matrix](scripts/matrix.mjs) | Checks artifact metadata and runs the Lean cases against each compiled harness on Anvil. Solidity 0.8.19 targets Paris with 200 and 999,999 optimizer runs. Solidity 0.9.0 targets Paris with 999,999 runs and Cancun with 200. The library alone also compiles with 0.8.4 targeting Istanbul and runs on Paris. |
| [Extended fuzzing and invariants](scripts/campaign.mjs) | Runs 4,096 cases per fuzz property and 8,192 sequences of 128 lifecycle calls. Checks the actual Forge counts, zero handler reverts and participation of all four actions. |
| [Independent Python oracle](verification/differential/reference.py) | Compares the built TypeScript package and compiled Solidity with Python on 100,226 inputs across 83 primes. Checks evaluation and both a valid and an invalid proof per input. Small fields use exhaustive signed-square tables. Large fields use Euler's criterion and Python's modular exponentiation. |
| [Mutation testing](verification/mutations/cases.mjs) | Changes one expression at a time in isolated copies of the TypeScript evaluator, Solidity library and example contract. Each of 42 changes must fail a designated test that passes on the original code. |
| [Halmos](verification/halmos/SlothSymbolic.t.sol) | Checks compiled Solidity for invalid inputs, one forward round over all nonzero seeds modulo 11, one reverse round at the example prime and draw transitions. Settlement starts with a stored seed. Finalization is checked separately. The [runner](scripts/symbolic.mjs) rejects missing checks, blocked paths and loop truncation. |

For the example contract, the matrix measures successful `prove()` transactions at 1, 1,000, 5,000 and 10,000 rounds. The respective gas ceilings are 60,000, 330,000, 1,550,000 and 3,000,000. These are regression checks on local draws. Measure the intended deployment separately.

## Publishing

The [publish workflow](.github/workflows/publish.yml) uses the npm trusted publisher configured for `0xdoublesharp/sloth-vdf` and `publish.yml`. It publishes with GitHub OIDC and provenance; no npm token is needed.

1. Bump `package.json` to a new version, commit it, and push it to GitHub.
2. Create and push a matching tag, such as `v0.1.1` for version `0.1.1`.
3. Publish a GitHub release for that tag. The workflow tests the code, checks coverage, builds the tarball, and publishes it to npm.

Stable releases use npm's `latest` tag. Versions with a prerelease suffix, or releases marked as prereleases on GitHub, use `next`. The workflow rejects release tags that do not match the package version.

To validate the workflow without publishing, open **Actions → Publish to npm → Run workflow** and leave **dry_run** enabled. Dry runs assign a temporary prerelease version to the tarball so npm can validate a version that has already been published. A manual run with `dry_run` disabled must select a matching version tag. The workflow does not change the repository's version or create releases automatically.

## Security model

A valid proof establishes the correct result for the seed and iteration count. It does **not** establish the exact moment a participant learned that result.

Fix the seed independently of the prover. Because verification reverses the rounds, a prover who chooses both seed and output can construct a matching pair cheaply. V2 removes caller-specific seeds, redraws and exclusive submission rights. Your application must still enforce the committed choices, bind exactly one deployment to the draw and prevent late entries. The example handles no funds.

A fast solver can learn the result before other participants. Lock cancellation rights and any side bets before the target block. A producer that can solve within its block proposal or reorganization window may selectively withhold a block. Account for the chain's finality rules when acting on a result.

Anyone can pay to finalize the seed, but censorship or inactivity can still cause expiry. Ensure someone has an incentive to finalize and that nobody benefits from forcing expiry. Once the seed is finalized, proof submission has no deadline. Use an independently secured source of randomness for high-value draws. A VDF cannot make a biased entropy source fair.

The repaired implementation restores the inter-round permutation and root-sign rules. It removes the direct exponent-collapse shortcut in the older implementation. Sloth still relies on computational assumptions, and [research on algebraic delay functions](https://eprint.iacr.org/2024/873) motivates conservative calibration and independent cryptographic review.

## References

- [A random zoo: sloth, unicorn, and trx](https://eprint.iacr.org/2015/366), Lenstra and Wesolowski.
- [Sloth reference implementation](https://github.com/randomchain/pysloth/blob/master/sloth.c).
- [Reversible proofs of sequential work](https://secpriv.wien/fulltext/publik_302143.pdf), including the signed square-root construction.
- [abi-typegen](https://github.com/0xdoublesharp/abi-typegen), typed bindings from Foundry artifacts.

The sloth artwork retains the attribution in [sloth.svg](sloth.svg).
