/**
 * Manifest Index — loads and indexes all skill manifests for fast lookup.
 * Used by ChainComposer for input/output compatibility matching.
 */
import { readFileSync, readdirSync, existsSync } from "fs";
import { join } from "path";

/**
 * Contribution ownership, mirrored from the Atlas side (flow_ownership.py) and the
 * on-chain split to come (SkillRegistry.owningOrg + Marketplace split router). A flow
 * carries WHO owns it and, for a derivative, WHAT it was derived from, so that
 * "what is the contributor's vs the company's" is deterministic, never argued after
 * the fact. Absent fields mean a public, sole-creator flow (true of every OPEN flow),
 * so the whole existing corpus is correct with no file rewrite.
 */
export interface ContributionPolicy {
  /** basis points to the contributor leg; contributor_bps + company_bps === 10000 */
  contributor_bps: number;
  /** basis points assigned to the owning company */
  company_bps: number;
}

export interface FlowContributor {
  /** the contributor's id (wallet address or workspace id) */
  id: string;
  /** relative contribution weight (> 0); the contributor leg is split by weight */
  weight: number;
}

export interface SkillManifest {
  name: string;
  version?: string;
  domain: string;
  tags: string[];
  inputs: string[];
  outputs: string[];
  execution_pattern: string;
  description: string;
  price?: string;
  license?: string;
  /** the company that owns this corporate flow; null/absent = public (no company leg) */
  owning_org: string | null;
  /** the flow this is a derivative of (fork/modify); null/absent = original */
  parent_flow: string | null;
  /** per-flow split override; null/absent = use the owning org's default policy */
  contribution_policy: ContributionPolicy | null;
  /** provenance: who contributed and their weight; [] = sole creator (the publisher) */
  contributors: FlowContributor[];
}

const BPS_TOTAL = 10000;

/** Coerce a manifest input/output/tag entry to a string key (some manifests carry objects). */
function toKey(x: unknown): string {
  if (typeof x === "string") return x;
  if (x && typeof x === "object") {
    const r = x as Record<string, unknown>;
    return String(r.name ?? r.key ?? r.field ?? r.id ?? "");
  }
  return String(x ?? "");
}

/** Normalize a raw policy object into a valid ContributionPolicy, or null if absent/invalid. */
export function normalizePolicy(raw: unknown): ContributionPolicy | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Record<string, unknown>;
  const c = Number(r.contributor_bps);
  const k = Number(r.company_bps);
  if (!Number.isFinite(c) || !Number.isFinite(k)) return null;
  const cb = Math.round(c), kb = Math.round(k);
  if (cb < 0 || kb < 0 || cb + kb !== BPS_TOTAL) return null;
  return { contributor_bps: cb, company_bps: kb };
}

/** Normalize a raw contributors array: keep entries with a non-empty id and weight > 0. */
export function normalizeContributors(raw: unknown): FlowContributor[] {
  if (!Array.isArray(raw)) return [];
  const out: FlowContributor[] = [];
  for (const e of raw) {
    if (!e || typeof e !== "object") continue;
    const id = String((e as Record<string, unknown>).id ?? "").trim();
    const weight = Number((e as Record<string, unknown>).weight);
    if (id && Number.isFinite(weight) && weight > 0) out.push({ id, weight });
  }
  return out;
}

export interface ManifestIndex {
  /** All manifests keyed by skill name */
  skills: Map<string, SkillManifest>;
  /** Inverted index: output field name -> set of skill names that produce it */
  outputIndex: Map<string, Set<string>>;
  /** Inverted index: input field name -> set of skill names that consume it */
  inputIndex: Map<string, Set<string>>;
  /** Inverted index: tag -> set of skill names */
  tagIndex: Map<string, Set<string>>;
  /** Inverted index: domain -> set of skill names */
  domainIndex: Map<string, Set<string>>;
  /** Inverted index: owning org -> set of corporate flow names it owns */
  orgIndex: Map<string, Set<string>>;
}

/**
 * Load a single manifest from the marketplace directory.
 * Falls back to a minimal manifest if manifest.json doesn't exist.
 */
