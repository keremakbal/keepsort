#!/bin/bash
# Builds the universal (arm64 + x86_64) keepsort CLI and packages it with a checksum.
# Usage: scripts/build-release.sh [version]     (default: the version the CLI reports)
# Output: dist/keepsort-cli-<version>-macos-universal-unsigned.tar.gz and a .sha256 file next to it
# (the -unsigned suffix keeps it apart from the signed release archive of scripts/sign-notarize.sh).
#
# Reproducibility: the build path is remapped, the archive has fixed order, owner, mode and mtime
# (SOURCE_DATE_EPOCH, default: the last commit's time), and gzip omits its own timestamp.
# The same commit and toolchain give the same archive bytes. Unsigned; see docs/distribution.md for signing.
set -Eeu -o pipefail
trap 'echo "build-release.sh: line $LINENO failed (exit $?): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
root=$(pwd)

epoch=${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct)}
export SOURCE_DATE_EPOCH=$epoch

# Universal builds go through xcbuild, which prints its errors on stdout: never discard stdout or stderr here.
swift --version
swift build -c release --arch arm64 --arch x86_64 \
  -Xswiftc -file-prefix-map -Xswiftc "$root=." \
  -Xswiftc -debug-prefix-map -Xswiftc "$root=." -Xlinker -no_uuid
bin=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/keepsort

reported=$("$bin" --version)
version=${1:-$reported}
[ "$version" = "$reported" ] || { echo "version $version does not match the CLI ($reported)" >&2; exit 1; }

archs=$(lipo -archs "$bin")
[ "$archs" = "x86_64 arm64" ] || [ "$archs" = "arm64 x86_64" ] || { echo "not universal: $archs" >&2; exit 1; }

name="keepsort-cli-$version-macos-universal"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/$name"
cp "$bin" "$stage/$name/keepsort"
cp LICENSE README.md "$stage/$name/"

strip -x "$stage/$name/keepsort"
# Ad-hoc signature (deterministic) so arm64 will run the binary; the Developer ID signature is a separate, blocked step.
codesign --force --sign - --identifier keepsort "$stage/$name/keepsort"
chmod 755 "$stage/$name/keepsort"; chmod 644 "$stage/$name/LICENSE" "$stage/$name/README.md"
stamp=$(date -u -r "$epoch" +%Y%m%d%H%M.%S)
find "$stage/$name" -exec touch -h -t "$stamp" {} +

mkdir -p dist
archive="dist/$name-unsigned.tar.gz"
( cd "$stage" && find "$name" | LC_ALL=C sort | tar --no-recursion --uid 0 --gid 0 --uname root --gname wheel \
    --format ustar -cf - -T - ) | gzip -n -9 > "$archive"
( cd dist && shasum -a 256 "$name-unsigned.tar.gz" > "$name-unsigned.tar.gz.sha256" )

echo "$archive ($archs)"
cat "dist/$name-unsigned.tar.gz.sha256"
