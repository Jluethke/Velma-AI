/**
 * Flow contribution ownership — the FlowFabric-side computation.
 *
 * The TS twin of the Atlas-side model (CAIRN/cairn/tools/flow_ownership.py) and the
 * reference semantics for the on-chain split to come (SkillRegistry.owningOrg +
 * Marketplace split router). Given a flow's manifest (which now carries owning_org,
 * parent_flow, contribution_policy and contributors) plus the owning org's policy and
 * membership, it returns a deterministic basis-point breakdown of who owns what share
 * of the flow's royalties.
 *
 * THE RULE (identical to the Atlas side, so both compute the same answer):
 *   - No owning_org (public flow)                 -> no company leg; 100% to contributors.
 *   - owning_org set, a member contributed        -> company leg = the policy's company_bps.
 *   - owning_org set, only non-members contributed -> no company leg (a company cannot take
 *                                                     a stranger's delta beyond its policy).
 *   - owning_org set, no policy resolvable         -> no company leg.
 *   The contributor leg (10000 - company_bps) is split among contributors by weight.
 *   A per-flow contribution_policy overrides the org's default. Consent = the published
 *   split: the policy is visible before anyone contributes, which is what makes the
 *   company leg enforceable — no silent assignment.
 */
import type {
  SkillManifest,
  ContributionPolicy,
  FlowContributor,
} from "./manifest-index.js";

const BPS_TOTAL = 10000;

export interface OwnershipShare {
  id: string;
  bps: number;
  pct: number;
}

export interface OwnershipBreakdown {
  flow: string;
  owning_org: string | null;
  parent_flow: string | null;
  /** how the company leg was decided, for auditability */
  policy_source:
    | "public_flow"
    | "member_policy"
    | "non_member_no_company_leg"
    | "unregistered_no_company_leg";
  company: { org: string; bps: number; pct: number } | null;
  contributors: OwnershipShare[];
}

export interface OrgContext {
  /** the owning org's default split (from OrgRegistry / register_org); null if unregistered */
  policy?: ContributionPolicy | null;
  /** the owning org's members; a member's contribution carries the company leg */
  members?: string[];
}

function norm(s: string): string {
  return (s || "").trim().toLowerCase();
}

/**
 * Compute the ownership breakdown of one flow.
 * @param manifest   the flow manifest (carries owning_org, contribution_policy, contributors)
 * @param org        the owning org's policy + membership (ignored for public flows)
 * @param publisher  the sole contributor to credit when the manifest lists none
 */
export function computeOwnership(
  manifest: Pick<
    SkillManifest,
    "name" | "owning_org" | "parent_flow" | "contribution_policy" | "contributors"
  >,
  org: OrgContext = {},
  publisher?: string,
): OwnershipBreakdown {
  const owningOrg = manifest.owning_org ? manifest.owning_org.trim() : null;

  // Contributors: the manifest's provenance, or the sole publisher as a fallback.
  let contributors: FlowContributor[] = (manifest.contributors ?? []).filter(
    (c) => c && c.id && c.weight > 0,
  );
  if (contributors.length === 0 && publisher) {
    contributors = [{ id: publisher, weight: 1 }];
  }

  // Decide the company leg.
  let companyBps = 0;
  let policySource: OwnershipBreakdown["policy_source"] = "public_flow";
  if (owningOrg) {
    const policy: ContributionPolicy | null =
      manifest.contribution_policy ?? org.policy ?? null;
    if (policy) {
      const members = new Set((org.members ?? []).map(norm));
      const hasMemberContribution = contributors.some((c) => members.has(norm(c.id)));
      if (hasMemberContribution) {
        companyBps = policy.company_bps;
        policySource = "member_policy";
      } else {
        policySource = "non_member_no_company_leg";
      }
    } else {
      policySource = "unregistered_no_company_leg";
    }
  }

  const contributorLeg = BPS_TOTAL - companyBps;
  const totalWeight = contributors.reduce((s, c) => s + c.weight, 0) || 1;

  const shares: OwnershipShare[] = contributors.map((c) => {
    const bps = Math.round(contributorLeg * (c.weight / totalWeight));
    return { id: c.id, bps, pct: Math.round(bps / 100 * 100) / 100 };
  });

  return {
    flow: manifest.name,
    owning_org: owningOrg,
    parent_flow: manifest.parent_flow ?? null,
    policy_source: policySource,
    company:
      companyBps > 0 && owningOrg
        ? { org: owningOrg, bps: companyBps, pct: Math.round(companyBps / 100 * 100) / 100 }
        : null,
    contributors: shares,
  };
}
