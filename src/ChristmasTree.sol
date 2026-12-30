// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice Fixed supply of one billion TREE, issued once to the deploying account.
contract ChristmasTree is ERC20 {
    uint256 private constant SUPPLY = 1_000_000_000 * 10 ** 18;

    constructor() ERC20("Christmas Tree", "TREE") {
        _mint(msg.sender, SUPPLY);
    }
}
