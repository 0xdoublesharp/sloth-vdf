import { spawn, type ChildProcess } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:net';
import { join } from 'node:path';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import fc from 'fast-check';
import {
  createPublicClient,
  createTestClient,
  createWalletClient,
  http,
  keccak256,
  stringToHex,
  type Abi,
  type Address,
  type Hex,
} from 'viem';
import { foundry } from 'viem/chains';
import { getRandomVDFv2Contract, RandomVDFv2Abi } from '../../sdk';
import sloth from '../../src';

const PRIME = (1n << 256n) - 189n;
const out = process.env.SLOTH_MATRIX_OUT ?? join(process.env.SLOTH_BUILD_DIR!, 'out');
function artifact(source: string, contract: string): { abi: Abi; bytecode: { object: Hex } } {
  return JSON.parse(readFileSync(join(out, source, `${contract}.json`), 'utf8'));
}
async function unusedPort(): Promise<number> {
  const server = createServer();
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  const port = (server.address() as { port: number }).port;
  await new Promise<void>((resolve, reject) => server.close((error) => (error ? reject(error) : resolve())));
  return port;
}

describe('compiled Solidity and generated viem bindings on Anvil', () => {
  let anvil: ChildProcess | undefined;
  let url: string;
  let account: Address;
  let harness: Address;
  let publicClient: ReturnType<typeof createPublicClient>;
  let wallet: ReturnType<typeof createWalletClient>;
  let testClient: ReturnType<typeof createTestClient>;
  let harnessAbi: Abi;

  beforeAll(async () => {
    const port = await unusedPort();
    url = `http://127.0.0.1:${port}`;
    const hardfork = process.env.SLOTH_MATRIX_FORK ?? 'paris';
    anvil = spawn('anvil', ['--host', '127.0.0.1', '--port', String(port), '--silent', '--hardfork', hardfork]);
    let startupError: Error | undefined;
    let output = '';
    anvil.on('error', (error) => {
      startupError = error;
    });
    anvil.stderr?.on('data', (chunk) => {
      output += String(chunk);
    });
    publicClient = createPublicClient({ chain: foundry, transport: http(url, { retryCount: 0 }), pollingInterval: 10 });
    wallet = createWalletClient({ chain: foundry, transport: http(url) });
    testClient = createTestClient({ chain: foundry, mode: 'anvil', transport: http(url) });
    let ready = false;
    for (let i = 0; i < 100; ++i) {
      if (startupError) throw startupError;
      if (anvil.exitCode !== null) throw new Error(`Anvil exited: ${output}`);
      try {
        await publicClient.getChainId();
        ready = true;
        break;
      } catch {
        /* Wait for our local process. */
      }
      await new Promise((resolve) => setTimeout(resolve, 50));
    }
    if (!ready) throw new Error(`Anvil did not start: ${output}`);
    [account] = await wallet.getAddresses();
    const compiled = artifact('SlothHarness.sol', 'SlothHarness');
    harnessAbi = compiled.abi;
    const hash = await wallet.deployContract({
      abi: harnessAbi,
      bytecode: compiled.bytecode.object,
      account,
      chain: foundry,
    });
    const receipt = await publicClient.waitForTransactionReceipt({ hash });
    expect(receipt.status).toBe('success');
    harness = receipt.contractAddress!;
  });

  afterAll(async () => {
    if (anvil && anvil.exitCode === null) {
      const exited = new Promise<void>((resolve) => anvil!.once('exit', () => resolve()));
      anvil.kill('SIGTERM');
      await exited;
    }
  });

  const vectors = process.env.SLOTH_LEAN_VECTORS;
  if (vectors) {
    it('matches Lean evaluation and acceptance in TypeScript and compiled Solidity', async () => {
      const contract = { address: harness, abi: harnessAbi };
      for (const line of vectors.split('\n')) {
        const [p, s, n, result, ...checks] = line.split(' ');
        const args = [BigInt(s), BigInt(p), BigInt(n)] as const;
        const compute = () => publicClient.readContract({ ...contract, functionName: 'compute', args });
        if (result === '0') {
          expect(() => sloth.computeBeacon(...args), line).toThrow(RangeError);
          await expect(compute(), line).rejects.toThrow(/revert/i);
        } else {
          expect(sloth.computeBeacon(...args), line).toBe(BigInt(result));
          expect(await compute(), line).toBe(BigInt(result));
        }
        expect(checks.length, line).toBeGreaterThan(0);
        for (let i = 0; i < checks.length; i += 2) {
          const candidate = BigInt(checks[i]);
          expect(['true', 'false'], line).toContain(checks[i + 1]);
          const accepted = checks[i + 1] === 'true';
          expect(sloth.verifyBeacon(candidate, ...args), line).toBe(accepted);
          const verified = await publicClient.readContract({
            ...contract,
            functionName: 'verify',
            args: [candidate, ...args],
          });
          expect(verified, line).toBe(accepted);
        }
      }
    });
  }

  it('matches Solidity evaluation and verification for randomized inputs', async () => {
    await fc.assert(
      fc.asyncProperty(
        fc.bigInt({ min: 1n, max: PRIME - 1n }),
        fc.bigInt({ min: 1n, max: 8n }),
        async (seed, rounds) => {
          const proof = sloth.computeBeacon(seed, PRIME, rounds);
          const actual = await publicClient.readContract({
            address: harness,
            abi: harnessAbi,
            functionName: 'compute',
            args: [seed, PRIME, rounds],
          });
          expect(actual).toBe(proof);
          const valid = await publicClient.readContract({
            address: harness,
            abi: harnessAbi,
            functionName: 'verify',
            args: [proof, seed, PRIME, rounds],
          });
          expect(valid).toBe(true);
        }
      ),
      { numRuns: 32, seed: 0xe7 }
    );
  });

  // The library supports older Solidity releases than the example contract.
  if (process.env.SLOTH_MATRIX_LIBRARY_ONLY === '1') return;
  const budgets: [bigint, bigint][] = [
    [1_000n, 330_000n],
    [10_000n, 3_000_000n],
  ];
  if (process.env.SLOTH_MATRIX_OUT) budgets.push([1n, 60_000n], [5_000n, 1_550_000n]);
  it.each(budgets)('settles one shared draw within the gas budget at %s rounds', async (rounds, gasBudget) => {
    const compiled = artifact('RandomVDFv2.sol', 'RandomVDFv2');
    const commitment = keccak256(stringToHex('locked draw and choices'));
    const hash = await wallet.deployContract({
      abi: RandomVDFv2Abi,
      bytecode: compiled.bytecode.object,
      args: [rounds, commitment],
      account,
      chain: foundry,
    });
    const deployed = await publicClient.waitForTransactionReceipt({ hash });
    expect(deployed.status).toBe('success');
    const address = deployed.contractAddress!;
    const reader = getRandomVDFv2Contract(address, publicClient);
    const writer = getRandomVDFv2Contract(address, wallet);
    const [, finalizer, prover] = await wallet.getAddresses();
    expect(await reader.read.seed()).toBe(0n);
    expect(await reader.read.commitment()).toBe(commitment);
    expect(await reader.read.seedBlock()).toBe(deployed.blockNumber + 1n);
    expect(await reader.read.iterations()).toBe(rounds);
    expect(await reader.read.MAX_ITERATIONS()).toBe(10_000n);
    await testClient.mine({ blocks: 2 });
    const finalized = await publicClient.waitForTransactionReceipt({
      hash: await writer.write.finalizeSeed({ account: finalizer, chain: foundry }),
    });
    expect(finalized.status).toBe('success');
    const seed = await reader.read.seed();
    const prime = await reader.read.prime();
    const proof = sloth.computeBeacon(seed, prime, rounds);
    const settled = await publicClient.waitForTransactionReceipt({
      hash: await writer.write.prove([proof], { account: prover, chain: foundry, gas: gasBudget }),
    });
    expect(settled.status).toBe('success');
    expect(settled.gasUsed).toBeLessThan(gasBudget);
    expect(await reader.read.proof()).toBe(proof);
    expect(await reader.read.proven()).toBe(true);
    console.log(`Local Anvil prove() gas at ${rounds} rounds: ${settled.gasUsed}`);
  });
});
