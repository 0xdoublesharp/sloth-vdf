// SPDX-License-Identifier: MIT
pragma solidity >=0.8.19 <0.10.0;

import {SlothVDF} from '../SlothVDF.sol';

/// @notice One committed draw per deployment. Anyone may finalize the seed and submit its unique proof.
/// @dev The application must bind this address and the committed choices before the target block.
///      Missing the block hash window permanently expires this draw. Block producers can influence the hash.
contract RandomVDFv2 {
    uint256 public constant prime = 2 ** 256 - 189;
    // Bound the linear verifier to the example's 3M gas budget. Recheck on the intended chain.
    uint256 public constant MAX_ITERATIONS = 10_000;
    uint256 public immutable iterations;
    bytes32 public immutable commitment;
    uint256 public immutable seedBlock;

    uint256 public seed;
    uint256 public proof;

    error InvalidCommitment();
    error InvalidIterations();
    error SeedNotReady();
    error SeedExpired();
    error SeedAlreadyFinalized();
    error InvalidProof();
    error AlreadyProven();

    constructor(uint256 _iterations, bytes32 _commitment) {
        if (_iterations == 0 || _iterations > MAX_ITERATIONS) revert InvalidIterations();
        if (_commitment == bytes32(0)) revert InvalidCommitment();
        iterations = _iterations;
        commitment = _commitment;
        seedBlock = block.number + 1;
    }

    function expired() public view returns (bool) {
        return seed == 0 && block.number > seedBlock + 256;
    }

    function finalizeSeed() external {
        if (seed != 0) revert SeedAlreadyFinalized();
        if (block.number <= seedBlock) revert SeedNotReady();
        if (expired()) revert SeedExpired();
        bytes32 entropy = blockhash(seedBlock);
        if (entropy == bytes32(0)) revert SeedNotReady();
        seed = 1 + uint256(keccak256(abi.encode(address(this), block.chainid, commitment, seedBlock, entropy)))
            % (prime - 1);
    }

    function proven() public view returns (bool) {
        // Zero is never a canonical proof.
        return proof != 0;
    }

    function prove(uint256 _proof) external {
        if (proven()) revert AlreadyProven();
        uint256 finalized = seed;
        if (finalized == 0) {
            if (expired()) revert SeedExpired();
            revert SeedNotReady();
        }
        if (!SlothVDF.verify(_proof, finalized, prime, iterations)) revert InvalidProof();
        proof = _proof;
    }
}
