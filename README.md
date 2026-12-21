# 🌳🪄 Grove Spells

**Governance Spells for Grove**

## 🔮 Overview

Grove Spells are governance proposals that execute parameter changes and system updates for Grove infrastructure across multiple blockchain domains (currently Ethereum Mainnet, Avalanche, Base, Plume, and Robinhood)

Spells are executed on Ethereum and automatically relay payloads to foreign domains through the [grove-gov-relay](https://github.com/grove-labs/grove-gov-relay) infrastructure

## ✨ Spells

The latest spells can be found in the `src/proposals/` directory. Spells are organized by date in YYYYMMDD format, with separate files for each domain (i.e. `GroveEthereum_20250724.sol`)

## 🪄 Spell Crafting

1. Archive the previous spell by moving its files from `src/proposals/YYYYMMDD/` to the `archive/YYYYMMDD/` directory
   - Be sure to also add the pull request description for that spell in the archived folder as `YYYYMMDD.md`
2. Create a new folder in `src/proposals/` using the `YYYYMMDD` date format for your new spell
3. Add the required files for the new spell:
   - `GroveEthereum_YYYYMMDD.sol` - Main spell contract inheriting from `GrovePayloadEthereum`
   - `GroveEthereum_YYYYMMDD.t.sol` - Test file extending `GroveTestBase`
   - If your spell requires execution on foreign domains, create a separate spell contract for each domain's payload (e.g., `GroveAvalanche_YYYYMMDD.sol`, `GroveBase_YYYYMMDD.sol`). All tests, including cross-chain execution, should remain in the single mainnet test file.
4. When creating a new spell contract, ensure it inherits from the appropriate base spell contract (such as `GrovePayloadEthereum` or a similar domain-specific payload) and make use of its helper functions as needed. This helps enforce correct cross-chain messaging, governance patterns, and available utilities.
5. If the spell onboards or offboards any rate limit key, declare the change in the spell test by overriding `_almRateLimitDelta()` or `_pauRateLimitDelta()` (see [Rate Limit Gates](#-rate-limit-gates)). If it grants or revokes any role, declare that by overriding `_roleDelta()` (see [Role Gates](#-role-gates)). Spell PRs do not edit `src/test-harness/`.
6. Reference spells in the `archive/` directory for examples of different onboarding patterns.


## 🧪 Testing

### 📋 Prerequisites

1. **RPC Endpoints with Historical Block Support**

   Tests fork from historical block timestamps, so you need RPC endpoints that support archive data. Free-tier RPC providers do not always support historical state queries.

   Set the following environment variables:
   ```bash
   export MAINNET_RPC_URL="your-ethereum-mainnet-rpc-url" # Ethereum Mainnet
   export AVALANCHE_RPC_URL="your-avalanche-rpc-url"      # Avalanche
   export BASE_RPC_URL="your-base-rpc-url"                # Base
   export PLUME_RPC_URL="your-plume-rpc-url"              # Plume
   export ROBINHOOD_RPC_URL="your-robinhood-rpc-url"      # Robinhood
   ```

   **Note:** Ethereum, Avalanche, and Base are resolved through forge-std's `getChain` helper, which reads the `MAINNET_RPC_URL`, `AVALANCHE_RPC_URL`, and `BASE_RPC_URL` variables (falling back to public endpoints if unset). Plume and Robinhood are read directly and are required.

2. **Etherscan API Key (Paid Tier Required)**

   Tests use Etherscan's API to fetch block numbers for a given date. Each test specifies a date (e.g., `setupDomains("2026-01-27T12:00:00Z")`), which is converted to a Unix timestamp and used to query the Etherscan API for the corresponding block number on each supported chain. The test then forks from that specific block

   A paid Etherscan API key is required to access that feature

   ```bash
   export ETHERSCAN_API_KEY="your-api-key"
   ```

   **Note:** For chains not supported by Etherscan's API (Plume and Robinhood), the spell runner (`src/test-harness/SpellRunner.sol`) finds the fork block for the given date automatically by binary-searching fork timestamps over their RPCs. All resolved blocks (Etherscan and binary-search) are memoized under `cache/fork-blocks/`; delete that directory to force re-resolution.

### 🚀 Running Tests

```bash
# Install dependencies
forge install

# Run all tests
forge test

# Check Foundry documentation to learn about all test-running options
forge test --help
```

### 🛡️ State Tests

`src/state-tests/GroveStateTests.t.sol` keeps `forge test` meaningful between spell cycles. Every shared assertion lives in an abstract contract that only a per-spell suite instantiates, so while `src/proposals/` is empty there is no concrete test contract to run and a green result means only that the project compiled.

`GroveStateTests` inherits the same `GroveTestBase` harness but configures no payload. The spell-execution step is therefore inert and each inherited test asserts current chain state instead; the ones that only hold once a spell has executed skip themselves.

- **It runs only between cycles.** While a spell is in flight (any `.sol` file is present under `src/proposals/`) the suite skips entirely, so the same assertions are not repeated at a second fork block.
- **A payload that was expected but never loaded fails rather than skips.** Detection is by file, so a cycle whose payload is misnamed or whose artifact is stale is told apart from an idle repo, and cannot pass by skipping. Chains are judged individually: Ethereum is mandatory for any cycle, while other chains are only expected when the cycle ships their own `Grove<Chain>_*.sol`.
- **It forks at yesterday's UTC midnight**, resolved once per run rather than from a hardcoded date that silently ages. The day boundary keeps the fork block stable so `cache/fork-blocks/` still hits, and the 24h lag keeps the block indexed by the block-by-timestamp APIs.
- **A run can therefore start failing without any code change.** That is intentional: these tests exist to surface drift in live chain state, so treat a new failure as a real change on-chain until proven otherwise.

```bash
# Run only the state tests
forge test --match-path "src/state-tests/*"
```

### 🚦 Rate Limit Gates

`src/test-harness/RateLimitRegistry.sol` maps every onboarded rate limit key to the integration it governs, per chain, for the ALM controllers and the Ethereum PAU. `GroveTestBase` runs two kinds of gates against it, in every spell suite and in `GroveStateTests`, each before and after the spell executes:

- **Coverage** (`test_<CHAIN>_*RateLimitsRegistered`) replays every `RateLimitDataSet` event up to the fork block, then the events the payloads emitted on that chain, and requires the live keys and the registry to match in both directions. Each registered limit must also hold a plausible value.
- **E2E** (`test_<CHAIN>_*IntegrationsOperational`) runs a round trip through each registered integration that has a runner (ERC4626 today) and logs the categories that do not have one yet. A vault whose deposit key was offboarded must refuse deposits, and any remaining position must still be withdrawable.

The registry describes chain state before the spell. A spell that adds or removes keys declares that change in its test, dispatching on `block.chainid`:

```solidity
function _almRateLimitDelta() internal view override returns (RateLimitRegistryDelta memory delta) {
    if (block.chainid != 1) return delta;

    delta.added = new RateLimitIntegration[](1);
    delta.added[0] = RateLimitIntegration({ label: "Transfer-USDC-NEW_DESTINATION", ... });

    delta.removedKeys = new bytes32[](1);
    delta.removedKeys[0] = _limitKey("LIMIT_ASSET_TRANSFER", Ethereum.USDC, Ethereum.AGORA_AUSD_MINT);
}
```

`added` holds whole new entries and `removedKeys` holds keys the spell sets to a `maxAmount` of zero. An entry left with no keys is dropped. A delta that removes an unregistered key or adds a registered one fails the suite. A spell that only changes the values of registered keys needs no delta.

A spell test that executes the previous spell in `setUp()` (an `_executePreviousSpell()` helper) must run its payloads through `executePreviousMainnetPayload(payload, codehash)` and, for foreign payloads, `executePreviousForeignPayload(chain, payload, codehash)`, with the codehash pinned from the archived spell. Both record the events the previous spell emits, so the gates see its keys before and after the new spell executes. A payload executed any other way is invisible to the replay.

A key zeroed on chain outside a spell leaves its entry and goes into the registry's retired list with the block of the event that zeroed it. Forks before that block must still have the key live, and forks at or after it must not.

### 🔐 Role Gates

`src/test-harness/RoleRegistry.sol` lists every OpenZeppelin role member, as `(target, role, account)`, on the contracts that hold roles: per chain the ALM proxy, rate limits and controller, the legacy controllers, the executor on foreign chains, and on Ethereum the PAU proxy, rate limits, access controls and beacon, the JTRSY and BUIDL basins, and staked GROVE. `_roleTargets()` lists those contracts and `_roleMembers()` their members. `GroveTestBase` runs `test_<CHAIN>_RolesRegistered` against it, in every spell suite and in `GroveStateTests`, before and after the spell executes:

- Every `RoleGranted` and `RoleRevoked` event of each target is replayed in block and log order up to the fork block, then the events the payloads emitted on that chain. A grant adds a member and a revoke removes it. The events of a previous spell run in `setUp()` through `executePreviousMainnetPayload` or `executePreviousForeignPayload` are replayed too, so the roles it changed already count before the new spell executes.
- The live members and the registry must match in both directions. A live member missing from the registry fails with `roles-not-registered`, and a registered member that is no longer live fails with `registered-roles-not-live`. Each member is also checked with `hasRole`, so a gap in the replay fails on its own.
- The admin of every registered role (`getRoleAdmin`) must equal `_expectedRoleAdmin(target, role)`, or the gate fails with `unexpected-role-admin`. The default is `DEFAULT_ADMIN_ROLE`; `RoleRegistry` returns `MANAGER_ADMIN_ROLE` for every basin role other than `DEFAULT_ADMIN_ROLE` and `MANAGER_ADMIN_ROLE` itself. A spell that calls `setRoleAdmin`, or adds a target whose roles have other admins, overrides `_expectedRoleAdmin` in its test.
- Before execution, a target that has no registered member is not checked. That is how a spell adds a new role contract, such as a new controller, whose deployment roles exist before the spell runs.

A spell that grants or revokes roles declares the change in its test, dispatching on `block.chainid`:

```solidity
function _roleDelta() internal view override returns (RoleRegistryDelta memory delta) {
    if (block.chainid != 8453) return delta;

    delta.granted = new RoleMember[](1);
    delta.granted[0] = RoleMember("ALM_CONTROLLER RELAYER NEW_RELAYER", Base.ALM_CONTROLLER, RELAYER, NEW_RELAYER);
}
```

A delta that revokes an unregistered member or grants a registered one fails the suite. A spell that adds a role contract also overrides `_roleTargets()` to return the registry's list plus the new address, and lists every member the new contract holds after execution in `granted`. A controller migration therefore shows up as CONTROLLER revoked from the old controller and granted to the new one on the proxy and rate limits, plus the new controller's own ADMIN, RELAYER and FREEZER members.

A role granted or revoked outside a spell, for example the freezer calling `removeRelayer`, is updated in the registry's members and also added to `_roleChanges()` as a `RoleChange` with the block of its event. Forks before that block expect the member as it was before the change, and forks at or after it expect the registry as listed. An entry whose grant is missing from the registry, or whose revoke is still in it, fails the suite.

## 📦 Archive

The `archive/` directory stores all historical spells that have been executed on-chain. Each archived spell includes:
- The spell contract files (e.g., `GroveEthereum_YYYYMMDD.sol`)
- The PR description (`YYYYMMDD.md`) documenting the intended changes, addresses, and deployment info
- The corresponding test file (`GroveEthereum_YYYYMMDD.t.sol`) used to test the spell at the time of its deployment

If the archived spell introduced any new addresses, the commit archiving the spell should also update the `grove-address-registry` submodule to include these new addresses.

If the spell test declared a rate limit delta, the archive PR folds it into `src/test-harness/RateLimitRegistry.sol`: add the `added` entries to the matching `_almIntegrations<Chain>()` or `_pauIntegrationsEthereum()` array (and bump its length), and delete the `removedKeys` from their entries (deleting an entry left with no keys). When an `added` entry re-onboards a retired key, delete that key's retired entry too. The archived test keeps its override unchanged. Once `src/proposals/` is empty, `GroveStateTests` checks the fold against live chain state.

If the spell test declared a role delta, the archive PR folds it into `src/test-harness/RoleRegistry.sol` the same way: add the `granted` members to the matching `_roleMembers<Chain>()` array, delete the `revoked` ones, add any new target to `_roleTargets<Chain>()`, and fix the array lengths.

**Note:** Archived spells may not compile or run tests with the current codebase, as they may depend on older versions of helper libraries or test harnesses. If you need to run tests for a historical spell, check out the git commit from when that spell was in the `src/proposals/` directory.
