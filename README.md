# SetListDAO

A decentralized autonomous organization built on the Stacks blockchain that enables music listeners to collaboratively govern shared music experiences. Members vote on track rotation, discovery feeds, and genre weighting through transparent on-chain proposals.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Governance Parameters](#governance-parameters)
- [Contract Architecture](#contract-architecture)
- [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Membership](#membership)
  - [Genre Registry](#genre-registry)
  - [Track Submission](#track-submission)
  - [Governance Proposals](#governance-proposals)
  - [Voting](#voting)
  - [Proposal Execution](#proposal-execution)
  - [Read-Only Functions](#read-only-functions)
- [Installation](#installation)
- [Deployment](#deployment)
- [Usage Walkthrough](#usage-walkthrough)
- [License](#license)

---

## Overview

SetListDAO gives music communities on-chain control over what gets played and discovered. Any wallet can join as a voting member. Members submit tracks to a rotation pool or a discovery feed, propose changes through typed governance proposals, vote during a fixed window, and permissionlessly finalize results once voting closes. Genre weights let the community tune algorithmic feed ordering without off-chain intervention.

The contract is self-contained Clarity with no external trait dependencies and is designed to deploy as a single unit on the Stacks mainnet or testnet.

---

## Features

- Open membership with voluntary join and leave mechanics
- Typed governance proposals covering track rotation, discovery feeds, and genre weighting
- Fixed voting window (~1 day) enforced by block height
- Quorum and approval thresholds that must both be satisfied before a proposal passes
- Double-vote prevention tracked per proposal per voter
- Permissionless finalization — anyone can finalize an expired proposal
- Play-count tracking for active rotation tracks to surface popularity data
- Owner-seeded genre registry with weight bounds enforced on-chain
- Full suite of read-only queries suitable for front-end consumption

---

## Governance Parameters

| Parameter | Value | Description |
|---|---|---|
| `VOTING-PERIOD` | 144 blocks | Approximately 1 day on Stacks |
| `QUORUM-THRESHOLD` | 10 votes | Minimum total votes (yes + no) for a valid result |
| `APPROVAL-THRESHOLD` | 60% | Minimum yes-vote percentage required to pass |
| `MIN-GENRE-WEIGHT` | 1 | Minimum allowable genre weight |
| `MAX-GENRE-WEIGHT` | 100 | Maximum allowable genre weight |

---

## Contract Architecture

```
SetListDAO
├── Data Variables
│   ├── member-count
│   ├── proposal-count
│   ├── track-count
│   └── genre-count
├── Data Maps
│   ├── members          — principal → membership record
│   ├── proposals        — uint → proposal record
│   ├── votes            — {proposal-id, voter} → vote record
│   ├── rotation-tracks  — uint → rotation track record
│   ├── discovery-tracks — uint → discovery track record
│   └── genre-weights    — uint → genre record
└── Proposal Types
    ├── u1  PROPOSAL-ADD-ROTATION
    ├── u2  PROPOSAL-REMOVE-ROTATION
    ├── u3  PROPOSAL-ADD-DISCOVERY
    ├── u4  PROPOSAL-REMOVE-DISCOVERY
    └── u5  PROPOSAL-GENRE-WEIGHT
```

---

## Error Codes

| Constant | Code | Meaning |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | u100 | Caller is not the contract owner |
| `ERR-ALREADY-MEMBER` | u101 | Principal is already an active member |
| `ERR-NOT-MEMBER` | u102 | Caller is not an active DAO member |
| `ERR-PROPOSAL-NOT-FOUND` | u103 | No proposal exists with the given ID |
| `ERR-PROPOSAL-EXPIRED` | u104 | The proposal's voting window has closed |
| `ERR-PROPOSAL-ACTIVE` | u105 | The proposal is still in its voting window |
| `ERR-ALREADY-VOTED` | u106 | Caller has already voted on this proposal |
| `ERR-ALREADY-EXECUTED` | u107 | Proposal has already been finalized |
| `ERR-INVALID-WEIGHT` | u108 | Genre weight is outside [1, 100] |
| `ERR-TRACK-NOT-FOUND` | u109 | No track exists with the given ID |
| `ERR-GENRE-NOT-FOUND` | u110 | No genre exists with the given ID |
| `ERR-QUORUM-NOT-MET` | u111 | Reserved for future use |

---

## Contract Functions

### Membership

#### `join-dao`

```clarity
(define-public (join-dao))
```

Registers `tx-sender` as an active DAO member. Initializes the member record with the current block height, zero proposals created, and zero votes cast. Increments the global member count.

- **Parameters:** none
- **Returns:** `(ok true)`
- **Errors:** `ERR-ALREADY-MEMBER` if the caller is already an active member

---

#### `leave-dao`

```clarity
(define-public (leave-dao))
```

Marks `tx-sender` as inactive, effectively revoking voting and proposal rights without deleting the historical record. Decrements the global member count.

- **Parameters:** none
- **Returns:** `(ok true)`
- **Errors:** `ERR-NOT-MEMBER` if the caller is not currently an active member

---

### Genre Registry

#### `register-genre`

```clarity
(define-public (register-genre (name (string-ascii 50)) (initial-weight uint)))
```

Creates a new genre entry in the genre-weights map. Only the contract deployer may call this function. Genres seed the registry that tracks can reference and that genre-weight proposals can modify.

- **Parameters:**
  - `name` — Human-readable genre label, up to 50 ASCII characters
  - `initial-weight` — Starting weight between 1 and 100 (inclusive)
- **Returns:** `(ok uint)` — the new genre ID
- **Errors:** `ERR-NOT-AUTHORIZED` if caller is not the contract owner; `ERR-INVALID-WEIGHT` if weight is out of bounds

---

### Track Submission

#### `submit-rotation-track`

```clarity
(define-public (submit-rotation-track
    (title    (string-ascii 100))
    (artist   (string-ascii 100))
    (genre-id uint)))
```

Adds a track to the rotation pool in an inactive state. The track becomes active only after a corresponding `PROPOSAL-ADD-ROTATION` passes and is finalized.

- **Parameters:**
  - `title` — Track title, up to 100 ASCII characters
  - `artist` — Artist name, up to 100 ASCII characters
  - `genre-id` — ID of a previously registered genre
- **Returns:** `(ok uint)` — the new track ID
- **Errors:** `ERR-NOT-MEMBER`; `ERR-GENRE-NOT-FOUND`

---

#### `submit-discovery-track`

```clarity
(define-public (submit-discovery-track
    (title    (string-ascii 100))
    (artist   (string-ascii 100))
    (genre-id uint)))
```

Adds a track to the discovery feed pool in an inactive state. Activation follows the same proposal process as rotation tracks but uses the discovery feed maps.

- **Parameters:**
  - `title` — Track title, up to 100 ASCII characters
  - `artist` — Artist name, up to 100 ASCII characters
  - `genre-id` — ID of a previously registered genre
- **Returns:** `(ok uint)` — the new track ID
- **Errors:** `ERR-NOT-MEMBER`; `ERR-GENRE-NOT-FOUND`

---

#### `record-play`

```clarity
(define-public (record-play (track-id uint)))
```

Increments the play count for an active rotation track. Provides on-chain popularity signals that the community and front-ends can use to inform future proposals.

- **Parameters:**
  - `track-id` — ID of the rotation track to record a play for
- **Returns:** `(ok true)`
- **Errors:** `ERR-NOT-MEMBER`; `ERR-TRACK-NOT-FOUND` if the track does not exist or is not currently active

---

### Governance Proposals

All proposal functions require `tx-sender` to be an active member and return `(ok uint)` containing the new proposal ID on success. Voting begins immediately and ends at `stacks-block-height + 144`.

---

#### `propose-add-to-rotation`

```clarity
(define-public (propose-add-to-rotation
    (track-id    uint)
    (title       (string-ascii 100))
    (description (string-ascii 500))))
```

Opens a vote to activate a submitted rotation track. The referenced track must already exist in the rotation pool.

- **Parameters:**
  - `track-id` — ID of the rotation track to activate
  - `title` — Short proposal title, up to 100 ASCII characters
  - `description` — Proposal rationale, up to 500 ASCII characters
- **Errors:** `ERR-NOT-MEMBER`; `ERR-TRACK-NOT-FOUND`

---

#### `propose-remove-from-rotation`

```clarity
(define-public (propose-remove-from-rotation
    (track-id    uint)
    (title       (string-ascii 100))
    (description (string-ascii 500))))
```

Opens a vote to deactivate a track currently in rotation.

- **Parameters:**
  - `track-id` — ID of the rotation track to deactivate
  - `title` — Short proposal title
  - `description` — Proposal rationale
- **Errors:** `ERR-NOT-MEMBER`; `ERR-TRACK-NOT-FOUND`

---

#### `propose-add-to-discovery`

```clarity
(define-public (propose-add-to-discovery
    (track-id    uint)
    (title       (string-ascii 100))
    (description (string-ascii 500))))
```

Opens a vote to activate a submitted discovery feed track.

- **Parameters:**
  - `track-id` — ID of the discovery track to activate
  - `title` — Short proposal title
  - `description` — Proposal rationale
- **Errors:** `ERR-NOT-MEMBER`; `ERR-TRACK-NOT-FOUND`

---

#### `propose-remove-from-discovery`

```clarity
(define-public (propose-remove-from-discovery
    (track-id    uint)
    (title       (string-ascii 100))
    (description (string-ascii 500))))
```

Opens a vote to remove a track from the active discovery feed.

- **Parameters:**
  - `track-id` — ID of the discovery track to deactivate
  - `title` — Short proposal title
  - `description` — Proposal rationale
- **Errors:** `ERR-NOT-MEMBER`; `ERR-TRACK-NOT-FOUND`

---

#### `propose-genre-weight`

```clarity
(define-public (propose-genre-weight
    (genre-id    uint)
    (new-weight  uint)
    (title       (string-ascii 100))
    (description (string-ascii 500))))
```

Opens a vote to change the algorithmic weight of a registered genre. If passed, the genre's weight is updated on-chain and `last-updated` is set to the finalization block.

- **Parameters:**
  - `genre-id` — ID of the genre to update
  - `new-weight` — Proposed new weight, must be between 1 and 100 (inclusive)
  - `title` — Short proposal title
  - `description` — Proposal rationale
- **Errors:** `ERR-NOT-MEMBER`; `ERR-GENRE-NOT-FOUND`; `ERR-INVALID-WEIGHT`

---

### Voting

#### `cast-vote`

```clarity
(define-public (cast-vote (proposal-id uint) (support bool)))
```

Records a single vote for `tx-sender` on an active proposal. Each member may vote at most once per proposal. Passing `support = true` increments `yes-votes`; `false` increments `no-votes`. Also increments the member's `votes-cast` counter.

- **Parameters:**
  - `proposal-id` — ID of the proposal to vote on
  - `support` — `true` for yes, `false` for no
- **Returns:** `(ok true)`
- **Errors:** `ERR-NOT-MEMBER`; `ERR-PROPOSAL-NOT-FOUND`; `ERR-PROPOSAL-EXPIRED` if the voting window has closed; `ERR-ALREADY-VOTED`

---

### Proposal Execution

#### `finalize-proposal`

```clarity
(define-public (finalize-proposal (proposal-id uint)))
```

Closes a proposal after its voting window has expired and applies on-chain effects if it passed. This function is fully permissionless — any principal can call it without being a member. It checks both quorum (total votes >= 10) and approval rate (yes votes >= 60%). On success the proposal is marked `executed: true` and `passed: true/false` accordingly. If passed, `apply-proposal-effects` runs to activate/deactivate tracks or update genre weights.

- **Parameters:**
  - `proposal-id` — ID of the proposal to finalize
- **Returns:** `(ok bool)` — `true` if the proposal passed, `false` if it failed
- **Errors:** `ERR-PROPOSAL-NOT-FOUND`; `ERR-ALREADY-EXECUTED`; `ERR-PROPOSAL-ACTIVE` if the voting window has not yet closed

---

### Read-Only Functions

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-member` | `user: principal` | `(optional {...})` | Full membership record for the given principal |
| `get-is-member` | `user: principal` | `bool` | Whether the given principal is an active member |
| `get-member-count` | none | `uint` | Current count of active members |
| `get-proposal` | `proposal-id: uint` | `(optional {...})` | Full proposal record |
| `get-proposal-count` | none | `uint` | Total proposals created |
| `get-proposal-status` | `proposal-id: uint` | `(ok {...})` | Live summary including active status, vote tallies, approval percentage, quorum met, executed, and passed flags |
| `get-vote` | `proposal-id: uint`, `voter: principal` | `(optional {...})` | Vote record for a specific member on a specific proposal |
| `get-rotation-track` | `track-id: uint` | `(optional {...})` | Rotation track record including active status and play count |
| `get-discovery-track` | `track-id: uint` | `(optional {...})` | Discovery track record including active status |
| `get-track-count` | none | `uint` | Total tracks submitted across both pools |
| `get-genre` | `genre-id: uint` | `(optional {...})` | Genre record including name, weight, and timestamps |
| `get-genre-count` | none | `uint` | Total genres registered |
| `get-governance-params` | none | `{...}` | All governance constants in a single response |

#### `get-proposal-status` Response Shape

```clarity
{
  is-active:    bool,   ;; true if voting window is still open
  yes-votes:    uint,
  no-votes:     uint,
  total-votes:  uint,
  approval-pct: uint,   ;; integer percentage 0-100
  quorum-met:   bool,
  executed:     bool,
  passed:       bool
}
```

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for front-end integration)
- [Stacks CLI](https://github.com/hirosystems/stacks.js) (optional, for manual broadcast)

### Install Clarinet

**macOS (Homebrew)**

```bash
brew install clarinet
```

**Linux / macOS (direct binary)**

```bash
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64-glibc.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

**Windows**

Download the latest `.msi` installer from the [Clarinet releases page](https://github.com/hirosystems/clarinet/releases) and run it.

Verify the installation:

```bash
clarinet --version
```

### Clone and Initialize

```bash
git clone https://github.com/your-org/setlistdao.git
cd setlistdao
clarinet check
```

`clarinet check` runs static analysis and type checking against all contracts listed in `Clarinet.toml`.

### Project Structure

```
setlistdao/
├── Clarinet.toml
├── contracts/
│   └── setlist-dao.clar
├── tests/
│   └── setlist-dao_test.ts
└── settings/
    ├── Devnet.toml
    ├── Testnet.toml
    └── Mainnet.toml
```

### Run Tests

```bash
clarinet test
```

For verbose output:

```bash
clarinet test --reporter verbose
```

### Local Console

Launch an interactive REPL pre-loaded with the contract:

```bash
clarinet console
```

---

## Deployment

### Step 1 — Configure Accounts

Edit `settings/Testnet.toml` (or `Mainnet.toml`) to include the deployer account mnemonic:

```toml
[accounts.deployer]
mnemonic = "your twelve or twenty-four word seed phrase here"
```

Keep this file out of version control. Add it to `.gitignore`.

### Step 2 — Verify the Contract

```bash
clarinet check
```

Resolve any warnings before proceeding.

### Step 3 — Deploy to Testnet

```bash
clarinet deployments apply --manifest deployments/default.devnet-plan.yaml
```

For testnet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --manifest deployments/default.testnet-plan.yaml
```

Clarinet will display the transaction ID and contract address on success.

### Step 4 — Deploy to Mainnet

Generate a mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

Review the generated plan file under `deployments/`, then apply it:

```bash
clarinet deployments apply --manifest deployments/default.mainnet-plan.yaml
```

You will be prompted to confirm. The deployer address becomes `CONTRACT-OWNER` and is the only principal that can call `register-genre`.

### Step 5 — Seed the Genre Registry

After deployment, the contract owner must register at least one genre before any tracks can be submitted:

```bash
# In the Clarinet console, or via a signed transaction broadcast to the network
(contract-call? .setlist-dao register-genre "Electronic" u50)
(contract-call? .setlist-dao register-genre "Hip-Hop" u70)
(contract-call? .setlist-dao register-genre "Jazz" u40)
```

---

## Usage Walkthrough

The following sequence illustrates a full governance lifecycle from membership to proposal execution.

**1. Join the DAO**

```clarity
(contract-call? .setlist-dao join-dao)
```

**2. Submit a rotation track**

```clarity
(contract-call? .setlist-dao submit-rotation-track "Midnight Pulse" "Neon Atlas" u1)
;; Returns (ok u1) — track ID 1
```

**3. Propose adding the track to active rotation**

```clarity
(contract-call? .setlist-dao propose-add-to-rotation u1
    "Activate Midnight Pulse"
    "This track has strong community engagement and fits our electronic rotation well.")
;; Returns (ok u1) — proposal ID 1
```

**4. Members cast votes**

```clarity
(contract-call? .setlist-dao cast-vote u1 true)   ;; yes
(contract-call? .setlist-dao cast-vote u1 false)  ;; no
```

**5. Check live status**

```clarity
(contract-call? .setlist-dao get-proposal-status u1)
```

**6. Finalize the proposal after the voting window closes**

```clarity
(contract-call? .setlist-dao finalize-proposal u1)
;; Returns (ok true) if quorum and approval thresholds were met
```

If the proposal passed, the rotation track is now active and will appear as `is-active: true` in `get-rotation-track`.

---

## License

MIT