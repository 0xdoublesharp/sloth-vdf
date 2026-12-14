import assert = require('node:assert/strict');
import sloth = require('@0xdoublesharp/sloth-vdf');
import contracts = require('@0xdoublesharp/sloth-vdf/contracts');

const prime = (1n << 256n) - 189n;
const proof: bigint = sloth.default.computeBeacon(2n, prime, 1n);
assert.equal(sloth.default.verifyBeacon(proof, 2n, prime, 1n), true);
assert.equal(typeof contracts.getRandomVDFv2Contract, 'function');
