// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ChristmasTree} from "../src/ChristmasTree.sol";
import {TestBase} from "./TestBase.sol";

/// @dev All operations stay within a closed set, so every unit must remain accounted for.
contract TreeHandler is TestBase {
    ChristmasTree private immutable tree;
    address[3] private actors = [ALICE, BOB, CAROL];

    constructor(ChristmasTree token) {
        tree = token;
    }

    function move(uint256 sender, uint256 recipient, uint256 raw) external {
        address from = actors[sender % actors.length];
        uint256 amount = raw % (tree.balanceOf(from) + 1);
        vm.prank(from);
        assert(tree.transfer(actors[recipient % actors.length], amount));
    }

    function authorize(uint256 holder, uint256 delegate, uint256 amount) external {
        address from = actors[holder % actors.length];
        address spender = actors[delegate % actors.length];
        vm.prank(from);
        assert(tree.approve(spender, amount));
        assert(tree.allowance(from, spender) == amount);
    }

    function spend(uint256 holder, uint256 delegate, uint256 recipient, uint256 raw) external {
        address from = actors[holder % actors.length];
        address spender = actors[delegate % actors.length];
        uint256 balance = tree.balanceOf(from);
        uint256 allowed = tree.allowance(from, spender);
        uint256 available = allowed < balance ? allowed : balance;
        uint256 amount = raw % (available + 1);
        vm.prank(spender);
        assert(tree.transferFrom(from, actors[recipient % actors.length], amount));
        assert(tree.allowance(from, spender) == (allowed == type(uint256).max ? allowed : allowed - amount));
    }
}

contract ChristmasTreeInvariantTest is TestBase {
    ChristmasTree private tree;
    TreeHandler private handler;

    function setUp() public {
        tree = new ChristmasTree();
        assert(tree.transfer(ALICE, SUPPLY / 10));
        assert(tree.transfer(BOB, SUPPLY / 10));
        assert(tree.transfer(CAROL, SUPPLY * 8 / 10));
        handler = new TreeHandler(tree);
    }

    function targetContracts() public view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    function invariantFixedSupplyAndConservedBalances() public view {
        assert(tree.totalSupply() == SUPPLY);
        assert(tree.balanceOf(ALICE) + tree.balanceOf(BOB) + tree.balanceOf(CAROL) == SUPPLY);
        assert(tree.balanceOf(address(this)) == 0 && tree.balanceOf(address(0)) == 0);
    }
}