function loadManifestFull(marketplaceDir: string, skillName: string): SkillManifest {
  const manifestPath = join(marketplaceDir, skillName, "manifest.json");
  if (existsSync(manifestPath)) {
    try {
      const raw = JSON.parse(readFileSync(manifestPath, "utf-8"));
      return {
        name: raw.name ?? skillName,
        version: raw.version,
        domain: raw.domain ?? "general",
        // Coerce to strings: the declared type is string[], but some real manifests
        // carry structured entries here, which crashed the index's toLowerCase().
        tags: Array.isArray(raw.tags) ? raw.tags.map(toKey) : [],
        inputs: Array.isArray(raw.inputs) ? raw.inputs.map(toKey) : [],
        outputs: Array.isArray(raw.outputs) ? raw.outputs.map(toKey) : [],
        execution_pattern: raw.execution_pattern ?? "orpa",
        description: raw.description ?? "",
        price: raw.price,
        license: raw.license,
        owning_org: raw.owning_org ? String(raw.owning_org).trim() || null : null,
        parent_flow: raw.parent_flow ? String(raw.parent_flow).trim() || null : null,
        contribution_policy: normalizePolicy(raw.contribution_policy),
        contributors: normalizeContributors(raw.contributors),
      };
    } catch { /* fall through */ }
  }
  return {
    name: skillName,
    domain: "general",
    tags: [],
    inputs: [],
    outputs: [],
    execution_pattern: "orpa",
    description: "",
    owning_org: null,
    parent_flow: null,
    contribution_policy: null,
    contributors: [],
  };
}

/**
 * Build a full manifest index from the marketplace directory.
 * Scans all subdirectories for manifest.json files and builds inverted indices.
 */
export function buildManifestIndex(marketplaceDir: string): ManifestIndex {
  const index: ManifestIndex = {
    skills: new Map(),
    outputIndex: new Map(),
    inputIndex: new Map(),
    tagIndex: new Map(),
    domainIndex: new Map(),
    orgIndex: new Map(),
  };

  if (!existsSync(marketplaceDir)) return index;

  const dirs = readdirSync(marketplaceDir).filter(d => {
    const skillMd = join(marketplaceDir, d, "skill.md");
    return existsSync(skillMd);
  });

  for (const skillName of dirs) {
    const manifest = loadManifestFull(marketplaceDir, skillName);
    index.skills.set(skillName, manifest);

    // Build output index
    for (const output of manifest.outputs) {
      const normalized = output.toLowerCase().replace(/[_\s-]+/g, "_");
      if (!index.outputIndex.has(normalized)) index.outputIndex.set(normalized, new Set());
      index.outputIndex.get(normalized)!.add(skillName);
    }

    // Build input index
    for (const input of manifest.inputs) {
      const normalized = input.toLowerCase().replace(/[_\s-]+/g, "_");
      if (!index.inputIndex.has(normalized)) index.inputIndex.set(normalized, new Set());
      index.inputIndex.get(normalized)!.add(skillName);
    }

    // Build tag index
    for (const tag of manifest.tags) {
      const normalized = tag.toLowerCase();
      if (!index.tagIndex.has(normalized)) index.tagIndex.set(normalized, new Set());
      index.tagIndex.get(normalized)!.add(skillName);
    }

    // Build domain index
    const domain = manifest.domain.toLowerCase();
    if (!index.domainIndex.has(domain)) index.domainIndex.set(domain, new Set());
    index.domainIndex.get(domain)!.add(skillName);

    // Build owning-org index (corporate flows only; public flows have no owning_org)
    if (manifest.owning_org) {
      const org = manifest.owning_org.toLowerCase();
      if (!index.orgIndex.has(org)) index.orgIndex.set(org, new Set());
      index.orgIndex.get(org)!.add(skillName);
    }
  }

  return index;
}

/**
 * Find skills whose outputs can feed into a given skill's inputs.
 * Returns a map of input_field -> [skill_names that produce it].
 */
export function findUpstreamSkills(
  targetSkill: string,
  idx: ManifestIndex,
): Map<string, string[]> {
  const manifest = idx.skills.get(targetSkill);
  if (!manifest) return new Map();

  const upstreams = new Map<string, string[]>();
  for (const input of manifest.inputs) {
    const normalized = input.toLowerCase().replace(/[_\s-]+/g, "_");
    const producers = idx.outputIndex.get(normalized);
    if (producers) {
      const filtered = [...producers].filter(s => s !== targetSkill);
      if (filtered.length > 0) upstreams.set(input, filtered);
    }
  }
  return upstreams;
}

/**
 * Find skills that can consume a given skill's outputs.
 * Returns a map of output_field -> [skill_names that need it].
 */
export function findDownstreamSkills(
  sourceSkill: string,
  idx: ManifestIndex,
): Map<string, string[]> {
  const manifest = idx.skills.get(sourceSkill);
  if (!manifest) return new Map();

  const downstreams = new Map<string, string[]>();
  for (const output of manifest.outputs) {
    const normalized = output.toLowerCase().replace(/[_\s-]+/g, "_");
    const consumers = idx.inputIndex.get(normalized);
    if (consumers) {
      const filtered = [...consumers].filter(s => s !== sourceSkill);
      if (filtered.length > 0) downstreams.set(output, filtered);
    }
  }
  return downstreams;
}
