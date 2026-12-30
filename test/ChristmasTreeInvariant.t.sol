// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {ChristmasTree} from "../src/ChristmasTree.sol";
import {TestBase} from "./TestBase.sol";

/// @dev All operations stay within a closed set, so every unit must remain accounted for.
contract TreeHandler is TestBase {
    ChristmasTree private immutable tree;
    address[3] private actors = [ALICE, BOB, CAROL];
    mapping(address => uint256) private expectedBalance;
    mapping(address => mapping(address => uint256)) private expectedAllowance;

    constructor(ChristmasTree token) {
        tree = token;
        // Start from the intended distribution, independently of the token's getters.
        expectedBalance[ALICE] = SUPPLY / 10;
        expectedBalance[BOB] = SUPPLY / 10;
        expectedBalance[CAROL] = SUPPLY * 8 / 10;
    }

    function _amount(uint256 raw, uint256 available) private pure returns (uint256) {
        // Regularly empty an account or exhaust a finite allowance.
        if (raw > type(uint256).max / 2) return available;
        return raw % (available + 1);
    }

    function move(uint256 sender, uint256 recipient, uint256 raw) external {
        address from = actors[sender % actors.length];
        address to = actors[recipient % actors.length];
        uint256 amount = _amount(raw, expectedBalance[from]);
        vm.prank(from);
        assert(tree.transfer(to, amount));
        expectedBalance[from] -= amount;
        expectedBalance[to] += amount;
    }

    function authorize(uint256 holder, uint256 delegate, uint256 amount) external {
        address from = actors[holder % actors.length];
        address spender = actors[delegate % actors.length];
        vm.prank(from);
        assert(tree.approve(spender, amount));
        expectedAllowance[from][spender] = amount;
        assert(tree.allowance(from, spender) == amount);
    }

    function spend(uint256 holder, uint256 delegate, uint256 recipient, uint256 raw) external {
        address from = actors[holder % actors.length];
        address spender = actors[delegate % actors.length];
        address to = actors[recipient % actors.length];
        uint256 balance = expectedBalance[from];
        uint256 allowed = expectedAllowance[from][spender];
        uint256 available = allowed < balance ? allowed : balance;
        uint256 amount = _amount(raw, available);
        vm.prank(spender);
        assert(tree.transferFrom(from, to, amount));
        expectedBalance[from] -= amount;
        expectedBalance[to] += amount;
        if (allowed != type(uint256).max) expectedAllowance[from][spender] -= amount;
    }

    /// @dev The tighter limit determines the error. A rejected spend must leave the entire ledger intact.
    function overspend(uint256 holder, uint256 delegate, uint256 recipient) external {
        address from = actors[holder % actors.length];
        address spender = actors[delegate % actors.length];
        uint256 balance = expectedBalance[from];
        uint256 allowed = expectedAllowance[from][spender];
        uint256 amount = (allowed < balance ? allowed : balance) + 1;
        if (allowed <= balance) {
            vm.expectRevert(
                abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, spender, allowed, amount)
            );
        } else {
            vm.expectRevert(
                abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, from, balance, amount)
            );
        }
        vm.prank(spender);
        tree.transferFrom(from, actors[recipient % actors.length], amount);
    }

    function assertLedger() external view {
        for (uint256 i; i < actors.length; ++i) {
            address owner = actors[i];
            assert(tree.balanceOf(owner) == expectedBalance[owner]);
            for (uint256 j; j < actors.length; ++j) {
                address spender = actors[j];
                assert(tree.allowance(owner, spender) == expectedAllowance[owner][spender]);
            }
        }
    }
}

/// forge-config: default.invariant.runs = 256
contract ChristmasTreeInvariantTest is TestBase {
    ChristmasTree private tree;
    TreeHandler private handler;

    function setUp() public {
        tree = new ChristmasTree();
        assert(tree.transfer(ALICE, SUPPLY / 10));
        assert(tree.transfer(BOB, SUPPLY / 10));
        assert(tree.transfer(CAROL, SUPPLY * 8 / 10));
        handler = new TreeHandler(tree);
        // Enable both kinds of delegated spend from the first step of a sequence.
        handler.authorize(0, 1, SUPPLY / 20);
        handler.authorize(1, 2, type(uint256).max);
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

    function invariant_EveryBalanceAndAllowanceMatchesTheLedger() public view {
        handler.assertLedger();
    }

    /// @dev Conservation alone cannot tell whether a holder's tokens are still transferable.
    function afterInvariant() public {
        address[3] memory holders = [ALICE, BOB, CAROL];
        for (uint256 i; i < holders.length; ++i) {
            address holder = holders[i];
            uint256 amount = tree.balanceOf(holder);
            vm.prank(holder);
            assert(tree.transfer(address(this), amount));
            assert(tree.balanceOf(holder) == 0);
        }
        assert(tree.balanceOf(address(this)) == SUPPLY && tree.totalSupply() == SUPPLY);
    }
}
