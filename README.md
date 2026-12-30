# Christmas Tree (TREE)

`src/ChristmasTree.sol:ChristmasTree` is a fixed-supply ERC-20. Its constructor
mints **1,000,000,000 TREE** to the immediate deployer (`msg.sender`) in one
`Transfer` from the zero address. At 18 decimals, the supply is
`1000000000000000000000000000` base units. The IMD factory receives all of it
when it creates the contract.

## Build and test offline

Run from the repository root with Foundry and Solidity 0.8.26 available locally.
The five required OpenZeppelin Contracts 5.4.0 source files and their MIT license
are included under `lib/openzeppelin-contracts/`. Tests use a small local
interface to Foundry cheatcodes. No dependency installation or RPC is required.

```sh
forge build --offline --sizes
forge test --offline --fuzz-seed 0xe663ac71e67adfee084ca7fd257d61d3992b51227d5766c9f94135bb831806ad
forge fmt --check
forge inspect src/ChristmasTree.sol:ChristmasTree abi
```

The build targets Cancun with 200 optimizer runs. It omits the metadata hash
and CBOR trailer. FFI and filesystem permissions are disabled.

## Interface and assumptions

- `name()`, `symbol()`, `decimals()` return `Christmas Tree`, `TREE`, and `18`.
  `totalSupply()`, `balanceOf(account)`, and `allowance(holder, spender)` return base units.
- `transfer(to, amount)` moves the full amount. Zero-value and self-transfers
  are valid and emit `Transfer`. Transfers have no fee, burn, or special recipients.
- `approve(spender, amount)` replaces the allowance and emits `Approval`.
  `transferFrom(from, to, amount)` uses the caller's allowance from `from`.
  Finite allowances decrease on use. The maximum uint256 stays unlimited.
  Read `allowance` for the remaining amount since spending emits no `Approval`.
- All three writes return `true` on success. Invalid zero addresses, insufficient
  balance, and insufficient allowance revert with ERC-20 custom errors.
  A failed transfer leaves balances and allowances unchanged.

## Deployment handoff

The IMD operator launches through `ProjectFactory.launchCustom` on Ethereum
(chain ID 1) after independent review and attestation. The manifest step should
use kind `custom_token`, contract `ChristmasTree`, empty constructor arguments
and an empty application contract list. The constructor is nonpayable. There
are no linked libraries or initialization calls. To inspect the creation code
locally, run `forge inspect src/ChristmasTree.sol:ChristmasTree bytecode`.

The factory handles distribution. The token treats all transfers alike.

| Factory allocation | TREE | Destination |
| --- | ---: | --- |
| Swarm, 10% | 100,000,000 | Launch MerkleDistributor, paid first |
| Pool budget, 80% | 800,000,000 | Single-sided liquidity via the Uniswap v4 PoolManager |
| Requester, 10% | 100,000,000 | `0xfa04f15c8c5b9c8d6b80c968dc0523365c623db3` |

The launch pairs TREE with IMD (`0xd34a99bc0f67ae1bbd63c660e6d0b0dd03e263b7`,
18 decimals). The pool fee is `12500` (1.25%) and tick spacing is `60`.
The launch uses `poolBps = 8000` and `initialMarketCapWei = 12035000000000000000000`
(12,035 IMD). The deployer derives the opening price from that cap, supply and
currency order. The manifest's `initialPrice` value `79228162514264337593543950336`
records the reference price only.

## After launch

The operator should verify the deployed bytecode, mint event, distribution
and pool setup against the approved launch. TREE has no owner, configuration,
upgrade, pause, recovery, or further issuance mechanism. No maintenance calls
are needed. Holders should check recipients and grant only needed allowances.
When replacing a live allowance, confirm revocation and check any spending
before approving a new amount. TREE sent to the token contract cannot be recovered.
