// SPDX-License-Identifier: MIT
pragma solidity >=0.8.19 <0.10.0;

import {Test} from 'forge-std/Test.sol';
import {StdInvariant} from 'forge-std/StdInvariant.sol';
import {RandomVDFv2} from '../../contracts/examples/RandomVDFv2.sol';
import {SlothReference} from './helpers/SlothReference.sol';

contract RandomVDFHandler is Test {
    uint256 private constant PRIME = 2 ** 256 - 189;
    address[3] private actors = [address(0xA11CE), address(0xB0B), address(0xCA11)];
    RandomVDFv2 public app;
    bytes32 public commitment;
    uint256 public target;
    bytes32 private entropy;
    uint256 public seed;
    uint256 private expectedProof;
    uint256 public result;
    uint256 public completed;
    uint256 public finalizations;
    uint256 public rejected;

    constructor() {
        vm.roll(100);
        _deploy(keccak256('initial draw'));
    }

    function _deploy(bytes32 nextCommitment) private {
        commitment = nextCommitment == bytes32(0) ? bytes32(uint256(1)) : nextCommitment;
        target = vm.getBlockNumber() + 1;
        entropy = bytes32(0);
        seed = 0;
        expectedProof = 0;
        result = 0;
        app = new RandomVDFv2(3, commitment);
    }

    function expired() public view returns (bool) {
        return seed == 0 && vm.getBlockNumber() > target + 256;
    }

    function advance(uint16 rawBlocks, bytes32 nextEntropy) public {
        uint256 current = vm.getBlockNumber();
        uint256 next = current + bound(uint256(rawBlocks), 1, 300);
        // Once the target block finishes its hash is fixed, even when unavailable (zero).
        if (current <= target && next > target) entropy = nextEntropy;
        vm.roll(next);
    }

    function finalize(uint8 rawActor) public {
        uint256 current = vm.getBlockNumber();
        bool inWindow = current > target && current <= target + 256;
        bool allowed = inWindow && seed == 0 && entropy != bytes32(0);
        // Restore the same hash across isolated invariant calls, including rejected attempts.
        if (inWindow) vm.setBlockhash(target, entropy);
        vm.prank(actors[rawActor % 3]);
        (bool success,) = address(app).call(abi.encodeCall(app.finalizeSeed, ()));
        assertEq(success, allowed, 'finalize model');
        if (success) {
            seed = 1 + uint256(keccak256(abi.encode(address(app), block.chainid, commitment, target, entropy)))
                % (PRIME - 1);
            expectedProof = SlothReference.compute(seed, PRIME, 3);
            ++finalizations;
        } else {
            ++rejected;
        }
    }

    function prove(uint8 rawActor, bool correct, uint256 candidate) public {
        if (correct) candidate = expectedProof;
        bool allowed = seed != 0 && result == 0 && candidate == expectedProof;
        vm.prank(actors[rawActor % 3]);
        (bool success,) = address(app).call(abi.encodeCall(app.prove, (candidate)));
        assertEq(success, allowed, 'proof model');
        if (success) {
            result = candidate;
            ++completed;
        } else {
            ++rejected;
        }
    }

    function restart(bytes32 nextCommitment) public {
        // Only a fresh deployment can start another draw after either terminal state.
        if (result != 0 || expired()) _deploy(nextCommitment);
    }
}

contract RandomVDFInvariantTest is StdInvariant, Test {
    RandomVDFHandler handler;

    function setUp() public {
        handler = new RandomVDFHandler();
        targetContract(address(handler));
        bytes4[] memory selectors = new bytes4[](4);
        selectors[0] = handler.advance.selector;
        selectors[1] = handler.finalize.selector;
        selectors[2] = handler.prove.selector;
        selectors[3] = handler.restart.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
    }

    function invariant_ContractMatchesIndependentLifecycleModel() public view {
        RandomVDFv2 app = handler.app();
        assertEq(app.commitment(), handler.commitment());
        assertEq(app.seedBlock(), handler.target());
        assertEq(app.seed(), handler.seed());
        assertLt(app.seed(), app.prime());
        assertEq(app.expired(), handler.expired());
        assertEq(app.proven(), handler.result() != 0);
        assertEq(app.proof(), handler.result());
        assertEq(app.iterations(), 3);
        assertEq(app.prime(), 2 ** 256 - 189);
        assertEq(address(app).balance, 0);
    }

    function test_HandlerReachesAndChecksEveryLifecyclePhase() public {
        RandomVDFv2 first = handler.app();
        invariant_ContractMatchesIndependentLifecycleModel();
        handler.prove(1, false, 1);
        handler.advance(1, bytes32(0));
        handler.finalize(0); // The target block is still in progress.
        handler.advance(1, keccak256('entropy'));
        handler.finalize(0);
        handler.finalize(1);
        handler.prove(2, false, 0);
        invariant_ContractMatchesIndependentLifecycleModel();

        handler.advance(256, keccak256('later block'));
        handler.restart(keccak256('ignored'));
        assertEq(address(handler.app()), address(first));
        handler.prove(1, true, 0); // A different caller settles after the hash window.
        handler.prove(2, true, 0);
        handler.finalize(2);
        invariant_ContractMatchesIndependentLifecycleModel();
        assertTrue(first.proven());
        assertEq(handler.finalizations(), 1);
        assertEq(handler.completed(), 1);
        assertEq(handler.rejected(), 6);

        handler.restart(keccak256('second draw'));
        RandomVDFv2 second = handler.app();
        assertNotEq(address(second), address(first));
        handler.advance(2, bytes32(0));
        handler.finalize(1); // An unavailable block hash cannot supply entropy.
        handler.advance(255, keccak256('unrelated block'));
        assertFalse(second.expired());
        handler.advance(1, bytes32(0));
        handler.finalize(2);
        handler.prove(0, false, first.proof());
        invariant_ContractMatchesIndependentLifecycleModel();
        assertTrue(second.expired());
        assertEq(handler.rejected(), 9);

        handler.restart(keccak256('third draw'));
        assertNotEq(address(handler.app()), address(second));
        handler.advance(257, keccak256('last eligible block'));
        handler.finalize(2);
        assertEq(handler.finalizations(), 2);
        assertTrue(first.proven());
        assertTrue(second.expired());
        invariant_ContractMatchesIndependentLifecycleModel();
    }
}
