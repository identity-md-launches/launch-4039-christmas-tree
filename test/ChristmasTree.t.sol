// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ChristmasTree} from "../src/ChristmasTree.sol";
import {TestBase, Vm} from "./TestBase.sol";

interface IAdminProbe {
    function mint(address to, uint256 amount) external;
    function burnFrom(address from, uint256 amount) external;
    function pause() external;
}

contract ChristmasTreeTest is TestBase {
    ChristmasTree private tree;

    function setUp() public {
        tree = new ChristmasTree();
    }

    function testMetadataAndInitialBalances() public view {
        assert(keccak256(bytes(tree.name())) == keccak256("Christmas Tree"));
        assert(keccak256(bytes(tree.symbol())) == keccak256("TREE"));
        assert(tree.decimals() == 18);
        assert(tree.totalSupply() == SUPPLY);
        assert(tree.balanceOf(address(this)) == SUPPLY);
        assert(tree.balanceOf(address(tree)) == 0);
        assert(tree.balanceOf(address(0)) == 0);
    }

    function testCreate2IssuesExactlyOneMintToDeployingContract() public {
        vm.recordLogs();
        ChristmasTree fresh = new ChristmasTree{salt: keccak256("TREE")}();
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assert(logs.length == 1 && logs[0].emitter == address(fresh));
        assert(logs[0].topics.length == 3);
        assert(logs[0].topics[0] == IERC20.Transfer.selector);
        assert(logs[0].topics[1] == bytes32(0));
        assert(logs[0].topics[2] == bytes32(uint256(uint160(address(this)))));
        assert(abi.decode(logs[0].data, (uint256)) == SUPPLY);
        assert(fresh.totalSupply() == SUPPLY && fresh.balanceOf(address(this)) == SUPPLY);
    }

    function testLaunchSplitClaimAndTradingTransfersAreExact() public {
        address distributor = address(0xD157);
        address manager = address(0x9001);
        assert(tree.transfer(distributor, 100_000_000e18));
        assert(tree.transfer(manager, 800_000_000e18));
        assert(tree.transfer(ALICE, 100_000_000e18));
        assert(tree.balanceOf(address(this)) == 0);
        assert(tree.balanceOf(ALICE) == 100_000_000e18);
        assert(tree.balanceOf(distributor) == 100_000_000e18);
        assert(tree.balanceOf(manager) == 800_000_000e18);

        vm.prank(distributor);
        assert(tree.transfer(BOB, 100_000_000e18));
        assert(tree.balanceOf(distributor) == 0 && tree.balanceOf(BOB) == 100_000_000e18);

        uint256 bought = 13e18 + 1;
        vm.prank(manager);
        assert(tree.transfer(CAROL, bought));
        assert(tree.balanceOf(CAROL) == bought && tree.balanceOf(manager) == 800_000_000e18 - bought);
        vm.prank(CAROL);
        assert(tree.transfer(manager, bought));
        assert(tree.balanceOf(CAROL) == 0 && tree.balanceOf(manager) == 800_000_000e18);
        assert(tree.totalSupply() == SUPPLY);
    }

    function testDeployerCannotMintPauseOrConfiscate() public {
        assert(tree.transfer(ALICE, 7));
        IAdminProbe probe = IAdminProbe(address(tree));
        vm.expectRevert("");
        probe.mint(address(this), 1);
        vm.expectRevert("");
        vm.prank(BOB);
        probe.mint(BOB, 1);
        vm.expectRevert("");
        probe.burnFrom(ALICE, 1);
        vm.expectRevert("");
        probe.pause();
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(this), 0, 1));
        tree.transferFrom(ALICE, address(this), 1);
        vm.prank(ALICE);
        assert(tree.transfer(BOB, 7));
        assert(tree.balanceOf(BOB) == 7 && tree.totalSupply() == SUPPLY);
    }

    function testZeroAndSelfTransfersEmitWithoutChangingBalances() public {
        vm.expectEmit(true, true, false, true, address(tree));
        emit IERC20.Transfer(ALICE, BOB, 0);
        vm.prank(ALICE);
        assert(tree.transfer(BOB, 0));
        vm.expectEmit(true, true, false, true, address(tree));
        emit IERC20.Transfer(address(this), address(this), SUPPLY);
        assert(tree.transfer(address(this), SUPPLY));
        assert(tree.balanceOf(ALICE) == 0 && tree.balanceOf(BOB) == 0);
        assert(tree.balanceOf(address(this)) == SUPPLY);
    }

    function testRejectsZeroAddressesAndPreservesAllowance() public {
        bytes memory badReceiver = abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0));
        vm.expectRevert(badReceiver);
        tree.transfer(address(0), 1);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        tree.approve(address(0), 1);
        // transferFrom checks the allowance owner before it moves any balance.
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidApprover.selector, address(0)));
        tree.transferFrom(address(0), ALICE, 0);
        assert(tree.approve(BOB, 1));
        vm.expectRevert(badReceiver);
        vm.prank(BOB);
        tree.transferFrom(address(this), address(0), 1);
        assert(tree.allowance(address(this), BOB) == 1);
        assert(tree.totalSupply() == SUPPLY && tree.balanceOf(address(this)) == SUPPLY);
    }

    function testOverdraftRevertsEvenWithEnoughAllowance() public {
        uint256 over = SUPPLY + 1;
        bytes memory reason =
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), SUPPLY, over);
        vm.expectRevert(reason);
        tree.transfer(ALICE, over);
        assert(tree.approve(BOB, over));
        vm.expectRevert(reason);
        vm.prank(BOB);
        tree.transferFrom(address(this), ALICE, over);
        assert(tree.allowance(address(this), BOB) == over);
        assert(tree.balanceOf(address(this)) == SUPPLY && tree.balanceOf(ALICE) == 0);
    }

    function testApprovalReplacementRevocationAndUnlimitedSpending() public {
        assert(tree.approve(BOB, 2));
        vm.expectEmit(true, true, false, true, address(tree));
        emit IERC20.Approval(address(this), BOB, type(uint256).max);
        assert(tree.approve(BOB, type(uint256).max));
        vm.prank(BOB);
        assert(tree.transferFrom(address(this), ALICE, 3));
        assert(tree.allowance(address(this), BOB) == type(uint256).max);
        assert(tree.approve(BOB, 0));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 0, 1));
        vm.prank(BOB);
        tree.transferFrom(address(this), ALICE, 1);
        assert(tree.allowance(address(this), BOB) == 0 && tree.balanceOf(ALICE) == 3);
    }

    function testFuzzTransferExactAmount(address recipient, uint256 raw) public {
        vm.assume(recipient != address(0) && recipient != address(this));
        uint256 amount = raw % (SUPPLY + 1);
        vm.expectEmit(true, true, false, true, address(tree));
        emit IERC20.Transfer(address(this), recipient, amount);
        assert(tree.transfer(recipient, amount));
        assert(tree.balanceOf(address(this)) == SUPPLY - amount);
        assert(tree.balanceOf(recipient) == amount && tree.totalSupply() == SUPPLY);
    }

    function testFuzzOnlyApprovedSpenderCanUseFiniteAllowance(uint256 rawLimit, uint256 rawSpend) public {
        uint256 limit = rawLimit % (SUPPLY + 1);
        uint256 amount = rawSpend % (limit + 1);
        assert(tree.approve(BOB, limit));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, CAROL, 0, 1));
        vm.prank(CAROL);
        tree.transferFrom(address(this), ALICE, 1);
        vm.prank(BOB);
        assert(tree.transferFrom(address(this), ALICE, amount));
        uint256 left = limit - amount;
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, left, left + 1));
        vm.prank(BOB);
        tree.transferFrom(address(this), ALICE, left + 1);
        assert(tree.allowance(address(this), BOB) == left);
        assert(tree.balanceOf(ALICE) == amount && tree.balanceOf(address(this)) == SUPPLY - amount);
        assert(tree.totalSupply() == SUPPLY);
    }
}
