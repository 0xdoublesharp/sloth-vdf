"""Independent Sloth vectors. Only the Python standard library is needed."""
from hashlib import sha256
from math import isqrt
from pathlib import Path
import sys

MAX = (1 << 256) - 1
LARGE = (
    (1 << 61) - 1, (1 << 127) - 1,           # Mersenne primes
    (1 << 256) - (1 << 32) - 977,             # secp256k1 field
    (1 << 256) - 189,                         # RandomVDFv2
)


def mix(x, p):
    # Complement the low half of the bits, retrying outside the field.
    width = 1 << (p.bit_length() // 2)
    block, low = divmod(x, width)
    flipped = (block + 1) * width - 1 - low
    return flipped if 0 < flipped < p else x


def small_cases(bound):
    for p in range(7, bound, 4):
        if any(p % d == 0 for d in range(2, isqrt(p) + 1)):
            continue
        # Enumerate the inverse relation. Every field element must have
        # exactly one root with the prescribed sign.
        roots = {(-r*r if r & 1 else r*r) % p: r for r in range(1, p)}
        if len(roots) != p - 1 or 0 in roots:
            raise ValueError(f"Invalid signed-square permutation for {p}")
        for seed in range(1, p):
            x = seed
            for rounds in (1, 2, 3):
                x = roots[mix(x, p)]
                yield seed, p, rounds, x


def large_cases(count):
    for p in LARGE:
        mask = (1 << (p.bit_length() // 2)) - 1
        boundaries = (1, 2, mask, mask + 1, p - 1, p + 1, p + 2, MAX)
        for i in range(count):
            if i < len(boundaries):
                seed = boundaries[i]
            else:
                seed = int.from_bytes(sha256(f"sloth:{p}:{i}".encode()).digest(), "big")
            x = seed % p
            if not x:
                raise ValueError(f"Zero residue at {p}, index {i}")
            rounds = 1 + i % 8
            for _ in range(rounds):
                u = mix(x, p)
                # Euler's criterion chooses the radicand before extraction.
                residue = pow(u, (p - 1) // 2, p) == 1
                radicand = u if residue else p - u
                root = pow(radicand, (p + 1) // 4, p)
                if root * root % p != radicand:
                    raise ValueError(f"Invalid root for {radicand} in {p}")
                x = next(y for y in (root, p - root) if (y % 2 == 0) == residue)
            yield seed, p, rounds, x


def write_vectors(path, smoke):
    with path.open("wb") as out:
        # Flat uint256 words in Differential.Row field order.
        for cases in (small_cases(40 if smoke else 910), large_cases(16 if smoke else 512)):
            for i, (seed, p, rounds, proof) in enumerate(cases):
                candidates = (p - proof, 1 + proof % (p - 1), 0, p, MAX, min(MAX, proof + p))
                wrong = candidates[i % len(candidates)]
                if not 0 < proof < p or proof == wrong:
                    raise ValueError(f"Invalid vector at {seed}, {p}, {rounds}")
                for value in (seed, p, rounds, proof, wrong):
                    out.write(value.to_bytes(32, "big"))


if __name__ == "__main__":
    write_vectors(Path(sys.argv[1]), "--smoke" in sys.argv[2:])
