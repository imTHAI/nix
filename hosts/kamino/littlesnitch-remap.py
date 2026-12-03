"""Remap Little Snitch rules that point at stale /nix/store paths.

Little Snitch matches a process either by exact path or by code ID. Nix
binaries are ad-hoc signed (no Team ID), so their code ID is a hash of the
binary, and their path embeds the store hash: every rebuild of gh, curl,
lima... orphans the rules created for the previous build. There is no glob
support in rule paths.

This script takes an `littlesnitch export-model` JSON, finds rules whose
`process` or `via` is a store path that is no longer the current build, and
rewrites them to the matching executable in the current generation. Matching
key: (pname, output suffix, relative path inside the output), with the
`.foo-wrapped` / `foo` naming normalized because makeWrapper is added or
dropped between nixpkgs revisions (uv went from bin/uv to bin/.uv-wrapped).

Paths with no live counterpart (nix-shell / nix run leftovers, packages no
longer installed) are left untouched: they may still be valid, and deleting
user rules is out of scope.

Usage:
  littlesnitch-remap.py --model export.json --root <store path>... [--out remapped.json]
Exit status: 0 = changes written to --out, 3 = nothing to do, other = error.
"""

import argparse
import json
import os
import re
import subprocess
import sys
from collections import defaultdict

STORE = "/nix/store/"
STORE_PATH_RE = re.compile(r"^/nix/store/([0-9a-z]{32})-([^/]+)(/.*)?$")
# Same rule as builtins.parseDrvName: the version starts at the first dash
# followed by a digit. Anything after the next dash is an output/variant
# suffix (curl-8.22.0-bin, bind-9.20.30-dnsutils) and must match too.
NAME_RE = re.compile(r"^(?P<pname>.+?)-(?P<version>\d[^-]*)(?P<suffix>-.*)?$")

# Fields ignored when deciding two rules are duplicates. `approved` is
# deliberately not here: merging an approved rule into an unapproved twin
# would put it back in the unapproved list, where a bulk delete drops it.
NO_DUP_KEYS = {"creationDate", "modificationDate", "lastUsed", "useCount",
               "factoryHelpText"}


def parse_store_path(path):
    """Return (store_root, pname, suffix, rel) or None for non-versioned paths."""
    m = STORE_PATH_RE.match(path)
    if not m or not m.group(3):
        return None
    n = NAME_RE.match(m.group(2))
    if not n:
        return None
    root = STORE + m.group(1) + "-" + m.group(2)
    return root, n.group("pname"), n.group("suffix") or "", m.group(3)


def normalize_rel(rel):
    d, base = os.path.split(rel)
    if base.startswith(".") and base.endswith("-wrapped"):
        base = base[1:-len("-wrapped")]
    return os.path.join(d, base)


