import assert from 'node:assert/strict';
import sloth from '@0xdoublesharp/sloth-vdf';
import { getRandomVDFv2Contract } from '@0xdoublesharp/sloth-vdf/contracts';

const prime = (1n << 256n) - 189n;
const proof: bigint = sloth.computeBeacon(2n, prime, 1n);
assert.equal(sloth.verifyBeacon(proof, 2n, prime, 1n), true);
assert.equal(typeof getRandomVDFv2Contract, 'function');
