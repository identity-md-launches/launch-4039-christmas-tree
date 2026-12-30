# TREE implementation review

This local review covers `ChristmasTree` and its imported ERC-20 code.
Independent launch review and admission remain with IMD.

## Findings and disposition

- **Supply and authority.** The only issuance is the constructor's call to
  `_mint(msg.sender, SUPPLY)`. The compiled ABI has nine ERC-20 and metadata
  methods, with no external mint, burn, admin or upgrade path. The CREATE2
  test checks the sole mint log, its recipient, and the deployer's balance.
- **Transfer accounting.** The contract inherits OpenZeppelin's unmodified
  balance and allowance checks. A delegated transfer that fails after an
  allowance deduction reverts that deduction. Tests cover overdrafts, invalid
  recipients, unauthorized calls, self-transfers and zero amounts.
- **Test correction.** For `transferFrom(address(0), recipient, 0)`, the
  allowance update rejects the zero owner with `ERC20InvalidApprover` before
  the transfer checks the sender. Corrected the test's expected error and
  reran the suite. No production change was needed.
- **Holder responsibility.** Approvals can be spent before a replacement
  transaction lands. Maximum allowances remain valid until changed. The
  README explains revocation and the absence of a recovery role.

## Verification

- Solidity 0.8.26 produced 2,601 bytes of creation code and 1,710 bytes of
  runtime. Checked for unresolved library links and scanned runtime instructions,
  skipping PUSH data. No external call, contract creation or self-destruct
  instructions were present.
- Offline build, formatting check and all 11 tests passed with the assignment
  seed listed in the README. Both fuzz tests also passed 10,000 cases each
  with seed `0x20261230`. The invariant exercised 128 sequences of 64 calls
  with zero reverts, checking the fixed supply and sum of three holders'
  balances after transfers, approvals and delegated spending.
- Slither reported zero high or medium findings. Mythril was not run.

The launch test models the factory, distributor and manager with local accounts
and checks the TREE amounts on each transfer. The network's protected suite
requires the resolved launch and its own factory and Uniswap v4 harness.
Actual pool initialization, liquidity settlement, swaps and explorer verification
remain launch checks. No fork, deployment or signed transaction was used.
