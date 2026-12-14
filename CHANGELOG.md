# Changelog

## 0.1.1

The TypeScript API, Solidity contracts, generated bindings and proof format are unchanged from 0.1.0. Existing deployments need no migration.

- Add [Lean and TLA+ proofs](README.md#formal-verification) for the Sloth arithmetic, fixed-width operations and draw lifecycle.
- Add [deep validation](README.md#deep-validation) with an independent Python implementation, extended fuzz and invariant tests, mutation testing, symbolic execution and compiler and gas checks.
- Make build and test paths portable. Include the MIT license and link to the matching verification sources from the packaged README.

## 0.1.0

### Migrating the example

- Replace `RandomVDFv1` and `getRandomVDFv1Contract` with `RandomVDFv2` and `getRandomVDFv2Contract`. V2 requires a new deployment. Existing contracts keep their original behavior.
- Pass `(iterations, commitment)` to the constructor. Deployment fixes one draw and its target block. Remove `createSeed()` and replace the account-indexed reads with `seedBlock()` and `seed()`.
- Lock one deployment address and the complete choice set before the target block. Anyone may finalize during the following 256 blocks and anyone may prove the shared result. An unfinalized draw expires permanently. Applications must define what happens on expiry.
- V2 limits verification to 1–10,000 rounds. Calibrate against the fastest solvers and the target chain's gas budget. See the [security model](README.md#security-model).

### Library and tooling

- Preserve the 0.0.3 and 0.0.4 proof format. Speed up the JavaScript evaluator for the example prime and reduce Solidity verification gas for full-width primes.
- Reject non-bigint JavaScript arguments, correct modular exponentiation modulo one and support native Node ESM imports alongside CommonJS.
- Refresh dependencies and CI tools, add Solidity 0.9 compatibility checks and test both module formats against the packaged tarball.

## 0.0.4

### Changes

- Update abi-typegen to 0.9.1, viem to 2.57.17, Vitest and V8 coverage to 5.1.0, and forge-std to 1.17.0.
- Upgrade to TypeScript 7.0.2 and pnpm 12.18.0. Use NodeNext module resolution and explicit source roots for CommonJS builds, with a separate project configuration for generated contract bindings.
- Update Node.js typings to 24.19.2 to match the Node.js 24 CI runtime. Source development requires Foundry 1.8.3 or newer.

The evaluator API, Solidity contracts, and proof format are unchanged from 0.0.3. Existing 0.0.3 proofs and deployed verifiers remain compatible.

## 0.0.3

### Compatibility

This release changes the Sloth round construction. Proofs produced by `0.0.2` and earlier are incompatible. Upgrade the TypeScript evaluator and Solidity verifier together, then recompute proofs. Existing deployed verifiers retain their old behavior and require replacement to use the repair.

### Changes

- Restore the reversible inter-round permutation and signed square-root rules, removing the direct exponent-collapse shortcut in the older implementation.
- Bind example seeds to a future block hash, caller, contract, and chain. Require seed finalization before accepting a proof, with expiry and single-result finality checks.
- Validate inputs and require canonical proof outputs in TypeScript and Solidity.
- Move development to pnpm and Foundry, and export generated viem bindings from `@0xdoublesharp/sloth-vdf/contracts` using abi-typegen.
- Add unit, cross-language integration, fuzz, and stateful invariant tests, with full production-source coverage checks.
- Publish GitHub releases to npm through OIDC with provenance.

Iterations specify sequential work, not a guaranteed duration. Applications must lock outcome-dependent choices before the future block hash becomes available and calibrate the iteration count for their threat model. See the [security model](README.md#security-model).
