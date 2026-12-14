// SPDX-License-Identifier: MIT
pragma solidity >=0.8.19 <0.10.0;

import {Test} from 'forge-std/Test.sol';
import {RandomVDFv2} from '../../contracts/examples/RandomVDFv2.sol';
import {SlothReference} from './helpers/SlothReference.sol';

contract RandomVDFv2Test is Test {
    RandomVDFv2 app;
    uint256 constant PRIME = 2 ** 256 - 189;
    bytes32 constant ENTROPY = keccak256('future block');
    bytes32 constant COMMITMENT = keccak256('locked draw and choices');
    address constant ALICE = address(0xA11CE);
    address constant BOB = address(0xB0B);

    function setUp() public {
        vm.roll(100);
        app = new RandomVDFv2(3, COMMITMENT);
    }

    function _seed(RandomVDFv2 draw, bytes32 entropy) private view returns (uint256) {
        return 1
            + uint256(keccak256(abi.encode(address(draw), block.chainid, draw.commitment(), draw.seedBlock(), entropy)))
            % (PRIME - 1);
    }

    function test_DeploymentLocksOneDraw() public {
        assertEq(app.prime(), PRIME);
        assertEq(app.iterations(), 3);
        assertEq(app.commitment(), COMMITMENT);
        assertEq(app.seedBlock(), 101);
        assertEq(app.seed(), 0);
        assertEq(app.proof(), 0);
        assertFalse(app.proven());
        assertFalse(app.expired());

        assertEq((new RandomVDFv2(1, COMMITMENT)).iterations(), 1);
        uint256 max = app.MAX_ITERATIONS();
        assertEq((new RandomVDFv2(max, COMMITMENT)).iterations(), max);
    }

    function test_RejectsZeroIterations() public {
        vm.expectRevert(RandomVDFv2.InvalidIterations.selector);
        new RandomVDFv2(0, COMMITMENT);
    }

    function test_RejectsExcessiveIterations() public {
        uint256 max = app.MAX_ITERATIONS();
        vm.expectRevert(RandomVDFv2.InvalidIterations.selector);
        new RandomVDFv2(max + 1, COMMITMENT);
    }

    function test_RejectsEmptyCommitment() public {
        vm.expectRevert(RandomVDFv2.InvalidCommitment.selector);
        new RandomVDFv2(3, bytes32(0));
    }

    function test_RequiresCompletedTargetAndAvailableHash() public {
        uint256 target = app.seedBlock();
        vm.expectRevert(RandomVDFv2.SeedNotReady.selector);
        app.finalizeSeed();
        vm.roll(target);
        vm.expectRevert(RandomVDFv2.SeedNotReady.selector);
        app.finalizeSeed();
        vm.roll(target + 1);
        vm.setBlockhash(target, bytes32(0));
        vm.expectRevert(RandomVDFv2.SeedNotReady.selector);
        app.finalizeSeed();
        vm.expectRevert(RandomVDFv2.SeedNotReady.selector);
        app.prove(1);
    }

    function test_UnclaimedDrawExpiresPermanentlyEvenWithKnownProof() public {
        uint256 target = app.seedBlock();
        vm.roll(target + 1);
        vm.setBlockhash(target, ENTROPY);
        uint256 withheld = SlothReference.compute(_seed(app, ENTROPY), PRIME, 3);
        vm.roll(target + 256);
        assertFalse(app.expired());
        vm.roll(target + 257);
        assertTrue(app.expired());
        vm.expectRevert(RandomVDFv2.SeedExpired.selector);
        app.finalizeSeed();
        vm.expectRevert(RandomVDFv2.SeedExpired.selector);
        app.prove(withheld);
        (bool restarted,) = address(app).call(abi.encodeWithSignature('createSeed()'));
        assertFalse(restarted);
        assertEq(app.seedBlock(), target);
        assertEq(app.seed(), 0);
        assertFalse(app.proven());
    }

    function test_AnyoneCanFinalizeAtDeadlineAndAnotherAccountCanProveLater() public {
        uint256 target = app.seedBlock();
        vm.roll(target + 256);
        vm.setBlockhash(target, ENTROPY);
        vm.prank(ALICE);
        app.finalizeSeed();
        assertEq(app.seed(), _seed(app, ENTROPY));
        vm.roll(target + 1000);
        assertFalse(app.expired());
        vm.expectRevert(RandomVDFv2.SeedAlreadyFinalized.selector);
        app.finalizeSeed();
        uint256 result = SlothReference.compute(app.seed(), PRIME, 3);
        vm.prank(BOB);
        app.prove(result);
        assertEq(app.proof(), result);
        assertTrue(app.proven());
        vm.expectRevert(RandomVDFv2.AlreadyProven.selector);
        app.prove(result);
    }

    function test_RejectsOtherDrawAndNoncanonicalProofs() public {
        RandomVDFv2 other = new RandomVDFv2(3, COMMITMENT);
        uint256 target = app.seedBlock();
        vm.roll(target + 1);
        vm.setBlockhash(target, ENTROPY);
        app.finalizeSeed();
        other.finalizeSeed();
        assertNotEq(app.seed(), other.seed());
        uint256 otherProof = SlothReference.compute(other.seed(), PRIME, 3);
        vm.expectRevert(RandomVDFv2.InvalidProof.selector);
        app.prove(otherProof);
        vm.expectRevert(RandomVDFv2.InvalidProof.selector);
        app.prove(0);
        vm.expectRevert(RandomVDFv2.InvalidProof.selector);
        app.prove(PRIME);
        assertFalse(app.proven());
    }

    function test_DoesNotAcceptEth() public {
        vm.deal(ALICE, 1 ether);
        vm.prank(ALICE);
        (bool success,) = address(app).call{value: 1}(abi.encodeCall(app.finalizeSeed, ()));
        assertFalse(success);
        assertEq(address(app).balance, 0);
    }

    function testFuzz_SharedSeedAndProof(address finalizer, address prover, bytes32 entropy, uint8 wait) public {
        vm.assume(entropy != bytes32(0));
        uint256 target = app.seedBlock();
        vm.roll(target + 1 + uint256(wait));
        vm.setBlockhash(target, entropy);
        uint256 expected = _seed(app, entropy);
        vm.prank(finalizer);
        app.finalizeSeed();
        assertEq(app.seed(), expected);
        uint256 result = SlothReference.compute(expected, PRIME, 3);
        vm.prank(prover);
        app.prove(result);
        assertEq(app.proof(), result);
        assertTrue(app.proven());
    }
}
