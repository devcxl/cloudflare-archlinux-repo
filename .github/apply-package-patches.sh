#!/usr/bin/env bash
# 将 packages.yml 中声明的包补丁应用到已克隆的上游源码目录。
# 用法: apply-package-patches.sh <package-name> <source-dir>
set -euo pipefail

PACKAGE_NAME="${1:?package name is required}"
SOURCE_DIR="${2:?source dir is required}"
WORKSPACE="${GITHUB_WORKSPACE:-$(pwd)}"

PATCHES_OUTPUT=$(python3 - "$PACKAGE_NAME" <<'PY'
import sys
import yaml

package_name = sys.argv[1]
try:
    with open(".github/packages.yml") as f:
        data = yaml.safe_load(f) or {}
except FileNotFoundError:
    data = {}

for pkg in data.get("packages", []):
    if isinstance(pkg, dict) and pkg.get("name") == package_name:
        for patch in pkg.get("patches") or []:
            print(patch)
        break
PY
)

if [[ -z "$PATCHES_OUTPUT" ]]; then
  echo "No package patches for $PACKAGE_NAME"
  exit 0
fi

cd -- "$SOURCE_DIR"
while IFS= read -r patch_path; do
  [[ -z "$patch_path" ]] && continue
  patch_file="$WORKSPACE/$patch_path"
  if [[ ! -f "$patch_file" ]]; then
    echo "Patch file not found: $patch_path" >&2
    exit 1
  fi
  echo "Applying patch: $patch_path"
  if ! git apply "$patch_file"; then
    echo "Failed to apply patch: $patch_path" >&2
    exit 1
  fi
done <<< "$PATCHES_OUTPUT"
