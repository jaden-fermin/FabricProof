# FabricProof

On-chain manufacturing transparency for the textile industry. FabricProof mints SIP-009 NFTs tied to textile batches, recording material origin, weight, and a cryptographic hash of the off-chain sustainability certificate. Each token serves as a tamper-evident, transferable proof of sustainable sourcing anchored to the Stacks blockchain.

---

## Features

- **Batch registration** — Any producer can register a textile batch with material type, country of origin, weight, and a SHA-256 hash of the off-chain certification document.
- **Third-party auditor network** — The contract owner registers and deactivates accredited sustainability auditors who independently verify batches.
- **Verified minting** — A batch NFT can only be minted after an active auditor marks the batch as verified. Each batch maps to exactly one token.
- **Revocation** — The contract owner or the auditor who verified a batch can revoke it. Revoked tokens cannot be transferred.
- **Full transfer history** — Every token transfer is logged on-chain with sender, recipient, and block height.
- **SIP-009 compliance** — Implements `get-last-token-id`, `get-token-uri`, `get-owner`, and `transfer` per the Stacks NFT standard.
- **Operator approvals** — Token owners can approve operators to act on their behalf.

---

## Contract Functions

### Auditor Management

| Function | Parameters | Description |
|---|---|---|
| `register-auditor` | `auditor: principal`, `name: string-ascii 64` | Registers a new sustainability auditor. Contract owner only. |
| `deactivate-auditor` | `auditor: principal` | Marks an auditor as inactive. Contract owner only. |
| `get-auditor` | `auditor: principal` | Returns the auditor record, or `none` if not found. |
| `is-active-auditor` | `auditor: principal` | Returns `true` if the principal is a currently active auditor. |

---

### Batch Lifecycle

| Function | Parameters | Description |
|---|---|---|
| `register-batch` | `material: string-ascii 64`, `origin-country: string-ascii 32`, `weight-kg: uint`, `cert-hash: buff 32` | Registers a new textile batch in `STATUS-PENDING`. Returns the new batch ID. |
| `verify-batch` | `batch-id: uint`, `notes: string-ascii 256` | Sets batch status to `STATUS-VERIFIED` and records the auditor and audit notes. Active auditors only. |
| `revoke-batch` | `batch-id: uint` | Sets batch status to `STATUS-REVOKED`. Callable by the contract owner or the auditor who verified the batch. |

**Batch status codes**

| Constant | Value | Meaning |
|---|---|---|
| `STATUS-PENDING` | `u0` | Registered, awaiting audit |
| `STATUS-VERIFIED` | `u1` | Approved by an active auditor |
| `STATUS-REVOKED` | `u2` | Certification withdrawn |

---

### Minting

| Function | Parameters | Description |
|---|---|---|
| `mint-batch-token` | `batch-id: uint` | Mints a SIP-009 NFT for a verified batch. Only the original batch producer may call this. Each batch can only be minted once. Returns the new token ID. |

---

### SIP-009 NFT Interface

| Function | Parameters | Description |
|---|---|---|
| `get-last-token-id` | — | Returns the highest token ID minted so far. |
| `get-token-uri` | `token-id: uint` | Returns the metadata URI for the token in the form `{base-uri}{token-id}.json`. |
| `get-owner` | `token-id: uint` | Returns the current owner principal of the token. |
| `transfer` | `token-id: uint`, `sender: principal`, `recipient: principal` | Transfers token ownership. Blocked if the underlying batch is revoked. Logs the transfer event on-chain. |

---

### Operator Approvals

| Function | Parameters | Description |
|---|---|---|
| `set-approval-for-all` | `operator: principal`, `approved: bool` | Grants or revokes an operator's approval to manage the caller's tokens. |
| `is-approved-for-all` | `owner: principal`, `operator: principal` | Returns `true` if the operator is approved for the owner. |

---

### Admin

| Function | Parameters | Description |
|---|---|---|
| `set-base-uri` | `new-uri: string-ascii 256` | Updates the base URI used for token metadata. Contract owner only. |

---

### Read-Only Queries

