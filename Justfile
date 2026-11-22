# Rebuild NixOS system
sw:
    nh os switch

# Clean old generations and garbage collect
clean:
    nh clean all

# Update flake inputs to the newest nixpkgs whose closure is fully cached (CUDA included)
up *args:
    bin/flake_up.sh {{args}}

# Repoint volta shims to the stable system path (run after upgrading volta)
fixup:
    #!/usr/bin/env bash
    set -euo pipefail
    target=/run/current-system/sw/bin/volta-shim
    test -e "$target" || { echo "ERROR: $target missing (is volta in systemPackages?)"; exit 1; }
    for s in node npm npx pnpm pnpx yarn yarnpkg; do
        ln -sf "$target" "$HOME/.volta/bin/$s"
    done
    echo "volta shims repointed to $target"
