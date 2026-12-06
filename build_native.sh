#!/bin/zsh
# Gameplay builds are optimized; --debug retains Xcode's unoptimized mode.
set -euo pipefail
project_dir="${0:A:h}"
# A selected external volume also applies when this script is launched directly.
# Re-enter once through the common launcher before running compilers or bridges.
if [[ "${ZGTA_EXTERNAL_DEVELOPMENT_ACTIVE:-}" != 1 &&
      ( -n "${ZGTA_BUILD_VOLUME:-}" || -f "$project_dir/local-only/build-volume" ) ]]; then
  cd "$project_dir"
  exec /usr/bin/python3 "$project_dir/tools/development/run_external.py" -- /bin/zsh "$0" "$@"
fi
configuration=Release
target=simulator
derived_data="$project_dir/local-only/native-build"
build_jobs="${ZGTA_BUILD_JOBS:-2}"
swift_threads="${ZGTA_SWIFT_THREADS:-2}"
usage() {
  print 'Usage: zsh build_native.sh [simulator|device|all] [--debug|--release] [--derived-data PATH]'
}
while (( $# )); do
  case "$1" in
    simulator|device|all) target="$1"; shift ;;
    --debug) configuration=Debug; shift ;;
    --release) configuration=Release; shift ;;
    --derived-data)
      (( $# >= 2 )) || { usage; exit 2; }
      derived_data="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 2 ;;
  esac
done
for count in "$build_jobs" "$swift_threads"; do
  [[ "$count" == <1-64> ]] || {
    print -u2 'ZGTA_BUILD_JOBS and ZGTA_SWIFT_THREADS must be integers from 1 to 64.'
    exit 2
  }
done
storage_volume="${ZGTA_BUILD_VOLUME:-}"
if [[ -z "$storage_volume" && -e "$project_dir/local-only/build-volume" ]]; then
  IFS= read -r storage_volume < "$project_dir/local-only/build-volume"
  [[ -n "$storage_volume" ]] || { print -u2 'The local build volume is empty.'; exit 1; }
fi
derived_data="${derived_data:A}"
if [[ -n "$storage_volume" ]]; then
  scratch_root="${storage_volume:A}/.zgtasa-build-tmp"
  # Resolve existing ancestors before creating anything. A missing external
  # mount or a symlink out of it must not redirect a build to the boot disk.
  /usr/bin/python3 - "$storage_volume" "$project_dir" "$derived_data" "$scratch_root" <<'PY'
import os
import sys
from pathlib import Path

volume, *paths = (Path(value).resolve() for value in sys.argv[1:])
if not volume.is_mount() or volume.stat().st_dev == os.stat("/System/Volumes/Data").st_dev:
    raise SystemExit(f"The external build volume is not mounted: {volume}")
for path in paths:
    existing = next(p for p in (path, *path.parents) if p.exists())
    if not path.is_relative_to(volume) or existing.stat().st_dev != volume.stat().st_dev:
        raise SystemExit(f"Build path is outside the configured external volume: {path}")
PY
  mkdir -p "$scratch_root"
  build_tmp="$(mktemp -d "$scratch_root/build.XXXXXXXX")"
  trap 'rm -rf -- "$build_tmp"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  export TMPDIR="$build_tmp/"
fi
# OWNER_MENU_SPEC_BEGIN
project_spec=project.yml
if test -f "$project_dir/local-only/menu-bundle/OwnerMenu/manifest.json"; then
  project_spec=project-owner-menu.yml
fi
# OWNER_MENU_SPEC_END
command -v xcodegen >/dev/null || { print -u2 'XcodeGen is required to regenerate the native project.'; exit 1; }
if [[ "$target" != device ]]; then
  python3 "$project_dir/native-physics/source_stamp.py" prepare-sdk iphonesimulator
fi
if [[ "$target" != simulator ]]; then
  python3 "$project_dir/native-physics/source_stamp.py" prepare-sdk iphoneos
fi
if ! python3 "$project_dir/build_samp_transport.py" --check --platform device --platform simulator; then
  command -v go >/dev/null || { print -u2 'Go 1.26.4 or newer is required for native SA-MP networking.'; exit 1; }
  python3 "$project_dir/build_samp_transport.py" --platform device --platform simulator
fi
if [[ "$target" != device ]] && ! python3 "$project_dir/build_installer_bridge.py" --check --platform simulator; then
  python3 "$project_dir/build_installer_bridge.py" --platform simulator
fi
if [[ "$target" != simulator ]] && ! python3 "$project_dir/build_installer_bridge.py" --check --platform device; then
  python3 "$project_dir/build_installer_bridge.py" --platform device
fi
if [[ "$target" != device ]] && ! python3 "$project_dir/build_native_audio.py" --check --platform simulator; then
  python3 "$project_dir/build_native_audio.py" --platform simulator
fi
if [[ "$target" != simulator ]] && ! python3 "$project_dir/build_native_audio.py" --check --platform device; then
  python3 "$project_dir/build_native_audio.py" --platform device
fi
(cd "$project_dir/ios" && xcodegen generate --spec "$project_spec")
build_platform() {
  local platform="$1" suffix="$2"
  local -a compiler_flags=()
  if [[ "$configuration" == Release ]]; then
    # Otherwise Xcode appends its logical-CPU count after -num-threads and
    # silently overrides the requested compiler limit.
    compiler_flags+=(SWIFT_COMPILATION_MODE=wholemodule SWIFT_USE_PARALLEL_WHOLE_MODULE_OPTIMIZATION=NO
      "OTHER_SWIFT_FLAGS=\$(inherited) -num-threads $swift_threads")
  fi
  xcodebuild -project "$project_dir/ios/ZGTASA.xcodeproj" -scheme ZGTASA -configuration "$configuration" \
    -destination "generic/platform=$platform" -derivedDataPath "$derived_data" -jobs "$build_jobs" \
    "${compiler_flags[@]}" CODE_SIGNING_ALLOWED=NO build || return $?
  print "Native $configuration bundle: $derived_data/Build/Products/$configuration-$suffix/ZGTASA.app"
}
if [[ "$target" != device ]]; then build_platform 'iOS Simulator' iphonesimulator || exit $?; fi
if [[ "$target" != simulator ]]; then build_platform iOS iphoneos || exit $?; fi
