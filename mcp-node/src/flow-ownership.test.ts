import { describe, it, expect } from "vitest";
import { computeOwnership } from "./flow-ownership.js";
import { normalizePolicy, normalizeContributors } from "./manifest-index.js";
import type { ContributionPolicy } from "./manifest-index.js";

const POLICY: ContributionPolicy = { contributor_bps: 7000, company_bps: 3000 };

describe("computeOwnership", () => {
  it("public flow (no owning_org): 100% to the sole contributor, no company leg", () => {
    const o = computeOwnership(
      { name: "f", owning_org: null, parent_flow: null, contribution_policy: null, contributors: [] },
      {},
      "alice",
    );
    expect(o.company).toBeNull();
    expect(o.policy_source).toBe("public_flow");
    expect(o.contributors).toEqual([{ id: "alice", bps: 10000, pct: 100 }]);
  });

  it("corporate flow, member contributor: the company leg applies", () => {
    const o = computeOwnership(
      {
        name: "f",
        owning_org: "acme",
        parent_flow: "orig",
        contribution_policy: null,
        contributors: [{ id: "bob", weight: 1 }],
      },
      { policy: POLICY, members: ["bob"] },
    );
    expect(o.policy_source).toBe("member_policy");
    expect(o.company).toEqual({ org: "acme", bps: 3000, pct: 30 });
    expect(o.contributors).toEqual([{ id: "bob", bps: 7000, pct: 70 }]);
  });

  it("corporate flow, non-member contributor: no company leg (stranger keeps their whole share)", () => {
    const o = computeOwnership(
      {
        name: "f",
        owning_org: "acme",
        parent_flow: null,
        contribution_policy: null,
        contributors: [{ id: "carol", weight: 1 }],
      },
      { policy: POLICY, members: ["bob"] },
    );
    expect(o.policy_source).toBe("non_member_no_company_leg");
    expect(o.company).toBeNull();
    expect(o.contributors).toEqual([{ id: "carol", bps: 10000, pct: 100 }]);
  });

  it("owning_org set but unregistered (no policy): no company leg", () => {
    const o = computeOwnership(
      {
        name: "f",
        owning_org: "acme",
        parent_flow: null,
        contribution_policy: null,
        contributors: [{ id: "bob", weight: 1 }],
      },
      { members: ["bob"] }, // no policy resolvable
    );
    expect(o.policy_source).toBe("unregistered_no_company_leg");
    expect(o.company).toBeNull();
  });

  it("multi-contributor: the contributor leg is split by weight", () => {
    const o = computeOwnership(
      {
        name: "f",
        owning_org: "acme",
        parent_flow: null,
        contribution_policy: null,
        contributors: [
          { id: "bob", weight: 3 },
          { id: "dave", weight: 1 },
        ],
      },
      { policy: POLICY, members: ["bob", "dave"] },
    );
    // contributor leg = 7000, split 3:1 -> 5250 / 1750
    expect(o.company).toEqual({ org: "acme", bps: 3000, pct: 30 });
    expect(o.contributors).toEqual([
      { id: "bob", bps: 5250, pct: 52.5 },
      { id: "dave", bps: 1750, pct: 17.5 },
    ]);
  });

  it("a per-flow contribution_policy overrides the org default", () => {
    const o = computeOwnership(
      {
        name: "f",
        owning_org: "acme",
        parent_flow: null,
        contribution_policy: { contributor_bps: 9000, company_bps: 1000 },
        contributors: [{ id: "bob", weight: 1 }],
      },
      { policy: POLICY, members: ["bob"] }, // org default 70/30 is overridden by 90/10
    );
    expect(o.company).toEqual({ org: "acme", bps: 1000, pct: 10 });
    expect(o.contributors).toEqual([{ id: "bob", bps: 9000, pct: 90 }]);
  });
});

describe("manifest normalization", () => {
  it("normalizePolicy rejects splits that do not total 10000", () => {
    expect(normalizePolicy({ contributor_bps: 7000, company_bps: 3000 })).toEqual({
      contributor_bps: 7000,
      company_bps: 3000,
    });
    expect(normalizePolicy({ contributor_bps: 7000, company_bps: 2000 })).toBeNull();
    expect(normalizePolicy({ contributor_bps: -1, company_bps: 10001 })).toBeNull();
    expect(normalizePolicy(null)).toBeNull();
    expect(normalizePolicy("nope")).toBeNull();
  });

  it("normalizeContributors keeps only id + positive weight", () => {
    expect(
      normalizeContributors([
        { id: "a", weight: 2 },
        { id: "", weight: 5 },
        { id: "b", weight: 0 },
        { id: "c", weight: -3 },
        { id: "d", weight: 1 },
        "junk",
      ]),
    ).toEqual([
      { id: "a", weight: 2 },
      { id: "d", weight: 1 },
    ]);
    expect(normalizeContributors(undefined)).toEqual([]);
  });
});
