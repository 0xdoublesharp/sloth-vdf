// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {SlothVDF} from '../../contracts/SlothVDF.sol';
import {RandomVDFv2} from '../../contracts/examples/RandomVDFv2.sol';

interface Clock {
    function roll(uint256 height) external;
    function store(address target, bytes32 slot, bytes32 value) external;
}

/// @dev Compiled only by scripts/symbolic.mjs. Halmos treats unhandled
/// reverts as discarded paths, so check both success and failure explicitly.
contract SlothSymbolic {
    Clock private constant vm = Clock(address(uint160(uint256(keccak256('hevm cheat code')))));
    uint256 private constant P = 2 ** 256 - 189;
    bytes32 private constant COMMITMENT = bytes32(uint256(1));

    function compute(uint256 seed, uint256 prime, uint256 rounds) external pure returns (uint256) {
        return SlothVDF.compute(seed, prime, rounds);
    }

    function check_badParameters(uint256 seed, uint256 p, uint256 n, uint256 y) external view {
        require(p < 4 || (p & 3) != 3 || n == 0);
        (bool ok, bytes memory err) = address(this).staticcall(abi.encodeCall(this.compute, (seed, p, n)));
        assert(!ok && bytes4(err) == SlothVDF.InvalidParameters.selector);
        assert(!SlothVDF.verify(y, seed, p, n));
    }

    function check_zeroSeed(uint256 seed, uint256 p, uint256 n, uint256 y) external view {
        require(p > 3 && (p & 3) == 3 && n > 0 && seed % p == 0);
        (bool ok, bytes memory err) = address(this).staticcall(abi.encodeCall(this.compute, (seed, p, n)));
        assert(!ok && bytes4(err) == SlothVDF.InvalidSeed.selector);
        assert(!SlothVDF.verify(y, seed, p, n));
    }

    function check_badProof(uint256 seed, uint256 p, uint256 n, uint256 y) external pure {
        require(y == 0 || y >= p);
        assert(!SlothVDF.verify(y, seed, p, n));
    }

    // Full-width one-round decoding. Use the XOR mask directly and compare
    // against the reduced seed instead of borrowing the private permutation.
    function _accepts(uint256 seed, uint256 y) private pure returns (bool) {
        uint256 x = seed % P;
        uint256 signed = mulmod(y, y, P);
        unchecked {
            if (y % 2 == 1) signed = P - signed;
        }
        uint256 mixed = signed ^ ((1 << 128) - 1);
        uint256 recovered = mixed > 0 && mixed < P ? mixed : signed;
        return x > 0 && y > 0 && y < P && recovered == x;
    }

    function check_reverse(uint256 seed, uint256 y) external pure {
        assert(SlothVDF.verify(y, seed, P, 1) == _accepts(seed, y));
    }

    // Split the symbolic input into the ten nonzero residues. This lets
    // Halmos evaluate the actual MULMOD opcodes concretely on every branch.
    // The table lists the inverse of the signed-square map with mask 3.
    function check_smallRound(uint8 seed) external view {
        require(seed > 0 && seed < 11);
        if (seed == 1) _round(1, 3);
        else if (seed == 2) _round(2, 10);
        else if (seed == 3) _round(3, 6);
        else if (seed == 4) _round(4, 9);
        else if (seed == 5) _round(5, 7);
        else if (seed == 6) _round(6, 4);
        else if (seed == 7) _round(7, 2);
        else if (seed == 8) _round(8, 5);
        else if (seed == 9) _round(9, 1);
        else _round(10, 8);
    }

    function _round(uint256 seed, uint256 expected) private view {
        (bool ok, bytes memory ret) = address(this).staticcall(abi.encodeCall(this.compute, (seed, 11, 1)));
        assert(ok && abi.decode(ret, (uint256)) == expected);
        assert(SlothVDF.verify(expected, seed, 11, 1));
        assert(!SlothVDF.verify(11 - expected, seed, 11, 1));
    }

    function check_constructor(uint256 n, bytes32 commitment) external {
        vm.roll(100);
        bool valid = 1 <= n && n <= 10_000 && commitment != 0;
        try new RandomVDFv2(n, commitment) returns (RandomVDFv2 draw) {
            assert(valid);
            assert(draw.iterations() == n && draw.commitment() == commitment && draw.seedBlock() == 101);
            assert(draw.seed() == 0 && draw.proof() == 0 && !draw.expired() && !draw.proven());
        } catch (bytes memory err) {
            assert(!valid);
            bytes4 reason = (n == 0 || n > 10_000)
                ? RandomVDFv2.InvalidIterations.selector
                : RandomVDFv2.InvalidCommitment.selector;
            assert(bytes4(err) == reason);
        }
    }

    function _draw(uint64 height) private returns (RandomVDFv2 draw) {
        vm.roll(100);
        draw = new RandomVDFv2(1, COMMITMENT);
        vm.roll(height);
    }

    function check_beforeFinalization(uint64 height, uint256 candidate) external {
        require(height >= 100);
        RandomVDFv2 draw = _draw(height);
        assert(draw.expired() == (height > 357));
        (bool ok, bytes memory err) = address(draw).call(abi.encodeCall(draw.prove, (candidate)));
        bytes4 reason = height > 357 ? RandomVDFv2.SeedExpired.selector : RandomVDFv2.SeedNotReady.selector;
        assert(!ok && bytes4(err) == reason);
        assert(draw.seed() == 0 && !draw.proven() && draw.proof() == 0);
    }

    function check_finalization(uint64 height) external {
        require(height >= 100);
        RandomVDFv2 draw = _draw(height);
        bytes32 entropy = blockhash(101);
        (bool ok, bytes memory err) = address(draw).call(abi.encodeCall(draw.finalizeSeed, ()));
        assert(ok == (102 <= height && height <= 357 && entropy != 0));
        assert(draw.proof() == 0);
        if (ok) {
            uint256 digest =
                uint256(keccak256(abi.encode(address(draw), block.chainid, COMMITMENT, uint256(101), entropy)));
            uint256 expected = 1 + digest % (P - 1);
            assert(draw.seed() == expected && !draw.expired());
            vm.roll(358);
            (ok, err) = address(draw).call(abi.encodeCall(draw.finalizeSeed, ()));
            assert(!ok && bytes4(err) == RandomVDFv2.SeedAlreadyFinalized.selector);
            assert(draw.seed() == expected && !draw.expired());
        } else {
            bytes4 reason = height > 357 ? RandomVDFv2.SeedExpired.selector : RandomVDFv2.SeedNotReady.selector;
            assert(bytes4(err) == reason && draw.seed() == 0);
        }
    }

    // Start at the finalized state. This separates settlement from finding
    // a hash preimage, while still calling the production runtime unchanged.
    function check_submission(uint256 seed, uint256 candidate) external {
        require(seed > 0 && seed < P);
        RandomVDFv2 draw = _draw(358);
        vm.store(address(draw), bytes32(0), bytes32(seed));
        assert(draw.seed() == seed && !draw.proven() && !draw.expired());
        (bool ok, bytes memory err) = address(draw).call(abi.encodeCall(draw.prove, (candidate)));
        assert(ok == _accepts(seed, candidate));
        if (!ok) assert(bytes4(err) == RandomVDFv2.InvalidProof.selector);
        assert(draw.proof() == (ok ? candidate : 0));
        assert(draw.proven() == ok && draw.seed() == seed);
    }

    // Exercise both signs of the documented example proof and all possible
    // retries, including settlement after the finalization deadline.
    function check_settlement(uint64 height, uint256 retry) external {
        require(height >= 102);
        RandomVDFv2 draw = _draw(height);
        uint256 y = 0xfb7ea9e339f63a9ea5032b9f9da3122c7e5e8e1799561e55e4b492d677d0a3d1;
        vm.store(address(draw), bytes32(0), bytes32(uint256(123456789)));
        assert(draw.seed() == 123456789 && !draw.proven());
        (bool ok, bytes memory err) = address(draw).call(abi.encodeCall(draw.prove, (P - y)));
        assert(!ok && bytes4(err) == RandomVDFv2.InvalidProof.selector && draw.proof() == 0);
        (ok,) = address(draw).call(abi.encodeCall(draw.prove, (y)));
        assert(ok && draw.proof() == y && draw.proven() && !draw.expired());
        (ok, err) = address(draw).call(abi.encodeCall(draw.prove, (retry)));
        assert(!ok && bytes4(err) == RandomVDFv2.AlreadyProven.selector);
        assert(draw.proof() == y && draw.seed() == 123456789);
    }
}