def is_macho(path):
    try:
        with open(path, "rb") as f:
            magic = f.read(4)
    except OSError:
        return False
    return magic in (b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe",
                     b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca")


def live_store_paths(roots):
    out = subprocess.run(["nix-store", "--query", "--requisites", *roots],
                         check=True, capture_output=True, text=True).stdout
    return [p for p in out.split() if p]


def build_index(store_paths):
    index = defaultdict(list)  # (pname, suffix) -> [store_root]
    for sp in store_paths:
        parsed = parse_store_path(sp + "/x")
        if parsed:
            index[parsed[1], parsed[2]].append(parsed[0])
    return index


def exposed_roots(roots, closure):
    """Store roots of the executables actually on PATH.

    A closure often holds several builds of one package (another package
    pins an older gh or uv as a runtime dep). The build the user runs is the
    one linked from a profile's bin/, so it wins over the others. git's
    libexec helpers are covered too: their store root is the one of bin/git.

    Home Manager runs as a nix-darwin module, so its live profile is the
    home-manager-path inside the system closure. ~/.local/state/nix/profiles
    /home-manager is a stale standalone generation and must not be used.
    """
    dirs = [os.path.join(r, sub) for r in roots for sub in ("sw/bin", "bin")]
    dirs += [p + "/bin" for p in closure if p.endswith("-home-manager-path")]
    exposed = set()
    for d in dirs:
        if not os.path.isdir(d):
            continue
        for name in os.listdir(d):
            parsed = parse_store_path(os.path.realpath(os.path.join(d, name)))
            if parsed:
                exposed.add(parsed[0])
    return exposed


def version_key(store_root):
    n = NAME_RE.match(store_root[len(STORE) + 33:])
    return [int(x) for x in re.findall(r"\d+", n.group("version"))] if n else []


def resolve(old, index, exposed, cache):
    """Map a stale store executable path to its live equivalent(s)."""
    if old in cache:
        return cache[old]
    result = None
    parsed = parse_store_path(old)
    if parsed:
        old_root, pname, suffix, rel = parsed
        roots = index.get((pname, suffix), [])
        if old_root not in roots:
            want = normalize_rel(rel)
            d, base = os.path.split(want)
            # The real Mach-O is what the kernel reports, so a wrapped
            # binary's shell-script wrapper is never a valid target.
            variants = [os.path.join(d, "." + base + "-wrapped"), want]
            found = {}
            for r in roots:
                for v in variants:
                    if is_macho(r + v):
                        found[r] = r + v
                        break
            if found:
                # Exactly one target: cloning the rule onto every build in
                # the closure would re-grant it to binaries never approved.
                best = max(found, key=lambda r: (r in exposed, version_key(r)))
                result = found[best]
    cache[old] = result
    return result


def rule_key(rule):
    return json.dumps({k: v for k, v in rule.items() if k not in NO_DUP_KEYS},
                      sort_keys=True)


def merge_into(kept, dup):
    # A stats-less copy merging into a stats-less copy must stay stats-less,
    # or the model gains a useCount key on every run and never stabilizes.
    if "useCount" in kept or "useCount" in dup:
        kept["useCount"] = kept.get("useCount", 0) + dup.get("useCount", 0)
    if "lastUsed" in dup:
        kept["lastUsed"] = max(kept.get("lastUsed", 0), dup["lastUsed"])


def remap(model, index, exposed):
    cache = {}
    changes = []
    new_rules = []
    for rule in model["rules"]:
        fields = [f for f in ("process", "via")
                  if isinstance(rule.get(f), str) and rule[f].startswith(STORE)]
        targets = {f: resolve(rule[f], index, exposed, cache) for f in fields}
        targets = {f: t for f, t in targets.items() if t}
        if not targets:
            new_rules.append(rule)
            continue
        r = dict(rule, **targets)
        # factoryHelpText embeds the original path; dropping it avoids a
        # misleading note in the rule inspector.
        r.pop("factoryHelpText", None)
        # Runs before the new generation is switched in, so processes started
        # from the old build (colima's limactl hostagent, a long agent
        # session) keep running for a while. While the old binary is still
        # on disk the rule is copied, not moved; once GC removes it the old
        # rule is dropped and merges into the copy.
        if any(os.path.exists(rule[f]) for f in targets):
            new_rules.append(rule)
            # The copy carries no usage stats: re-copying on every activation
            # would otherwise keep adding them into the existing copy and the
            # model would never reach a fixed point.
            r.pop("useCount", None)
            r.pop("lastUsed", None)
        new_rules.append(r)
        changes.append({f: (rule[f], t) for f, t in targets.items()})

    # Successive builds usually accumulated identical rules (the "?" rows);
    # once they point at the same path they collapse into one.
    deduped, seen = [], {}
    for r in new_rules:
        k = rule_key(r)
        if k in seen:
            merge_into(seen[k], r)
        else:
            seen[k] = r
            deduped.append(r)
    removed_dups = len(new_rules) - len(deduped)
    model["rules"] = deduped

    # codeRequirements pins the code ID seen at a path. Entries for vanished
    # store paths are dead weight; entries are never added for new paths,
    # Little Snitch records the identity itself on first use.
    reqs = model.get("codeRequirements", {})
    stale = [p for p in reqs if p.startswith(STORE) and cache.get(p)
             and not os.path.exists(p)]
    for p in stale:
        del reqs[p]
    return changes, removed_dups


def canonical(model):
    # Rule order carries no meaning (precedence comes from rule specificity
    # and the priority field), and dedup can swap which of two twins comes
    # first, so the comparison ignores it.
    rules = sorted(json.dumps(r, sort_keys=True) for r in model["rules"])
    rest = {k: v for k, v in model.items() if k != "rules"}
    return json.dumps([rules, rest], sort_keys=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--root", action="append", required=True)
    ap.add_argument("--out")
    args = ap.parse_args()

    with open(args.model) as f:
        model = json.load(f)
    before = canonical(model)
    roots = [r for r in args.root if os.path.exists(r)]
    closure = live_store_paths(roots)
    changes, removed_dups = remap(model, build_index(closure),
                                  exposed_roots(roots, closure))

    def short(p):
        return p[len(STORE) + 33:]

    for c in changes:
        for f, (old, new) in c.items():
            print(f"{f}: {short(old)}  ->  {short(new)}")
    print(f"{len(changes)} rule(s) remapped, {removed_dups} duplicate(s) merged",
          file=sys.stderr)
    # Copies of rules whose old binary still exists are regenerated on every
    # run and merge back into themselves, so `changes` alone would trigger a
    # restore on every activation. Only an actual model difference counts.
    if canonical(model) == before:
        return 3
    if args.out:
        with open(args.out, "w") as f:
            json.dump(model, f, indent=1)
    return 0


if __name__ == "__main__":
    sys.exit(main())