| Function | Parameters | Description |
|---|---|---|
| `get-batch` | `batch-id: uint` | Returns the full batch record. |
| `get-batch-by-token` | `token-id: uint` | Returns the batch record linked to a token. |
| `get-token-batch-id` | `token-id: uint` | Returns the batch ID linked to a token. |
| `get-last-batch-id` | — | Returns the highest batch ID registered so far. |
| `is-batch-verified` | `batch-id: uint` | Returns `true` if the batch status is `STATUS-VERIFIED`. |
| `is-batch-revoked` | `batch-id: uint` | Returns `true` if the batch status is `STATUS-REVOKED`. |
| `get-transfer-event` | `token-id: uint`, `index: uint` | Returns a specific transfer log entry by index. |
| `get-transfer-count` | `token-id: uint` | Returns the total number of transfer events recorded for a token. |

---

## Error Codes

| Constant | Code | Condition |
|---|---|---|
| `ERR-NOT-OWNER` | `u100` | Caller is not the contract owner |
| `ERR-NOT-AUTHORIZED` | `u101` | Caller lacks permission for the action |
| `ERR-BATCH-NOT-FOUND` | `u102` | Batch ID does not exist |
| `ERR-BATCH-ALREADY-EXISTS` | `u103` | Batch ID already registered |
| `ERR-INVALID-PARAMS` | `u104` | One or more parameters failed validation |
| `ERR-TOKEN-NOT-FOUND` | `u105` | Token ID does not exist |
| `ERR-NOT-TOKEN-OWNER` | `u106` | Caller does not own the token |
| `ERR-AUDITOR-NOT-FOUND` | `u107` | Auditor principal not registered |
| `ERR-AUDITOR-EXISTS` | `u108` | Auditor principal already registered |
| `ERR-BATCH-NOT-VERIFIED` | `u109` | Batch must be verified before minting |
| `ERR-BATCH-REVOKED` | `u110` | Action blocked because the batch is revoked |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- [Node.js](https://nodejs.org/) 18 or later (optional, for off-chain tooling)

### Setup

```bash
# Install Clarinet via Homebrew (macOS/Linux)
brew install clarinet

# Or install via cargo
cargo install clarinet

# Clone the repository
git clone https://github.com/your-org/fabricproof.git
cd fabricproof

# Verify the project structure
clarinet check
```

### Project Structure

```
fabricproof/
  contracts/
    fabricproof.clar      # Main contract
  tests/
    fabricproof_test.ts   # Clarinet tests
  Clarinet.toml           # Project configuration
  package.json
```

### Run Tests

```bash
clarinet test
```

---

## Deployment

### Local Devnet

```bash
# Start a local Stacks devnet
clarinet devnet start

# The contract is deployed automatically to the devnet
# as configured in Clarinet.toml
```

### Testnet

1. Fund a Stacks testnet wallet at the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Set your deployer mnemonic in a `.env` file (never commit this file):

```env
DEPLOYER_MNEMONIC="your twenty four word mnemonic phrase here"
```

3. Deploy using the Stacks CLI:

```bash
npm install -g @stacks/cli

stx deploy_contract \
  --contract_name fabricproof \
  --source contracts/fabricproof.clar \
  --network testnet \
  --fee 2000
```

### Mainnet

Replace `--network testnet` with `--network mainnet` in the command above, and ensure the deployer wallet holds sufficient STX to cover the transaction fee.

After deployment, the `tx-sender` of the deploy transaction becomes `CONTRACT-OWNER`. Record the deployed contract address and update `token-base-uri` via `set-base-uri` before registering auditors or onboarding producers.

---

## Typical Workflow

1. **Deploy** the contract. The deploying principal becomes the contract owner.
2. **Register auditors** — call `register-auditor` for each accredited third-party auditor.
3. **Register a batch** — a producer calls `register-batch` with material details and a SHA-256 hash of their certification PDF.
4. **Verify the batch** — an active auditor calls `verify-batch` with audit notes.
5. **Mint the token** — the producer calls `mint-batch-token`. The returned token ID represents certified provenance for that textile batch.
6. **Transfer** — token holders transfer the NFT through the supply chain. Revoked batches block further transfers automatically.
7. **Revoke if needed** — the contract owner or original auditor calls `revoke-batch` if certification is withdrawn.

---

## License

MIT