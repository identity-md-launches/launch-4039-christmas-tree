// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ChristmasTree} from "../src/ChristmasTree.sol";
import {TestBase, Vm} from "./TestBase.sol";

/// forge-config: default.fuzz.runs = 1000
contract ChristmasTreeEdgesTest is TestBase {
    uint256 private constant MAX = type(uint256).max;
    ChristmasTree private tree;

    function setUp() public {
        tree = new ChristmasTree();
    }

    function testEachDeploymentMintsToItsOwnCreator() public {
        assert(tree.transfer(ALICE, 1));
        assert(tree.approve(BOB, MAX));

        vm.prank(ALICE);
        ChristmasTree other = new ChristmasTree();
        assert(other.totalSupply() == SUPPLY);
        assert(other.balanceOf(ALICE) == SUPPLY);
        assert(other.balanceOf(address(this)) == 0);
        assert(other.allowance(address(this), BOB) == 0);

        vm.prank(ALICE);
        assert(other.transfer(BOB, SUPPLY));
        assert(other.balanceOf(BOB) == SUPPLY && other.balanceOf(ALICE) == 0);
        assert(tree.balanceOf(BOB) == 0 && tree.balanceOf(ALICE) == 1);
        assert(tree.balanceOf(address(this)) == SUPPLY - 1 && tree.totalSupply() == SUPPLY);
        assert(tree.allowance(address(this), BOB) == MAX);
    }

    function testZeroSenderCannotMintByTransferOrGrantApproval() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSender.selector, address(0)));
        vm.prank(address(0));
        tree.transfer(ALICE, 1);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidApprover.selector, address(0)));
        vm.prank(address(0));
        tree.approve(ALICE, MAX);
        assert(tree.balanceOf(ALICE) == 0 && tree.allowance(address(0), ALICE) == 0);
        assert(tree.totalSupply() == SUPPLY && tree.balanceOf(address(this)) == SUPPLY);
    }

    function testZeroAmountStillRejectsInvalidAddresses() public {
        bytes memory badReceiver = abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0));
        vm.expectRevert(badReceiver);
        tree.transfer(address(0), 0);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        tree.approve(address(0), 0);

        assert(tree.approve(BOB, MAX));
        vm.expectRevert(badReceiver);
        vm.prank(BOB);
        tree.transferFrom(address(this), address(0), 0);
        assert(tree.allowance(address(this), BOB) == MAX);
        assert(tree.balanceOf(address(0)) == 0 && tree.balanceOf(address(this)) == SUPPLY);
    }

    function testZeroDelegatedTransferNeedsNeitherFundsNorAllowance() public {
        vm.expectEmit(true, true, false, true, address(tree));
        emit IERC20.Transfer(ALICE, CAROL, 0);
        vm.prank(BOB);
        assert(tree.transferFrom(ALICE, CAROL, 0));
        assert(tree.balanceOf(ALICE) == 0 && tree.balanceOf(CAROL) == 0);
        assert(tree.allowance(ALICE, BOB) == 0);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 0, 1));
        vm.prank(BOB);
        tree.transferFrom(ALICE, CAROL, 1);
    }

    function testDelegatedSelfTransferChecksFundsAndConsumesAllowance() public {
        assert(tree.transfer(ALICE, 1));
        vm.prank(ALICE);
        assert(tree.approve(BOB, 2));
        bytes memory overdraft = abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, 1, 2);
        vm.expectRevert(overdraft);
        vm.prank(ALICE);
        tree.transfer(ALICE, 2);
        vm.expectRevert(overdraft);
        vm.prank(BOB);
        tree.transferFrom(ALICE, ALICE, 2);
        assert(tree.allowance(ALICE, BOB) == 2);

        vm.expectEmit(true, true, false, true, address(tree));
        emit IERC20.Transfer(ALICE, ALICE, 1);
        vm.prank(BOB);
        assert(tree.transferFrom(ALICE, ALICE, 1));
        assert(tree.balanceOf(ALICE) == 1 && tree.balanceOf(BOB) == 0);
        assert(tree.allowance(ALICE, BOB) == 1 && tree.totalSupply() == SUPPLY);
    }

    function testReplacingPartiallySpentApprovalLeavesOtherSpendersAlone() public {
        assert(tree.approve(BOB, 10));
        assert(tree.approve(CAROL, 1));
        vm.prank(BOB);
        assert(tree.transferFrom(address(this), ALICE, 3));
        assert(tree.allowance(address(this), BOB) == 7);

        vm.expectEmit(true, true, false, true, address(tree));
        emit IERC20.Approval(address(this), BOB, 2);
        assert(tree.approve(BOB, 2));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 2, 3));
        vm.prank(BOB);
        tree.transferFrom(address(this), ALICE, 3);

        vm.expectEmit(true, true, false, true, address(tree));
        emit IERC20.Approval(address(this), BOB, 0);
        assert(tree.approve(BOB, 0));
        assert(tree.allowance(address(this), CAROL) == 1);
        vm.prank(CAROL);
        assert(tree.transferFrom(address(this), ALICE, 1));
        assert(tree.allowance(address(this), BOB) == 0 && tree.allowance(address(this), CAROL) == 0);
        assert(tree.balanceOf(ALICE) == 4 && tree.balanceOf(address(this)) == SUPPLY - 4);
    }

    function testOnlyMaximumAllowanceIsUnlimited() public {
        assert(tree.approve(BOB, MAX - 1));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, MAX - 1, MAX));
        vm.prank(BOB);
        tree.transferFrom(address(this), ALICE, MAX);
        vm.prank(BOB);
        assert(tree.transferFrom(address(this), ALICE, SUPPLY));
        assert(tree.allowance(address(this), BOB) == MAX - 1 - SUPPLY);

        vm.prank(ALICE);
        assert(tree.approve(BOB, MAX));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, SUPPLY, MAX));
        vm.prank(BOB);
        tree.transferFrom(ALICE, address(this), MAX);
        vm.prank(BOB);
        assert(tree.transferFrom(ALICE, address(this), SUPPLY));
        assert(tree.allowance(ALICE, BOB) == MAX);
        assert(tree.allowance(address(this), BOB) == MAX - 1 - SUPPLY);
        assert(tree.balanceOf(address(this)) == SUPPLY && tree.balanceOf(ALICE) == 0);
        assert(tree.totalSupply() == SUPPLY);
    }

    function testFuzzOverdraftCanBeRetriedAfterTopUp(uint256 rawAmount, uint256 rawFunds) public {
        uint256 amount = 1 + rawAmount % SUPPLY;
        uint256 funds = rawFunds % amount;
        assert(tree.transfer(ALICE, funds));
        vm.prank(ALICE);
        assert(tree.approve(BOB, amount));

        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, funds, amount));
        vm.prank(BOB);
        tree.transferFrom(ALICE, CAROL, amount);
        assert(tree.allowance(ALICE, BOB) == amount);
        assert(tree.balanceOf(ALICE) == funds && tree.balanceOf(CAROL) == 0);

        assert(tree.transfer(ALICE, amount - funds));
        vm.recordLogs();
        vm.prank(BOB);
        assert(tree.transferFrom(ALICE, CAROL, amount));
        // Spending a finite allowance emits just the owner's Transfer, with no second Approval.
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assert(logs.length == 1 && logs[0].emitter == address(tree));
        assert(logs[0].topics.length == 3 && logs[0].topics[0] == IERC20.Transfer.selector);
        assert(logs[0].topics[1] == bytes32(uint256(uint160(ALICE))));
        assert(logs[0].topics[2] == bytes32(uint256(uint160(CAROL))));
        assert(abi.decode(logs[0].data, (uint256)) == amount);
        assert(tree.allowance(ALICE, BOB) == 0);
        assert(tree.balanceOf(ALICE) == 0 && tree.balanceOf(CAROL) == amount);
        assert(tree.balanceOf(BOB) == 0 && tree.balanceOf(address(this)) == SUPPLY - amount);
    }

    function testFuzzReturningTokensCannotRestoreSpentApproval(uint256 rawLimit, uint256 rawPart) public {
        uint256 limit = 1 + rawLimit % SUPPLY;
        uint256 first = rawPart % (limit + 1);
        assert(tree.transfer(ALICE, limit));
        vm.prank(ALICE);
        assert(tree.approve(BOB, limit));

        vm.prank(BOB);
        assert(tree.transferFrom(ALICE, CAROL, first));
        assert(tree.allowance(ALICE, BOB) == limit - first);
        vm.prank(BOB);
        assert(tree.transferFrom(ALICE, CAROL, limit - first));
        assert(tree.balanceOf(ALICE) == 0 && tree.balanceOf(CAROL) == limit);
        assert(tree.allowance(ALICE, BOB) == 0);

        vm.prank(CAROL);
        assert(tree.transfer(ALICE, limit));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 0, 1));
        vm.prank(BOB);
        tree.transferFrom(ALICE, BOB, 1);
        assert(tree.allowance(ALICE, BOB) == 0);
        assert(tree.balanceOf(ALICE) == limit && tree.balanceOf(BOB) == 0 && tree.balanceOf(CAROL) == 0);
        assert(tree.balanceOf(address(this)) == SUPPLY - limit && tree.totalSupply() == SUPPLY);
    }
}
