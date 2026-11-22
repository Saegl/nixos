#!/usr/bin/env bash
# Update flake inputs, pinning nixpkgs to the newest nixpkgs-unstable channel bump where nothing
# CUDA-enabled would be compiled locally (i.e. cache.nixos-cuda.org already has it).
# Usage: flake_up.sh [max_candidates=8]; HEAVY='regex' also blocks on other package names.
set -euo pipefail
cd "$(dirname "$0")/.."

max=${1:-8}
target=".#nixosConfigurations.$(hostname).config.system.build.toplevel"
current=$(jq -r .nodes.nixpkgs.locked.rev flake.lock)
backup=$(mktemp)
cp flake.lock "$backup"
trap 'rm -f "$backup"' EXIT

# Channel bumps of the current release cycle, newest first (e.g. nixpkgs-26.11pre1124565.19cfded70b91)
latest=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://channels.nixos.org/nixpkgs-unstable | xargs basename)
cycle=${latest%%pre*}pre
mapfile -t names < <(curl -fsS "https://nix-releases.s3.amazonaws.com/?prefix=nixpkgs/$cycle&delimiter=/" |
    grep -o "nixpkgs-[^/<]*" | sort -urV | head -n "$max")

# CUDA builds = to-be-built, substitutable (not local-only) derivations that are or use cudaPackages
cuda='(^|-)cuda[0-9.]+-'
heavy_builds() {
    local out drvs
    out=$(nix build --dry-run "$target" 2>&1) || { echo "EVAL FAILED: $(grep 'error:' <<<"$out" | tail -1 | sed 's/^ *//')"; return; }
    mapfile -t drvs < <(sed -n '/will be built:/,/will be fetched/p' <<<"$out" | grep -o '/nix/store/[^ ]*\.drv')
    ((${#drvs[@]})) || return 0
    nix derivation show "${drvs[@]}" | jq -r --arg cuda "$cuda" --arg heavy "${HEAVY:-^$}" '
        (.derivations // .)[] | (.structuredAttrs // .env) as $a
        | select($a.preferLocalBuild == true or $a.preferLocalBuild == "1"
                 or $a.allowSubstitutes == false or $a.allowSubstitutes == "" | not)
        | select((.name | test($cuda) or test($heavy))
                 or ((.inputs.drvs // .inputDrvs) | keys | any(test($cuda)))) | .name'
}

for name in "${names[@]}"; do
    rev=$(curl -fsS "https://releases.nixos.org/nixpkgs/$name/git-revision")
    [[ $rev == "$current" ]] && { echo "$name is the current lock, nothing newer is fully cached"; break; }
    echo "==> $name"
    cp "$backup" flake.lock
    nix flake update --override-input nixpkgs "github:NixOS/nixpkgs/$rev" 2>/dev/null
    heavy=$(heavy_builds)
    if [[ -z $heavy ]]; then
        cp "$backup" flake.lock
        nix flake update --commit-lock-file --override-input nixpkgs "github:NixOS/nixpkgs/$rev"
        echo "Locked nixpkgs to $name (fully cached)"
        exit 0
    fi
    sed 's/^/    /' <<<"$heavy" | head -n 15
done

cp "$backup" flake.lock
echo "No fully cached revision among the newest $max bumps; flake.lock left unchanged" >&2
exit 1
