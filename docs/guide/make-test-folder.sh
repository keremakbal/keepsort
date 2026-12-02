#!/bin/sh
# Creates a synthetic test folder for the manual scenarios in docs/guide/*/how-it-works-and-tests.md.
# Usage: docs/guide/make-test-folder.sh <new-folder> [--large]
# Refuses to run if <new-folder> already exists. Writes only inside <new-folder>. All content is made up.
#   <new-folder>/Downloads-test   the folder to tidy
#   <new-folder>/Sorted           an empty destination, with one older zip/bundle.zip that causes a name clash
#   <new-folder>/work             an empty work folder
# --large adds three big files (about 900 MB in total) so that a scan takes long enough to cancel.
set -eu

target=${1:-}
[ -n "$target" ] || { echo "usage: $0 <new-folder> [--large]" >&2; exit 2; }
large=no
[ "${2:-}" = "--large" ] && large=yes
if [ -e "$target" ] || [ -L "$target" ]; then
  echo "refusing: $target already exists. Choose a path that does not exist yet." >&2
  exit 1
fi
mkdir -p "$(dirname "$target")"
mkdir "$target"
root=$(cd "$target" && pwd)
src="$root/Downloads-test"
mkdir "$src" "$root/Sorted" "$root/work" "$root/Sorted/zip"

text() { printf '%s\n' "$2" > "$1"; }

# Documents
text "$src/report-01.pdf" "synthetic report one"
text "$src/notes.txt" "synthetic notes"
text "$src/budget.xlsx" "synthetic budget"
# Duplicates: same content as report-01.pdf, with a copy marker, and two empty files
text "$src/report-01 copy.pdf" "synthetic report one"
: > "$src/empty-a.dat"
: > "$src/empty-b.dat"
# Media
text "$src/photo-01.png" "synthetic image"
text "$src/clip.mp4" "synthetic video"
# Archives and installers
text "$src/bundle.zip" "synthetic archive, new content"
text "$src/data.tar.gz" "synthetic tarball"
text "$src/setup.dmg" "synthetic disk image"
text "$src/tool.pkg" "synthetic installer"
# Applications and other
mkdir "$src/Sample.app"; text "$src/Sample.app/run" "synthetic app"
text "$src/readme-noext" "synthetic file without a known type"
# Secrets: made-up placeholders, not real keys
text "$src/id_rsa" "synthetic placeholder, not a key"
printf '%s\n' "-----BEGIN PRIVATE KEY-----" "SYNTHETIC-PLACEHOLDER" "-----END PRIVATE KEY-----" > "$src/service-account.json"
# Folders: one to review, one that contains a credential-like file
mkdir "$src/project-notes"; text "$src/project-notes/todo.txt" "synthetic todo"
mkdir "$src/keys-folder"; text "$src/keys-folder/token.pem" "synthetic placeholder"; text "$src/keys-folder/readme.txt" "synthetic"
# Skipped: a symlink, a hidden file, a partial download
ln -s "$src/report-01.pdf" "$src/shortcut-to-report"
text "$src/.hidden-note" "synthetic hidden file"
text "$src/video.mp4.crdownload" "synthetic partial download"
# Old files for the age filter (modified in 2020)
text "$src/old-report.pdf" "synthetic old report"
touch -t 202001010000 "$src/old-report.pdf"
# Name clash: Sorted/zip/bundle.zip exists with different content, so bundle.zip becomes "bundle (1).zip"
text "$root/Sorted/zip/bundle.zip" "synthetic archive, older content"

if [ "$large" = yes ]; then
  for mb in 200 300 400; do dd if=/dev/zero of="$src/big-$mb.bin" bs=1048576 count=$mb 2>/dev/null; done
fi

echo "Created $root"
echo "  Folder to tidy:  $src"
echo "  Destination:     $root/Sorted   (for 'Another folder')"
echo "  Work folder:     $root/work"
echo "Remove it yourself when you are done: rm -r \"$root\""
