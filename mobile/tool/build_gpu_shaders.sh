#!/bin/sh
# Rebuilds assets/district/district_city.shaderbundle (Flutter GPU's shader bundle: Metal,
# OpenGL ES and Vulkan variants) from gpu/district_city.{vert,frag}. Run from mobile/ after
# changing a shader or the Flutter version.
set -e
cd "$(dirname "$0")/.."
flutter_bin=$(dirname "$(command -v flutter)")
impellerc=$(find "$flutter_bin/cache/artifacts/engine" -name impellerc -type f | head -n 1)
shader_lib=$(dirname "$impellerc")/shader_lib
"$impellerc" --shader-bundle="$(cat gpu/district_city.json)" \
  --sl=assets/district/district_city.shaderbundle --include="$shader_lib"
echo "wrote assets/district/district_city.shaderbundle"
