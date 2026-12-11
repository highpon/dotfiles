#!/usr/bin/env bash
# Detect repository tech stack, domain risk signals, and locally available formal verification tools.
# Usage: detect_verification_env.sh [target_repo_dir]
# Output: Compact JSON on stdout (no external dependencies beyond bash + python3/standard coreutils).

set -euo pipefail

TARGET_DIR="${1:-.}"
if [ ! -d "$TARGET_DIR" ]; then
  echo "{\"error\": \"Directory not found: $TARGET_DIR\"}" >&2
  exit 1
fi

TARGET_DIR="$(cd "$TARGET_DIR" && pwd -P)"

python3 - "$TARGET_DIR" <<'PYEOF'
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])

def has_cmd(name: str) -> bool:
    return shutil.which(name) is not None

def has_py_module(mod: str) -> bool:
    try:
        res = subprocess.run(
            [sys.executable, "-c", f"import {mod}"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=3,
        )
        return res.returncode == 0
    except Exception:
        return False

# 1. Probe installed verification & language tools
tools = {
    "smt": {
        "z3_cli": has_cmd("z3"),
        "z3_python": has_py_module("z3"),
        "cvc5": has_cmd("cvc5"),
    },
    "model_checking": {
        "quint": has_cmd("quint"),
        "tlc": has_cmd("tlc") or bool(os.environ.get("TLA2TOOLS_JAR")),
        "apalache": has_cmd("apalache-mc"),
        "alloy": has_cmd("alloy"),
        "spin": has_cmd("spin"),
    },
    "policy_schema": {
        "cue": has_cmd("cue"),
        "opa": has_cmd("opa"),
        "conftest": has_cmd("conftest"),
        "kyverno": has_cmd("kyverno"),
        "cedar": has_cmd("cedar"),
    },
    "program_verification": {
        "kani": has_cmd("kani") or has_cmd("cargo-kani"),
        "verus": has_cmd("verus"),
        "cbmc": has_cmd("cbmc"),
        "dafny": has_cmd("dafny"),
        "lean": has_cmd("lean"),
        "rocq_coq": has_cmd("rocq") or has_cmd("coqc"),
        "frama_c": has_cmd("frama-c"),
    },
    "runtimes": {
        "go": has_cmd("go"),
        "cargo": has_cmd("cargo"),
        "python3": has_cmd("python3"),
        "node": has_cmd("node"),
        "java": has_cmd("java"),
    },
    "pbt_installed_globally": {
        "python_hypothesis": has_py_module("hypothesis"),
        "python_crosshair": has_cmd("crosshair"),
    },
}

# 2. Scan repository files (bounded for speed)
IGNORE_DIRS = {
    ".git", ".worktrees", "node_modules", "vendor", "target", "dist", "build",
    ".venv", "venv", "__pycache__", ".next", ".cache", "bin", ".github",
}

IGNORE_FILES = {
    "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "Cargo.lock", "go.sum",
    "apm.lock.yaml", "lazy-lock.json", "renovate.json", "flake.lock", "poetry.lock",
}

languages = set()
manifests = []
pbt_in_repo = set()
formal_dirs = []
domain_hits = {
    "k8s_operator_crd": [],
    "iac_policy": [],
    "stateful_concurrent": [],
    "authz_access_control": [],
    "financial_quota_numeric": [],
    "parser_codec_conversion": [],
}

EXT_LANG = {
    ".go": "go",
    ".rs": "rust",
    ".py": "python",
    ".ts": "typescript",
    ".tsx": "typescript",
    ".js": "javascript",
    ".jsx": "javascript",
    ".c": "c",
    ".h": "c",
    ".cpp": "cpp",
    ".hpp": "cpp",
    ".java": "java",
    ".kt": "kotlin",
    ".tf": "terraform",
    ".rego": "rego",
    ".cue": "cue",
    ".qnt": "quint",
    ".tla": "tlaplus",
    ".als": "alloy",
    ".lean": "lean",
    ".dfy": "dafny",
    ".smt2": "smtlib2",
    ".sol": "solidity",
}

DOMAIN_PATTERNS = {
    "k8s_operator_crd": re.compile(
        r"controller-runtime|kubebuilder|CustomResourceDefinition|apiextensions\.k8s\.io|"
        r"kube_runtime|kopf|Reconcile\(|kubebuilder:validation:XValidation|batchv1\.Job|batch/v1",
        re.IGNORECASE,
    ),
    "iac_policy": re.compile(
        r"ValidatingAdmissionPolicy|Kyverno|ClusterPolicy|ConstraintTemplate|"
        r"package\s+[\w.]+\s*\n.*deny|cedar|terraform|helm|kustomization",
        re.IGNORECASE,
    ),
    "stateful_concurrent": re.compile(
        r"StateMachine|ConcurrencyPolicy|finalizer|idempoten|backoff|deadlock|"
        r"sync\.Mutex|sync\.RWMutex|tokio::sync|saga|outbox|lease|leader\s*election",
        re.IGNORECASE,
    ),
    "authz_access_control": re.compile(
        r"\bRBAC\b|\bABAC\b|ClusterRole|RoleBinding|PolicyRule|\bauthorize\(|"
        r"\bcanAccess\b|\bisAllowed\b|IAMPolicy|ValidatingAdmissionPolicy",
        re.IGNORECASE,
    ),
    "financial_quota_numeric": re.compile(
        r"\bbilling\b|\bledger\b|\binvoice\b|\bquota\b|\brate.?limit\b|\bbalance\b|"
        r"\bcredit\b|\brefund\b|\bcurrency\b",
        re.IGNORECASE,
    ),
    "parser_codec_conversion": re.compile(
        r"ConvertTo|ConvertFrom|Unmarshal|Marshal|Parse[A-Z]|Serialize|Deserialize|"
        r"RoundTrip|Webhook.*Conversion",
    ),
}

PBT_PATTERNS = {
    "go_rapid": re.compile(r"pgregory\.net/rapid"),
    "go_gopter": re.compile(r"leanovate/gopter"),
    "rust_proptest": re.compile(r"\bproptest\b"),
    "rust_quickcheck": re.compile(r"\bquickcheck\b"),
    "ts_fast_check": re.compile(r"fast-check"),
    "py_hypothesis": re.compile(r"\bhypothesis\b"),
}

MANIFEST_NAMES = {
    "go.mod", "Cargo.toml", "package.json", "pyproject.toml", "requirements.txt",
    "PROJECT", "Chart.yaml", "kustomization.yaml", "lakefile.lean", "lakefile.toml",
}

file_count = 0
MAX_FILES = 1500
MAX_READ_BYTES = 32768

for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = [d for d in dirnames if d not in IGNORE_DIRS]
    rel_dir = os.path.relpath(dirpath, root)
    lower_dir = os.path.basename(dirpath).lower()
    if lower_dir in {"formal", "tla", "quint", "specs", "verification", "proofs"} and rel_dir != ".":
        formal_dirs.append(rel_dir)

    for fname in filenames:
        if fname in IGNORE_FILES or fname.endswith(".lock"):
            continue
        file_count += 1
        if file_count > MAX_FILES:
            break
        fpath = Path(dirpath) / fname
        rel_path = os.path.relpath(fpath, root)
        ext = fpath.suffix.lower()
        if ext in EXT_LANG:
            languages.add(EXT_LANG[ext])
        if fname in MANIFEST_NAMES:
            manifests.append(rel_path)

        # Read small text/code/manifest files for signals
        if ext in EXT_LANG or ext in {".yaml", ".yml", ".json", ".toml", ".mod"} or fname in MANIFEST_NAMES:
            try:
                if fpath.stat().st_size > 512 * 1024:
                    continue
                content = fpath.read_text(encoding="utf-8", errors="ignore")[:MAX_READ_BYTES]
            except Exception:
                continue

            if fname in MANIFEST_NAMES:
                for pbt_name, pat in PBT_PATTERNS.items():
                    if pat.search(content):
                        pbt_in_repo.add(pbt_name)

            for dom, pat in DOMAIN_PATTERNS.items():
                if len(domain_hits[dom]) < 5 and pat.search(content):
                    domain_hits[dom].append(rel_path)

    if file_count > MAX_FILES:
        break

# Summarize active domains
detected_domains = {k: v for k, v in domain_hits.items() if v}

result = {
    "repo_root": str(root),
    "files_scanned": file_count,
    "scan_truncated": file_count > MAX_FILES,
    "languages": sorted(languages),
    "manifests": sorted(manifests)[:20],
    "existing_formal_dirs": sorted(set(formal_dirs)),
    "pbt_deps_in_repo": sorted(pbt_in_repo),
    "detected_domains": detected_domains,
    "installed_tools": tools,
}

print(json.dumps(result, indent=2, ensure_ascii=False))
PYEOF
