const UINT256_LIMIT = 1n << 256n;

const modulusExponent = (base: bigint, exponent: bigint, modulus: bigint) => {
  let result = 1n;
  for (; exponent > 0n; exponent >>= 1n) {
    if (exponent & 1n) {
      result = (result * base) % modulus;
    }
    base = (base * base) % modulus;
  }
  return result;
};

const positiveUint256 = (value: unknown): value is bigint =>
  typeof value === 'bigint' && value > 0n && value < UINT256_LIMIT;

// The modulus must be a trusted prime. These checks do not establish primality.
const validParameters = (prime: bigint, iterations: bigint) =>
  positiveUint256(prime) && prime > 3n && prime % 4n === 3n && positiveUint256(iterations);

const permutationMask = (prime: bigint) => (1n << BigInt(Math.floor(prime.toString(2).length / 2))) - 1n;

// Cycle-walk XOR on the nonzero field elements. Applying it twice restores the input.
const permute = (value: bigint, mask: bigint, prime: bigint) => {
  const flipped = value ^ mask;
  return flipped === 0n || flipped >= prime ? value : flipped;
};

const sloth = {
  computeBeacon(seed: bigint, prime: bigint, iterations: bigint) {
    if (!validParameters(prime, iterations)) throw new RangeError('Invalid Sloth parameters');
    if (!positiveUint256(seed) || seed % prime === 0n) throw new RangeError('Invalid Sloth seed');
    const exponent = (prime + 1n) >> 2n;
    const mask = permutationMask(prime);
    let beacon = seed % prime;
    for (let i = 0n; i < iterations; ++i) {
      const input = permute(beacon, mask, prime);
      let root = modulusExponent(input, exponent, prime);
      const residue = (root * root) % prime === input;
      if (((root & 1n) === 0n) !== residue) root = prime - root;
      beacon = root;
    }
    return beacon;
  },
  verifyBeacon(beacon: bigint, seed: bigint, prime: bigint, iterations: bigint) {
    if (!validParameters(prime, iterations)) return false;
    if (!positiveUint256(seed) || seed % prime === 0n || !positiveUint256(beacon) || beacon >= prime) return false;
    const mask = permutationMask(prime);
    for (let i = 0n; i < iterations; ++i) {
      const squared = (beacon * beacon) % prime;
      beacon = (beacon & 1n) === 0n ? squared : prime - squared;
      beacon = permute(beacon, mask, prime);
    }
    return seed % prime === beacon;
  },
};

export default sloth;
