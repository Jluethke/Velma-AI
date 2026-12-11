# Contribution Ownership + Partial Company Assignment — FlowFabric design spec

DRAFT FOR APPROVAL. Owner request, 10 Dec 2026. Not built yet — this is the plan.

## Goal

When an individual modifies, updates, or improves a **corporate flow** (a flow a company owns), their contribution earns **them** ownership/royalty in the FlowFabric version of that flow — but with a defined **partial assignment to the company they are with**. The split is attributed by validated provenance, set by a pre-published policy, and recorded on-chain when the flow graduates. No one reconstructs "what is his vs the company's" after the fact; it is deterministic.

## What already exists (build on, do not reinvent)

- **Per-step contribution provenance** — SDK `provenance_store` records who contributed each node; status can be `consensus_validated`.
- **Trust-weighted BFT consensus** — `ValidationRegistry` (`CONSENSUS_THRESHOLD_BPS`), `TrustOracle` (trust weighting), `GovernanceDAO` (`VOTING_PERIOD`, `QUORUM_BPS`). Validators converge independently; no single validator moves a score.
- **Single-creator royalties** — `Marketplace.creatorRoyalties(skillId) -> (creator, amount)`, `claimRoyalties(skillId)`, `RoyaltiesClaimed(creator, amount)` event. Keyed by `skillId` (bytes32).
- **Registries** — `SkillRegistry`, `NodeRegistry`. Earning per validated step via TRUST / `LifeRewards`.
- **Patent Family F (filed, App 19/639,162)** — trust-weighted BFT consensus + decentralized skill validation.

## The gap

Royalties are single-creator, one payee per `skillId`. There is no concept of (a) a flow being company-owned, (b) a derivative split between the contributor and that company, or (c) a company entity on-chain to hold its share. That is the whole of what is missing.

## Design — three pieces

### 1. Corporate-flow ownership policy (the split rule)

- Extend `SkillRegistry` per `skillId` with `owningOrg` (address, 0x0 if none/public) and `contributionPolicy`.
- `contributionPolicy` = `{ contributorBps, companyBps }`, summing to 10000, the split that applies to **derivatives** of a corporate flow. Set from the company's seat terms; a per-flow override is allowed. Owner sets the default (e.g. 50/50 — placeholder until owner fixes it).
- When an individual creates a derivative (fork/modify) of a corporate flow, the derivative's royalties are split per the policy: contributor leg `contributorBps`, company leg `companyBps`.
- The contributor leg and its weights come from **provenance** (validated contributions), not a manual claim.

### 2. Company / employer entity on-chain

- `OrgRegistry` (new, or extend `NodeRegistry`): an org address, its `members` (contributor addresses "with" the company), and the org's default `contributionPolicy`.
- **Membership is the "they're with" relationship.** If the contributor is a member of the `owningOrg` at contribution time, the company-assignment leg applies. If an **outside** (non-member) contributor improves the flow, the policy decides (default: no company leg, pure contributor — a company cannot claim a stranger's work beyond its published policy).
- The company's Atlas seat sets its default policy; the contributor always sees the split **before** contributing.

### 3. Royalty router (single-creator → split payout)

- Add `splits[skillId]` = list of `{ payee, bps }`. For a corporate derivative: `[{contributor, contributorBps}, {owningOrg, companyBps}]`; with multiple contributors, the contributor leg sub-splits by provenance weight.
- `claimRoyalties(skillId)` pays each payee their bps share; emit `RoyaltiesClaimed(payee, amount)` per payee.
- **Backward compatible:** a `skillId` with no `splits` entry falls back to today's single-creator path. Nothing existing breaks.

## End-to-end flow

1. Company registers a corporate flow (`SkillRegistry`, `owningOrg = company`, `policy = default`).
2. An employee/contributor forks or modifies it → new derivative `skillId`, `parent = original`; contributions recorded in provenance.
3. Validators reach trust-weighted consensus on the derivative (existing BFT path) → it graduates.
4. At graduation/mint, the router writes `splits[derivative]` from policy + provenance: contributor leg (sub-split by weight) + company leg.
5. Revenue on the derivative → `claimRoyalties` pays contributor(s) + company per bps.
6. The split is recorded on-chain: who owns what percent of the derivative — the ownership statement.

## Consent, governance, edge cases

- **Consent = the published split.** The policy is visible before a contributor contributes, which is what makes the company leg enforceable (and avoids the PA quasi-contract / "no disclosed terms" problem seen in the operator matter). No silent assignment.
- **Outside contributor to a corporate flow:** policy decides; default is no company leg. The company never captures a non-member's delta beyond what was published.
- **Leaving the company:** splits already written on-chain vest and stay; future derivatives follow then-current membership.
- **Disputes:** the provenance + consensus record is the evidence packet. Contribution is attributed, the split is pre-published, so the division is deterministic, not argued.

## Build order

- **P0** — `OrgRegistry` (orgs + members + default policy); `SkillRegistry` gains `owningOrg` + `contributionPolicy`.
- **P0** — `Marketplace` `splits` table + split-aware `claimRoyalties` + per-payee events; single-creator fallback kept.
- **P1** — SDK derivation recorder (parentSkillId + contributor weights from provenance) + a graduation hook that writes `splits`.
- **P1** — Atlas company-seat UI to set the policy; contributor ownership view ("your share of each corporate flow you touched").
- **P2** — outside/non-member policy, vesting-on-exit, dispute-export (provenance + consensus packet).

## Patent tie-in

Continuation candidate on Family F: "fractional contribution ownership with policy-based employer co-assignment, computed from validated provenance." The whitepaper already lists validated dynamic flow composition as a continuation candidate; this adds the ownership-split claim.

## Strategic note

This productizes the operator dispute. Instead of reconstructing "what is his vs ours" after a falling-out, every contributor's share of a corporate flow is attributed by provenance, split by a pre-published policy, and written on-chain the moment it graduates. The company keeps the system; the contributor keeps a defined, visible share of their own delta; neither side argues it later.
