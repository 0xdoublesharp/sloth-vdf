// SPDX-License-Identifier: MIT
pragma solidity >=0.8.19 <0.10.0;

import {SlothVDF} from '../../contracts/SlothVDF.sol';

interface VectorFiles {
    function readFileBinary(string calldata path) external view returns (bytes memory);
    function envUint(string calldata name) external view returns (uint256);
}

contract Differential {
    VectorFiles private constant VM = VectorFiles(address(uint160(uint256(keccak256('hevm cheat code')))));

    struct Row {
        uint256 seed;
        uint256 prime;
        uint256 rounds;
        uint256 proof;
        uint256 wrong;
    }

    error ComputeMismatch(uint256 index, uint256 seed, uint256 prime, uint256 rounds, uint256 expected, uint256 actual);
    error AcceptanceMismatch(uint256 index, uint256 seed, uint256 prime, uint256 rounds, uint256 candidate);

    function test_pythonVectors() external view {
        bytes memory data = VM.readFileBinary('vectors.bin');
        uint256 count = VM.envUint('SLOTH_DIFFERENTIAL_COUNT');
        uint256 size = 5 * 32;
        require(count > 0 && data.length == count * size, 'Incomplete vectors');
        for (uint256 i; i < count; ++i) {
            Row memory row;
            // All five fields are fixed-width words. The length check above
            // bounds this read-only view and avoids a second 16 MB allocation.
            assembly ('memory-safe') {
                row := add(add(data, 32), mul(i, size))
            }
            uint256 result = SlothVDF.compute(row.seed, row.prime, row.rounds);
            if (result != row.proof) {
                revert ComputeMismatch(i, row.seed, row.prime, row.rounds, row.proof, result);
            }
            if (!SlothVDF.verify(row.proof, row.seed, row.prime, row.rounds)) {
                revert AcceptanceMismatch(i, row.seed, row.prime, row.rounds, row.proof);
            }
            if (SlothVDF.verify(row.wrong, row.seed, row.prime, row.rounds)) {
                revert AcceptanceMismatch(i, row.seed, row.prime, row.rounds, row.wrong);
            }
        }
    }
}
