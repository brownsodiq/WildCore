# WildCore

WildCore is a Clarity smart contract deployed on the Stacks blockchain that brings decentralized governance to natural-resource stewardship, wildlife corridor planning, and species-protection priorities. Conservation stakeholders can register as stewards, manage resource zones, propose and vote on wildlife corridors, maintain a species-protection registry, and allocate on-chain treasury funds — all governed by a transparent supermajority voting mechanism.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Constants and Configuration](#constants-and-configuration)
- [Error Codes](#error-codes)
- [Data Structures](#data-structures)
- [Contract Functions](#contract-functions)
  - [Steward Management](#steward-management)
  - [Resource Zone Management](#resource-zone-management)
  - [Wildlife Corridor Management](#wildlife-corridor-management)
  - [Species Protection Registry](#species-protection-registry)
  - [Governance: Proposals and Voting](#governance-proposals-and-voting)
  - [Treasury](#treasury)
  - [Read-Only Queries](#read-only-queries)
- [Governance Lifecycle](#governance-lifecycle)
- [Reputation System](#reputation-system)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Features

- **Steward Registry** — Owner-controlled registration and lifecycle management of stewards who are authorized to create zones, propose corridors, submit proposals, and record field observations.
- **Resource Zone Management** — Stewards create and manage named, region-tagged natural-resource zones. Zones can be funded, locked, and reassigned via governance.
- **Wildlife Corridor Planning** — Stewards propose corridors connecting two resource zones. Each proposal automatically triggers a governance vote before the corridor can be activated.
- **Species Protection Registry** — Owner-maintained registry of species identified by a unique slug, classified into four protection tiers (critical, endangered, vulnerable, watch) and linked to primary zones and corridors.
- **On-Chain Governance** — Stewards submit typed proposals covering corridor activation/closure, species listing/delisting, steward reassignment, zone funding, and zone locking. Voting enforces a quorum threshold and a 2/3 supermajority.
- **Treasury** — Any account can contribute STX to the WildCore treasury. Funds are allocated to zones through governance proposals; an emergency withdrawal is available to the contract owner.
- **Reputation Scoring** — Stewards earn or lose reputation points through field verification activities and zone reassignment events, creating an accountability layer.

---

## Architecture Overview

```
CONTRACT-OWNER
     |
     +-- register/deactivate/reactivate stewards
     +-- list/update/delist species
     +-- activate/close corridors (after governance)
     +-- execute passed proposals
     +-- emergency treasury withdrawal

STEWARDS
     |
     +-- create and update resource zones
     +-- propose wildlife corridors
     +-- create governance proposals
     +-- vote on open proposals
     +-- record species zone presence
     +-- record species corridor use

PUBLIC
     +-- deposit STX to treasury
     +-- close expired proposals
```

---

## Constants and Configuration

| Constant | Value | Description |
|---|---|---|
| `TIER-CRITICAL` | `u1` | Highest species protection tier |
| `TIER-ENDANGERED` | `u2` | Endangered species tier |
| `TIER-VULNERABLE` | `u3` | Vulnerable species tier |
| `TIER-WATCH` | `u4` | Watch-list species tier |
| `PROPOSAL-ADD-CORRIDOR` | `u1` | Proposal type: activate a corridor |
| `PROPOSAL-CLOSE-CORRIDOR` | `u2` | Proposal type: close a corridor |
| `PROPOSAL-LIST-SPECIES` | `u3` | Proposal type: list a species |
| `PROPOSAL-DELIST-SPECIES` | `u4` | Proposal type: delist a species |
| `PROPOSAL-ASSIGN-STEWARD` | `u5` | Proposal type: reassign a zone steward |
| `PROPOSAL-FUND-ZONE` | `u6` | Proposal type: allocate treasury funds to a zone |
| `PROPOSAL-LOCK-ZONE` | `u7` | Proposal type: lock a zone permanently |
| `VOTING-PERIOD-BLOCKS` | `u1440` | ~10 days at ~10 min/block |
| `QUORUM-THRESHOLD` | `u3` | Minimum total votes for a proposal to be valid |
| `APPROVAL-NUMERATOR` | `u2` | Numerator of required approval fraction |
| `APPROVAL-DENOMINATOR` | `u3` | Denominator — requires 2/3 supermajority |

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| `u100` | `ERR-NOT-OWNER` | Caller is not the contract owner |
| `u101` | `ERR-NOT-STEWARD` | Caller is not an active steward |
| `u102` | `ERR-NOT-FOUND` | Referenced entity does not exist |
| `u103` | `ERR-ALREADY-EXISTS` | Entity with that identifier already exists |
| `u104` | `ERR-INVALID-PARAMS` | One or more parameters failed validation |
| `u105` | `ERR-UNAUTHORIZED` | Caller lacks permission for this operation |
| `u106` | `ERR-PROPOSAL-CLOSED` | Proposal is not in an open or passed state |
| `u107` | `ERR-ALREADY-VOTED` | Steward has already voted on this proposal |
| `u108` | `ERR-VOTING-OPEN` | Voting period has not yet expired |
| `u109` | `ERR-INSUFFICIENT-FUNDS` | Treasury balance too low for the requested amount |
| `u110` | `ERR-CORRIDOR-INACTIVE` | Operation requires an active corridor |
| `u111` | `ERR-SPECIES-NOT-LISTED` | Species identifier not found in registry |
| `u112` | `ERR-INVALID-TIER` | Protection tier is outside the valid range 1–4 |
| `u113` | `ERR-ZONE-LOCKED` | Zone is locked and cannot be reassigned or modified |
| `u114` | `ERR-SELF-VOTE` | A proposer may not vote on their own proposal |

---

## Data Structures

### `stewards` map

Keyed by `{ steward: principal }`.

| Field | Type | Description |
|---|---|---|
| `active` | `bool` | Whether the steward is currently active |
| `registered-at` | `uint` | Block height at registration |
| `zones-managed` | `uint` | Cumulative count of zones assigned |
| `reputation` | `uint` | Score from 0 to 100 |

### `resource-zones` map

Keyed by `{ zone-id: uint }`.

| Field | Type | Description |
|---|---|---|
| `name` | `string-ascii 64` | Human-readable zone name |
| `description` | `string-ascii 256` | Zone description |
| `region` | `string-ascii 64` | Geographic region label |
| `steward` | `principal` | Currently assigned steward |
| `locked` | `bool` | If true, steward cannot be reassigned |
| `funded-amount` | `uint` | Cumulative micro-STX allocated |
| `created-at` | `uint` | Block height at creation |
| `updated-at` | `uint` | Block height of last update |
| `active` | `bool` | Whether the zone is active |

### `wildlife-corridors` map

Keyed by `{ corridor-id: uint }`.

| Field | Type | Description |
|---|---|---|
| `name` | `string-ascii 64` | Corridor name |
| `description` | `string-ascii 256` | Corridor description |
| `zone-a` | `uint` | First connected zone ID |
| `zone-b` | `uint` | Second connected zone ID |
| `length-km` | `uint` | Estimated corridor length in kilometres |
| `status` | `string-ascii 16` | `"proposed"`, `"active"`, or `"closed"` |
| `proposed-by` | `principal` | Steward who proposed the corridor |
| `created-at` | `uint` | Block height at creation |
| `updated-at` | `uint` | Block height of last update |

### `species-registry` map

Keyed by `{ species-id: string-ascii 64 }` (e.g. `"canis-lupus"`).

| Field | Type | Description |
|---|---|---|
| `common-name` | `string-ascii 64` | Common species name |
| `scientific-name` | `string-ascii 128` | Binomial nomenclature |
| `protection-tier` | `uint` | 1 (critical) through 4 (watch) |
| `primary-zone` | `uint` | ID of the primary resource zone |
| `corridor-dependency` | `bool` | Whether species relies on corridors |
| `listed-at` | `uint` | Block height at listing |
| `listed-by` | `principal` | Owner address that listed the species |
| `active` | `bool` | Whether the species is currently listed |

### `proposals` map

Keyed by `{ proposal-id: uint }`.

| Field | Type | Description |
|---|---|---|
| `proposer` | `principal` | Steward who submitted the proposal |
| `proposal-type` | `uint` | One of the seven proposal type constants |
| `description` | `string-ascii 256` | Human-readable proposal text |
| `target-id` | `uint` | Zone or corridor ID targeted by the proposal |
| `target-species` | `string-ascii 64` | Species ID (for species proposals) |
| `aux-principal` | `principal` | Auxiliary address (e.g. new steward for assign proposals) |
| `aux-uint` | `uint` | Auxiliary value (e.g. tier or fund amount) |
| `votes-for` | `uint` | Cumulative votes in favour |
| `votes-against` | `uint` | Cumulative votes against |
| `status` | `string-ascii 16` | `"open"`, `"passed"`, `"rejected"`, or `"executed"` |
| `created-at` | `uint` | Block height at creation |
| `closes-at` | `uint` | Block height when voting closes |

---

## Contract Functions

### Steward Management

#### `register-steward`

```clarity
(register-steward (steward principal)) -> (response principal uint)
```

Registers a new steward. Sets initial reputation to 50 and marks the account as active. Reverts with `ERR-ALREADY-EXISTS` if the principal is already registered.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `steward` | `principal` | Address to register as a steward |

---

#### `deactivate-steward`

```clarity
(deactivate-steward (steward principal)) -> (response principal uint)
```

Marks a steward as inactive, preventing them from creating zones, proposing corridors, or voting. Does not delete their historical data.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `steward` | `principal` | Address of the steward to deactivate |

---

#### `reactivate-steward`

```clarity
(reactivate-steward (steward principal)) -> (response principal uint)
```

Restores a previously deactivated steward to active status.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `steward` | `principal` | Address of the steward to reactivate |

---

### Resource Zone Management

#### `create-zone`

```clarity
(create-zone
  (name        (string-ascii 64))
  (description (string-ascii 256))
  (region      (string-ascii 64))
) -> (response uint uint)
```

Creates a new resource zone assigned to the calling steward. Increments the global zone nonce and returns the new zone ID. Also updates the steward's `zones-managed` counter and records the zone in their index.

**Authorization:** Active stewards only.

| Parameter | Type | Description |
|---|---|---|
| `name` | `string-ascii 64` | Zone name (non-empty) |
| `description` | `string-ascii 256` | Description of the zone |
| `region` | `string-ascii 64` | Geographic region label (non-empty) |

---

#### `update-zone-description`

```clarity
(update-zone-description
  (zone-id     uint)
  (description (string-ascii 256))
) -> (response uint uint)
```

Updates the description of an existing zone. Reverts if the zone is locked.

**Authorization:** Contract owner or the zone's currently assigned steward.

| Parameter | Type | Description |
|---|---|---|
| `zone-id` | `uint` | ID of the zone to update |
| `description` | `string-ascii 256` | New description text |

---

#### `deactivate-zone`

```clarity
(deactivate-zone (zone-id uint)) -> (response uint uint)
```

Marks a zone as inactive. Active corridors linked to the zone are not automatically closed.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `zone-id` | `uint` | ID of the zone to deactivate |

---

### Wildlife Corridor Management

#### `propose-corridor`

```clarity
(propose-corridor
  (name        (string-ascii 64))
  (description (string-ascii 256))
  (zone-a      uint)
  (zone-b      uint)
  (length-km   uint)
) -> (response { corridor-id: uint, proposal-id: uint } uint)
```

Creates a new corridor record with status `"proposed"` and simultaneously opens a governance proposal of type `PROPOSAL-ADD-CORRIDOR`. Returns both the new corridor ID and the governance proposal ID.

Both referenced zones must already exist and must not be the same zone. Length must be greater than zero.

**Authorization:** Active stewards only.

| Parameter | Type | Description |
|---|---|---|
| `name` | `string-ascii 64` | Corridor name (non-empty) |
| `description` | `string-ascii 256` | Corridor description |
| `zone-a` | `uint` | ID of the first zone |
| `zone-b` | `uint` | ID of the second zone |
| `length-km` | `uint` | Corridor length in kilometres (greater than zero) |

---

#### `activate-corridor`

```clarity
(activate-corridor (corridor-id uint)) -> (response uint uint)
```

Sets a corridor's status to `"active"`. Typically called internally by `execute-proposal` after a governance vote passes, but can also be called directly by the owner.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `corridor-id` | `uint` | ID of the corridor to activate |

---

#### `close-corridor`

```clarity
(close-corridor (corridor-id uint)) -> (response uint uint)
```

Sets a corridor's status to `"closed"`. Can be triggered by a passed governance proposal or directly by the owner.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `corridor-id` | `uint` | ID of the corridor to close |

---

#### `record-species-corridor-use`

```clarity
(record-species-corridor-use
  (species-id  (string-ascii 64))
  (corridor-id uint)
) -> (response bool uint)
```

Records that a species has been observed using a specific corridor. The corridor must be in `"active"` status. Awards the calling steward +1 reputation point.

**Authorization:** Active stewards only.

| Parameter | Type | Description |
|---|---|---|
| `species-id` | `string-ascii 64` | Unique species slug |
| `corridor-id` | `uint` | ID of the corridor used |

---

### Species Protection Registry

#### `list-species`

```clarity
(list-species
  (species-id      (string-ascii 64))
  (common-name     (string-ascii 64))
  (scientific-name (string-ascii 128))
  (protection-tier uint)
  (primary-zone    uint)
  (corridor-dep    bool)
) -> (response (string-ascii 64) uint)
```

Adds a new species to the registry. The species identifier must be unique and non-empty. Protection tier must be between 1 and 4. The referenced primary zone must exist.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `species-id` | `string-ascii 64` | Unique slug identifier (e.g. `"panthera-onca"`) |
| `common-name` | `string-ascii 64` | Common name (non-empty) |
| `scientific-name` | `string-ascii 128` | Scientific binomial name |
| `protection-tier` | `uint` | Protection tier 1–4 |
| `primary-zone` | `uint` | ID of the primary resource zone |
| `corridor-dep` | `bool` | Whether species survival depends on corridors |

---

#### `update-species-tier`

```clarity
(update-species-tier
  (species-id (string-ascii 64))
  (new-tier   uint)
) -> (response (string-ascii 64) uint)
```

Updates the protection tier of a listed species. Tier must be in the valid range 1–4.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `species-id` | `string-ascii 64` | Unique species slug |
| `new-tier` | `uint` | New protection tier (1–4) |

---

#### `delist-species`

```clarity
(delist-species (species-id (string-ascii 64))) -> (response (string-ascii 64) uint)
```

Marks a species as inactive (delisted). Historical records of zone presence and corridor use are preserved.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `species-id` | `string-ascii 64` | Unique species slug |

---

#### `record-species-zone-presence`

```clarity
(record-species-zone-presence
  (species-id (string-ascii 64))
  (zone-id    uint)
) -> (response bool uint)
```

Records that a species has been confirmed present in a resource zone. Awards the calling steward +2 reputation points for field verification work.

**Authorization:** Active stewards only.

| Parameter | Type | Description |
|---|---|---|
| `species-id` | `string-ascii 64` | Unique species slug |
| `zone-id` | `uint` | ID of the zone where presence was confirmed |

---

### Governance: Proposals and Voting

#### `create-proposal`

```clarity
(create-proposal
  (proposal-type  uint)
  (description    (string-ascii 256))
  (target-id      uint)
  (target-species (string-ascii 64))
  (aux-principal  principal)
  (aux-uint       uint)
) -> (response uint uint)
```

Creates a new governance proposal. The voting window opens immediately and closes after `VOTING-PERIOD-BLOCKS` (1440 blocks, approximately 10 days). Note that corridor proposals created via `propose-corridor` generate their proposal automatically; this function is for all other proposal types.

**Authorization:** Active stewards only.

| Parameter | Type | Description |
|---|---|---|
| `proposal-type` | `uint` | Proposal type constant (1–7) |
| `description` | `string-ascii 256` | Human-readable description (non-empty) |
| `target-id` | `uint` | Zone or corridor ID targeted; use `u0` if not applicable |
| `target-species` | `string-ascii 64` | Species slug; use `""` if not applicable |
| `aux-principal` | `principal` | Auxiliary principal (e.g. new steward address); use `CONTRACT-OWNER` if not applicable |
| `aux-uint` | `uint` | Auxiliary integer value (e.g. fund amount or new tier); use `u0` if not applicable |

---

#### `vote-on-proposal`

```clarity
(vote-on-proposal
  (proposal-id uint)
  (vote-for    bool)
) -> (response bool uint)
```

Casts a vote on an open proposal. Each steward may vote only once. The proposer cannot vote on their own proposal. Votes are accepted only while the proposal status is `"open"` and the current block height is within the voting window.

**Authorization:** Active stewards only.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to vote on |
| `vote-for` | `bool` | `true` to vote in favour, `false` to vote against |

---

#### `close-proposal`

```clarity
(close-proposal (proposal-id uint)) -> (response bool uint)
```

Tallies votes and marks the proposal as either `"passed"` or `"rejected"`. Can only be called after the voting period has expired. A proposal passes if total votes meet or exceed the quorum threshold (`u3`) and the for-votes constitute at least 2/3 of total votes. Returns `true` if the proposal passed.

**Authorization:** Anyone (permissionless after voting period ends).

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to close |

---

#### `execute-proposal`

```clarity
(execute-proposal (proposal-id uint)) -> (response uint uint)
```

Executes the on-chain actions encoded in a passed proposal. Dispatches to the appropriate internal function based on `proposal-type`:

| Proposal Type | Action Executed |
|---|---|
| `PROPOSAL-ADD-CORRIDOR` | Calls `activate-corridor` on `target-id` |
| `PROPOSAL-CLOSE-CORRIDOR` | Calls `close-corridor` on `target-id` |
| `PROPOSAL-LOCK-ZONE` | Locks the zone at `target-id` |
| `PROPOSAL-ASSIGN-STEWARD` | Assigns `aux-principal` as steward of zone `target-id` |
| `PROPOSAL-FUND-ZONE` | Allocates `aux-uint` micro-STX from treasury to zone `target-id` |

Species listing and delisting proposal types (`PROPOSAL-LIST-SPECIES`, `PROPOSAL-DELIST-SPECIES`) are defined as proposal types but are executed by the owner calling `list-species` or `delist-species` directly after the vote passes. Marks the proposal status as `"executed"` on completion.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the passed proposal to execute |

---

### Treasury

#### `deposit-to-treasury`

```clarity
(deposit-to-treasury (amount uint)) -> (response uint uint)
```

Transfers STX from the caller to the contract and increments the treasury balance. Returns the new treasury balance. Amount must be greater than zero.

**Authorization:** Anyone.

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Amount of micro-STX to deposit |

---

#### `emergency-withdraw`

```clarity
(emergency-withdraw
  (amount    uint)
  (recipient principal)
) -> (response uint uint)
```

Transfers STX out of the contract treasury to a specified recipient. Intended for emergency use only. Amount must not exceed the current treasury balance.

**Authorization:** Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Amount of micro-STX to withdraw |
| `recipient` | `principal` | Address to receive the funds |

---

### Read-Only Queries

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-steward` | `steward: principal` | `(optional {...})` | Returns the full steward record or `none` |
| `get-zone` | `zone-id: uint` | `(optional {...})` | Returns the full zone record or `none` |
| `get-zone-count` | — | `uint` | Total number of zones ever created |
| `get-corridor` | `corridor-id: uint` | `(optional {...})` | Returns the full corridor record or `none` |
| `get-corridor-count` | — | `uint` | Total number of corridors ever proposed |
| `get-species` | `species-id: string-ascii 64` | `(optional {...})` | Returns the full species record or `none` |
| `get-species-zone-presence` | `species-id: string-ascii 64`, `zone-id: uint` | `(optional {...})` | Returns the zone presence record or `none` |
| `get-species-corridor-use` | `species-id: string-ascii 64`, `corridor-id: uint` | `(optional {...})` | Returns the corridor use record or `none` |
| `get-proposal` | `proposal-id: uint` | `(optional {...})` | Returns the full proposal record or `none` |
| `get-proposal-count` | — | `uint` | Total number of proposals ever created |
| `get-vote` | `proposal-id: uint`, `voter: principal` | `(optional {...})` | Returns the vote record for a specific voter or `none` |
| `get-treasury-balance` | — | `uint` | Current treasury balance in micro-STX |
| `get-steward-zone-count` | `steward: principal` | `{ count: uint }` | Number of zones indexed for the steward |
| `get-steward-zone-at` | `steward: principal`, `index: uint` | `(optional { zone-id: uint })` | Zone ID at a specific index in the steward's list |
| `get-contract-summary` | — | `{ owner, total-zones, total-corridors, total-proposals, treasury-balance, current-block }` | Lightweight overview of global contract state |
| `check-proposal-outcome` | `proposal-id: uint` | `(optional {...})` | Live preview of vote tallies, quorum status, and supermajority status for any proposal |

---

## Governance Lifecycle

The typical lifecycle for a proposal is as follows:

1. An active steward calls `create-proposal` (or `propose-corridor` for corridor proposals), specifying the proposal type and all relevant parameters. The voting window opens immediately.
2. Other active stewards call `vote-on-proposal` with `true` or `false` during the open window. The proposer cannot vote on their own proposal.
3. After the voting period expires (block height exceeds `closes-at`), any caller may invoke `close-proposal`. The contract evaluates quorum and supermajority conditions and marks the proposal `"passed"` or `"rejected"`.
4. For passed proposals, the contract owner calls `execute-proposal`. The contract dispatches the encoded action and marks the proposal `"executed"`.

A proposal passes when all of the following are true:

- `votes-for + votes-against >= 3` (quorum)
- `votes-for * 3 >= (votes-for + votes-against) * 2` (2/3 supermajority)

---

## Reputation System

Steward reputation is an integer score bounded between 0 and 100, initialized at 50 on registration. It is updated automatically by the contract:

| Action | Reputation Change |
|---|---|
| Recording species corridor use | +1 |
| Recording species zone presence | +2 |
| Being assigned a new zone via governance | +5 |
| Having a zone reassigned away via governance | -5 |

Reputation is informational in the current contract version. Future extensions may gate access to higher-privilege functions on minimum reputation thresholds.

---

## Installation

WildCore is developed and tested with [Clarinet](https://github.com/hirosystems/clarinet), the Clarity smart contract development toolchain.

### Prerequisites

- [Rust](https://www.rust-lang.org/tools/install) (required by Clarinet)
- [Clarinet](https://github.com/hirosystems/clarinet#installation) v2 or later

Install Clarinet via the recommended method for your platform:

```bash
# macOS (Homebrew)
brew install clarinet

# or via cargo
cargo install clarinet
```

Verify installation:

```bash
clarinet --version
```

### Project Setup

Clone the repository and navigate to the project root:

```bash
git clone https://github.com/your-org/wildcore.git
cd wildcore
```

Initialize or verify the Clarinet project structure:

```bash
clarinet check
```

The contract file should be located at:

```
contracts/wildcore.clar
```

The `Clarinet.toml` manifest should declare it:

```toml
[project]
name = "wildcore"
authors = []

[contracts.wildcore]
path = "contracts/wildcore.clar"
clarity_version = 2
epoch = "2.5"
```

---

## Running Tests

Write tests in TypeScript using the [Clarinet SDK](https://github.com/hirosystems/clarinet/tree/develop/components/clarinet-sdk) or in Clarity using `clarinet test`.

Run all tests:

```bash
clarinet test
```

Start an interactive REPL session to experiment with contract calls:

```bash
clarinet console
```

Example REPL session:

```clarity
;; Register a steward
(contract-call? .wildcore register-steward 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)

;; Create a zone as that steward
(contract-call? .wildcore create-zone "Northern Highlands" "Old-growth boreal forest" "Northwest Region")

;; List a species
(contract-call? .wildcore list-species "canis-lupus" "Grey Wolf" "Canis lupus" u2 u1 true)

;; Check contract summary
(contract-call? .wildcore get-contract-summary)
```

---

## Deployment

### Testnet (Stacks Testnet)

1. Ensure you have a funded testnet account. You can obtain testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Configure your deployer address in `Clarinet.toml` or use a `.env` file recognized by your deployment script.

3. Deploy using the Clarinet CLI:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

4. Confirm deployment by looking up the contract on the [Stacks Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet

1. Ensure the deployer wallet holds sufficient STX to cover transaction fees.

2. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Inspect the generated plan file under `deployments/` to verify contract names, costs, and order.

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. The deploying address becomes `CONTRACT-OWNER` and is the only account authorized to call owner-restricted functions. Store the deployer private key securely and consider a multisig arrangement for production use.

### Post-Deployment Initialization Checklist

After successful deployment, complete the following steps before opening the contract to stewards:

- [ ] Register initial stewards via `register-steward`.
- [ ] Fund the treasury via `deposit-to-treasury` if initial zone funding is planned.
- [ ] Create the first resource zones via active steward accounts.
- [ ] List any species that require immediate protection via `list-species`.
- [ ] Verify the contract state with `get-contract-summary`.

---

## Security Considerations

- **Owner key custody** — All privileged execution paths (proposal execution, species listing, corridor activation, emergency withdrawal) are gated behind `CONTRACT-OWNER`. This key is set once at deployment to `tx-sender` and cannot be changed. Compromise of this key is critical. Consider deploying from a hardware wallet or a multisig contract set as owner.
- **Emergency withdrawal** — The `emergency-withdraw` function allows the owner to drain the entire treasury. Its use should be reserved for genuine emergencies and communicated transparently to all stakeholders.
- **Locked zones** — Once a zone is locked via a `PROPOSAL-LOCK-ZONE` execution, its steward assignment is permanently frozen. This action is irreversible.
- **Quorum with small steward sets** — The quorum threshold of 3 votes assumes a minimum number of participating stewards. With fewer than three registered active stewards, no proposal can ever pass. Ensure a sufficient steward set is registered before relying on governance.
- **Self-vote prevention** — The contract prevents proposers from voting on their own proposals, but does not prevent collusion among stewards. Social governance practices should complement the on-chain rules.
- **Integer arithmetic** — Clarity uses unsigned integers exclusively. The reputation adjustment helper guards against underflow by clamping to zero. All arithmetic involving treasury balances checks available funds before subtraction.
- **No upgradeability** — This contract has no upgrade path. Any changes to governance parameters, tier definitions, or logic require deploying a new contract and migrating state.

---

## License

This project is released under the MIT License. See [LICENSE](LICENSE) for details.