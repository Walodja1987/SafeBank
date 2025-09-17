> ⚠️ **WARNING**: This contract has not been audited yet! Use at your own risk. If you find any issues, please open an Issue.

# SafeBank: A Coercion- & Hack-Resistant Wallet

The first supervised, self-custodial wallet designed to withstand coercion, wallet compromise, and access loss.

## Problem

Self-custody is one of crypto's core promises, but it exposes users to three main threats:

- **Coercion**: An attacker forces you to transfer funds under duress ("wrench attack").
- **Wallet Compromise**: An attacker gains control of your private key through hacking, phishing, or theft.
- **Wallet Access Loss**: You lose the ability to sign transactions due to lost keys, hardware failure, or other reasons. ([Example](https://x.com/cointelegraph/status/1955713535071125599?s=46&t=OYBXFd9JYdH05XmTzs2yaQ))

If any of these occur with a traditional wallet (EOA or a weak multisig), funds can be stolen or locked forever.

## Solution

SafeBank is a self-custodial smart contract wallet that introduces time-delayed withdrawals with an invisible layer of security through a trusted off-chain guardian (e.g., a bank, a friend or family member). It's specifically designed to protect users against coercion attacks, wallet compromises and wallet access loss without sacrificing self-custody.

### Core Features

- **Withdrawal Delay**: 10-day delay before funds move.
- **Guardian Oversight**: Any transaction not pre-announced to the guardian triggers a silent alert. The guardian can cancel suspicious withdrawals on day 9, one day before they become executable.
- **Emergency Mode**: After cancel, vault locks and allows a full sweep to a pre-set emergency wallet. After 2 days, vault returns to normal mode if unused.

SafeBank's asymmetric design ensures the guardian's role is purely defensive. They can only intervene to cancel within the defined safety window and can never permanently prevent the rightful owner from accessing funds, ensuring true censorship-resistance.

## How It Works

### Normal Withdrawal

- Pre-notify guardian off-chain with details:
   - Destination address
   - Asset
   - Amount
   - Expected submission time window
- Submit withdrawal request (on-chain).
- Wait the 10-day withdrawal delay.
- Guardian monitors for deviations from pre-announced parameters.
- Execute withdrawal within the 1-day execution window once delay has passed without cancellation.

### Scenario 1 — Coercion (Wrench Attack)

**Situation**: An attacker physically forces the owner to submit a withdrawal request to the attacker's address.

**SafeBank mechanics**:
- Withdrawal request enters the mandatory 10-day delay queue.
- Guardian's monitoring detects that the request is either unannounced or mismatches the agreed parameters (destination, asset, amount, or timing).
- Guardian flags the request as hostile and escalates to law enforcement or pre-arranged security contacts.
- Victim is rescued (see note below)
- On day 9, within the final 24-hour cancel window, the guardian cancels the withdrawal.
- After the 2-day emergency exit window, which is triggered after cancellation, the vault automatically returns to normal operation.

**Outcome**: Victim gains critical time for rescue and retains all funds.

> **Note**: If the victim is not rescued during the withdrawal delay and there is a credible chance they could be freed if the attackers receive the funds, the guardian may opt to let the withdrawal proceed. To extend the rescue window, the SafeBank owner can configure a longer delay (up to 30 days) at wallet creation.

### Scenario 2 — Owner Wallet Compromise

**Situation**: An attacker gains full control of the owner's private key (e.g., via malware or leaked seed phrase).

**SafeBank mechanics**:
- Attacker submits a withdrawal request to their address.
- Guardian detects it as unannounced or suspicious through continuous monitoring.
- Guardian cancels the withdrawal on day 9.
- Vault enters emergency mode, blocking further normal withdrawals.
- The real owner either uses the emergency wallet to sweep funds into secure custody or the guardian initiates an ownership transfer (which must be confirmed by the emergency wallet owner during a 10-day approval window).

**Outcome**: Even with full key compromise, attacker cannot instantly drain funds; guardian intervention prevents loss.

### Scenario 3 — Owner Wallet Access Loss

**Situation**: The owner loses access to their wallet (e.g., hardware failure, lost seed phrase) and cannot sign transactions. The funds remain safe in SafeBank, but the owner can no longer perform normal withdrawals or trigger the emergency exit.

**SafeBank mechanics**:
- The guardian initiates an ownership transfer.
- SafeBank opens a 10-day confirmation window during which the emergency wallet can approve the transfer.
- If the emergency wallet owner confirms at any time within that window (via direct call or ERC-1271 signature if it's a contract wallet), the ownership transfer executes immediately.

**Outcome**: Recovery can happen instantly once the emergency wallet confirms. If the confirmation window expires without approval, the request automatically expires and ownership remains unchanged. The guardian must re-initiate if recovery is still required.

> **Important**: The owner and the emergency wallet must be controlled by completely separate keys and seed phrases. If they share the same key material, then losing access to the owner wallet automatically means losing access to the emergency wallet, eliminating the recovery path entirely.

## Censorship-Resistance

SafeBank is designed to ensure that the guardian cannot permanently block the owner from moving their funds.

If a guardian tries to cancel a valid pending withdrawal, SafeBank enters into emergency mode for a 2-day period. During this period, the so-called emergency sweep window, the owner can immediately transfer all assets to the preconfigured emergency wallet without any further approvals.

This guarantees that even if the guardian acts maliciously or attempts to censor the owner, the owner retains a time-bound, censorship-resistant escape path.

## Key Actions

### Guardian Cancel
- Can only happen in the last 24h before a withdrawal becomes executable.
- Switches SafeBank into emergency mode for 2 days.
- In emergency mode, no new withdrawals can be submitted.
- Only action allowed: emergency exit sweep.
- After the 2-day emergency exit window, which is triggered after cancellation, the vault automatically returns to normal operation.

### Emergency Exit Sweep
- Instantly transfers all specified assets to the emergency wallet.
- Can be triggered by owner or emergency wallet.
- Cannot be cancelled by anyone, including owner and guardian.
- After 2 days, vault returns to normal mode if unused.

## Who Is SafeBank For

SafeBank is designed for:
- Long-term crypto holders who rarely move funds and want maximum safety.
- Individuals at risk of physical coercion ("wrench attacks").
- Security-conscious investors holding significant assets.
- Institutions or family offices with operational security protocols.

It is not intended for high-frequency trading or situations where instant liquidity is required.

## Key Roles

### Owner
The address with primary control of the SafeBank vault, typically an EOA or a secure multisig.

- Authorized to initiate withdrawals, execute them after the configured delay, and trigger emergency sweeps.
- The owner wallet must never share a seed phrase, private key, or custody arrangement with the guardian or the emergency wallet. Without this separation, a single compromise or loss could defeat multiple layers of protection.
- The owner should maintain secure, pre-agreed off-chain communication with the guardian for announcing planned withdrawals.

### Guardian
A trusted party (e.g., friend, family member, bank, or institution) who:
- Monitors on-chain activity.
- Cancels suspicious withdrawals in the late stage.
- Cannot block valid withdrawals indefinitely.
- Cannot move funds themselves.

> **Note**: Institutional-grade service providers, such as regulated crypto banks or custody firms, are particularly well-suited to act as guardians. They can offer 24/7 monitoring, redundant infrastructure, and established security protocols that may be difficult for individuals to maintain.

### Emergency Wallet
Pre-set destination for emergency sweeps. During emergency mode, this is the only address that can receive funds from the vault.

- Should be implemented as a secure multisig or another SafeBank vault, never as a single-key EOA.
- Must be fully independent from both the owner wallet and the guardian's keys. Using the same seed phrase or shared custody defeats the recovery purpose (if the owner wallet is lost or compromised, the emergency wallet could be lost too).
- Keep under strict security with offline storage or institutional-grade custody, but ensure it can be accessed quickly when an emergency sweep is needed.

## Guardian Policy Agreements

SafeBank allows owners and guardians to define clear off-chain policy rules that simplify monitoring and reduce false positives. Instead of the guardian reviewing every transaction, they only need to focus on withdrawals that fall outside pre-agreed parameters.

Typical policy dimensions may include:
- **Recipient allowlists** — e.g., custody accounts, personal wallets, or trusted exchanges.
- **Transaction limits** — daily or per-request caps (e.g., ≤$5k auto-approved).
- **Asset scope** — specify which ERC20/ERC721 tokens can be withdrawn without prior announcement.
- **Rate limits** — e.g., maximum 3 withdrawals per week.
- **Time windows** — define operating hours; outside of them, requests are treated as suspicious.
- **Novelty detection** — new destinations or unusual asset types default to "suspicious."

> **Note**: These policies are agreed off-chain between owner and guardian. The contract itself remains neutral and only enforces cancellations during the safety window. Any unannounced or out-of-policy withdrawal should be canceled by the guardian.

This structure ensures the guardian's role remains efficient and purely defensive:
- Legit transactions (within policy) require no action.
- Suspicious transactions (outside policy) are canceled.
- The guardian never gains proactive spending rights.

## SafeBank's Security Guarantees

### Coercion
- **Description**: An attacker forces the owner to initiate a withdrawal to their address under duress.
- **EOA/Multisig**: With a normal EOA or multisig, funds can be stolen instantly.
- **SafeBank**: SafeBank enforces a withdrawal delay (e.g., 10 days) with a guardian-controlled cancellation right. Even under coercion, the guardian can block the transfer, forcing funds to remain safe or be routed to the emergency wallet.

### Owner Wallet Compromise
- **Description**: An attacker gains full control of the owner's private key.
- **EOA/Multisig**: With a normal EOA or multisig, funds can be stolen instantly.
- **SafeBank**: SafeBank's delay + guardian oversight model prevents immediate theft; the guardian can cancel unauthorized requests before they execute, and the real owner can escape via the emergency exit path.

### Owner Wallet Access Loss
- **Description**: The owner loses access to their wallet (hardware failure, lost keys, etc.).
- **EOA/Multisig**: With normal wallets, funds may be permanently inaccessible.
- **SafeBank**: SafeBank enables recovery via guardian-proposed ownership transfer or emergency exit initiated by the emergency wallet, ensuring funds remain accessible without the original owner key.

## Security Assumptions

These guarantees hold if:
- Guardian is available, responsive, and uncompromised during the relevant window.
- Emergency wallet is a secure multisig or another SafeBank vault under independent key control.
- At least one recovery actor (guardian or emergency wallet) remains operational.

## Residual Risks in SafeBank

While SafeBank offers substantial security improvements over EOAs and multisigs, certain scenarios can still lead to loss of funds or temporary disruption. These residual risks arise when the key assumptions underpinning SafeBank's core protections, such as guardian availability, emergency wallet integrity, and independent key control, are violated.

Below is the list of acknowledged residual risks:

### Guardian Unavailability During Coercion or Owner Compromise
- **Description**: If the user is coerced or their owner wallet is compromised and the guardian cannot act (lost access, unavailable, offline), the attacker can force a withdrawal that will execute after the delay.
- **Impact**: Loss of funds after the delay period.
- **Mitigation**: Guardian must be highly reliable and well-staffed; redundant and globally distributed signers who are unlikely to be unavailable simultaneously.

### Guardian Compromise
- **Description**: If the guardian's wallet is compromised, the attacker can cancel a legitimate pending withdrawal request, triggering emergency mode.
- **Impact**: Temporary disruption of normal withdrawals; owner can escape be triggering the emergency exit process. Guardian cannot steal funds directly.
- **Mitigation**: Use a robust multisig for the guardian role, with keys distinct from both the owner and emergency wallet.

### Emergency Wallet Compromise
- **Description**: If emergency mode is activated and the designated emergency wallet is a compromised EOA (single-key account), an attacker controlling that key can immediately sweep all funds once the emergency exit path is triggered—whether initiated by the owner or by the emergency wallet itself.
- **Impact**: Full loss of funds.
- **Mitigation**: Use another SafeBank or a secure multisig as emergency wallet. Never use an EOA as the emergency wallet.

### Owner loses access & guardian unavailable
- **Description**: Both key recovery actors are offline; no one can authorize withdrawals or emergency exits.
- **Impact**: Funds locked until one party regains control.
- **Mitigation**: Establish off-chain contingency plans; consider multi-layer guardianship with backup signers.

### Guardian Monitoring Failure
- **Description**: If an unauthorized withdrawal request is submitted while the guardian's monitoring system or alerting infrastructure is offline or malfunctioning, the guardian may not detect the threat in time to intervene.
- **Impact**: The withdrawal request could proceed to execution without cancellation, resulting in loss of funds if initiated by an attacker.
- **Mitigation**: Operate redundant monitoring systems with independent alert channels; distribute monitoring responsibilities among multiple parties to avoid single points of failure.

### Guardian-Attacker Collusion
- **Description**: If the attacker controls the owner wallet and the guardian colludes, the guardian can allow the attacker's withdrawal request to execute after the delay, bypassing SafeBank's protections. If the attacker controls the emergency wallet, the colluding guardian can deliberately cancel a pending withdrawal to trigger emergency mode, enabling the attacker to sweep funds immediately via the compromised emergency wallet.
- **Impact**: Full loss of funds in either case.
- **Mitigation**: Use independent, trusted parties for guardian and both wallets; maintain strong operational security and strict separation of control.

### Chain/infra downtime
- **Description**: Sequencer outages, network partitions, or wallet infra failure during the day-9 window.
- **Impact**: Guardian can miss the cancel window; owner can miss the 1-day execution window.
- **Mitigation**: Use chains with strong liveness; run multiple RPC providers; guardian bot with redundancy and early warnings (e.g., T-36h, T-12h reminders).

### Misconfigured Roles
- **Description**: Setup with overlapping keys (e.g., same seed phrase controlling owner, guardian, and/or emergency wallet) reduces role separation guarantees.
- **Impact**: Single key compromise could bypass multiple security layers.
- **Mitigation**: Strict key segregation; ideally, keys held by different entities with independent operational security.

### Other Usage Specific Risks

#### Unexpected Asset Behavior
- **Description**: Rebase tokens, transfer restrictions, or ERC20/721 noncompliance can cause withdrawal to fail.
- **Impact**: Specific assets may be stuck until manually handled.
- **Mitigation**: User due diligence when depositing.

#### User Error
- **Description**: Duplicate tokens in request, wrong address, too short execution window for large batches, etc.
- **Impact**: Wasted gas, missed withdrawal window. Contract won't revert on inefficient inputs.
- **Mitigation**: RPC simulation before submitting.

## Time Parameters

| Parameter | Default | Purpose |
|-----------|---------|---------|
| `withdrawalDelayInSeconds` | 10 days | Reaction window before execution |
| `executionWindowInSeconds` | 1 day | Limited time to finalize withdrawal |
| `emergencyModeDurationInSeconds` | 2 days | Duration emergency mode remains active |
| `cancelWindowLengthInSeconds` | 1 day | Guardian's window to cancel pending withdrawals |
| `EMERGENCY_UPDATE_MIN_DELAY` | 2 days | Minimum delay before owner can confirm emergency wallet update |
| `EMERGENCY_UPDATE_MAX_WINDOW` | 7 days | Maximum window for emergency wallet update confirmation |
| `OWNER_RECOVERY_MIN_DELAY` | 2 days | Minimum delay before emergency wallet can confirm owner recovery |
| `OWNER_RECOVERY_MAX_WINDOW` | 7 days | Maximum window for owner recovery confirmation |

### Parameter Bounds

Custom time parameters can be defined within the following bounds:

| Parameter | Minimum | Maximum |
|-----------|---------|---------|
| `withdrawalDelayInSeconds` | 1 day | 30 days |
| `executionWindowInSeconds` | 1 hour | 7 days |
| `emergencyModeDurationInSeconds` | 12 hours | 30 days |

## Best Practices

### For Owners:
- Always pre-notify guardian off-chain.
- Use a hardware wallet for the owner key.
- Never set emergency wallet to an EOA you control directly, use another SafeBank vault or a secure multisig.
- The owner and the emergency wallet must be controlled by completely separate keys and seed phrases. If they share the same key material, then losing access to the owner wallet automatically means losing access to the emergency wallet.

### For Guardians:
- Run an always-on monitoring bot.
- Cancel any withdrawal not pre-announced or outside agreed parameters.
- Use a robust multisig with keys held in secure environments.

## Miscellaneous

**Owner Cancellations**: SafeBank does not allow the owner to cancel withdrawals. This choice is deliberate to prevent a compromised owner wallet from being used to block the emergency exit stage through repeated cancellations.

## Conclusion

SafeBank delivers a significant leap forward in self-custodial asset security by addressing the three most critical risks of crypto ownership: coercion, key compromise, and access loss.

Through its combination of withdrawal delays, guardian oversight, and a censorship-resistant emergency escape path, it creates a robust defense that traditional EOAs and multisigs cannot match.

While no system can eliminate every risk, SafeBank's design ensures that a single point of failure—whether human, technical, or procedural—does not immediately lead to a total loss of funds. The layered, asymmetric control model means attackers must overcome multiple independent hurdles, each with different trust assumptions.

SafeBank is therefore best suited for individuals and institutions holding significant assets with a low frequency of movement, and who can commit to following best practices for guardian selection, role separation, and monitoring.

By combining simple, auditable smart contract logic with well-defined operational protocols, SafeBank provides a practical, battle-ready framework for secure long-term crypto custody—without giving up the self-sovereignty that makes crypto valuable in the first place.



# Installation guide

## Installation

It is recommended to install [`pnpm`](https://pnpm.io) through the `npm` package manager, which comes bundled with [Node.js](https://nodejs.org/en) when you install it on your system. It is recommended to use a Node.js version `>=24.2.0`.

Once you have `npm` installed, you can run the following both to install and upgrade `pnpm`:

```console
npm install -g pnpm
```

After having installed `pnpm`, simply run:

```console
pnpm install
```

## Running Deployments

> [!NOTE]
> The deployment script [`deploy.ts`](./scripts/deploy.ts) attempts to automatically verify the contract on the target chain after deployment. If you have not configured an API key, the verification will fail.

**Example Sepolia:**

```console
pnpm deploy:sepolia
```

> The deployment script [`deploy.ts`](./scripts/deploy.ts) includes the `tenderly` Hardhat Runtime Environment (HRE) extension with the `verify` method. Please consider uncommenting and configuring the Tenderly `project`, `username`, `forkNetwork`, `privateVerification`, and `deploymentsDir` attributes in the [`hardhat.config.ts`](./hardhat.config.ts) file before deploying or remove this call. Also, for this plugin to function you need to create a `config.yaml` file at `$HOME/.tenderly/config.yaml` or `%HOMEPATH%\.tenderly\config.yaml` and add an `access_key` field to it. For further information, see [here](https://github.com/Tenderly/hardhat-tenderly/tree/master/packages/hre-extender-v2#installing-tenderly-cli).

> For the deployment on the [ZKsync Era](https://docs.zksync.io/) test network, you must add your to-be-deployed contract artifact to [`deploy-zksync.ts`](./deploy/deploy-zksync.ts), enable `zksync` in the [`hardhat.config.ts`](./hardhat.config.ts#L121) file, and then run `pnpm compile` (in case you face any compilation issues, disable all configurations associated with the [`@tenderly/hardhat-tenderly`](https://github.com/Tenderly/hardhat-tenderly) plugin, including the `import` statement itself; see also [here](https://github.com/matter-labs/hardhat-zksync/issues/998) and [here](https://github.com/matter-labs/hardhat-zksync/issues/1174)). Next, fund your deployer account on ZKsync Era Testnet, setup the ZKsync-related configuration variables accordingly, and simply run `pnpm deploy:zksynctestnet`. Eventually, to verify the contract you can invoke: `npx hardhat verify --network zkSyncTestnet --constructor-args arguments.js <YOUR_CONTRACT_ADDRESS>`. The same approach applies if you want to deploy on the production network, except that you need to run `pnpm deploy:zksyncmain` and use `--network zkSyncMain` for the contract verification.

## Running `CREATE2` Deployments

```console
pnpm xdeploy
```

This template uses the [`xdeployer`](https://github.com/pcaversaccio/xdeployer) Hardhat plugin. Check out the documentation for more information on the specifics of the deployments.

## Configuration Variables

Run `npx hardhat vars set PRIVATE_KEY` to set the private key of your wallet. This allows secure access to your wallet to use with both testnet and mainnet funds during Hardhat deployments.

You can also run `npx hardhat vars setup` to see which other [configuration variables](https://hardhat.org/hardhat-runner/docs/guides/configuration-variables) are available.

## Using a Ledger Hardware Wallet

This template implements the [`hardhat-ledger`](https://hardhat.org/hardhat-runner/plugins/nomicfoundation-hardhat-ledger) plugin. Run `npx hardhat set LEDGER_ACCOUNT` and enter the address of the Ledger account you want to use.

## Mainnet Forking

You can start an instance of the Hardhat network that forks the mainnet. This means that it will simulate having the same state as the mainnet, but it will work as a local development network. That way you can interact with deployed protocols and test complex interactions locally. To use this feature, you need to connect to an archive node.

This template is currently configured via the [`hardhat.config.ts`](./hardhat.config.ts) as follows:

```ts
forking: {
  url: vars.get("ETH_MAINNET_URL", ethMainnetUrl),
  // The Hardhat network will by default fork from the latest mainnet block
  // To pin the block number, specify it below
  // You will need access to a node with archival data for this to work!
  // blockNumber: 14743877,
  // If you want to do some forking, set `enabled` to true
  enabled: false,
},
```

## Contract Verification

Change the contract address to your contract after the deployment has been successful. This works for both testnet and mainnet. You will need to get an API key from [etherscan](https://etherscan.io), [snowtrace](https://snowtrace.io) etc.

**Example:**

```console
npx hardhat verify --network ethMain --constructor-args arguments.js <YOUR_CONTRACT_ADDRESS>
```

## Contract Interaction

This template includes an [example script](./scripts/interact.ts) that shows how to interact programmatically with a deployed contract. You must customise it according to your contract's specifications. The script can be simply invoked via:

```console
npx hardhat run scripts/interact.ts --network <network_name>
```

## Foundry

This template repository also includes the [Foundry](https://github.com/foundry-rs/foundry) toolkit as well as the [`@nomicfoundation/hardhat-foundry`](https://hardhat.org/hardhat-runner/docs/advanced/hardhat-and-foundry) plugin.

> If you need help getting started with Foundry, I recommend reading the [📖 Foundry Book](https://getfoundry.sh).

### Dependencies

```console
make update
```

or

```console
forge update
```

### Compilation

```console
make build
```

or

```console
forge build
```

### Testing

To run only TypeScript tests:

```console
pnpm test:hh
```

To run only Solidity tests:

```console
pnpm test:forge
```

or

```console
make test-forge
```

To additionally display the gas report, you can run:

```console
make test-gasreport
```

### Deployment and Etherscan Verification

Inside the [`scripts/`](./scripts) folder are a few preconfigured scripts that can be used to deploy and verify contracts via Foundry. These scripts are required to be _executable_ meaning they must be made executable by running:

```console
make scripts
```
