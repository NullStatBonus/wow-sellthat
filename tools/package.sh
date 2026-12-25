#!/usr/bin/env bash
# BigWigs builds and uploads in one process. Gate its archive before the first upload.
# Usage: tools/package.sh <pinned BigWigs release.sh> [--publish]     (needs bash 4.3 or newer)
# Without --publish nothing is uploaded. The checked ZIP and its SHA-256 are left in .release/.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
packager=${1:?Pass the pinned BigWigs release.sh}
mode=(-d)
if [[ ${2:-} == --publish ]]; then
    [[ ${GITHUB_EVENT_NAME:-} == push && ${GITHUB_REF:-} == refs/tags/v* ]] || { echo "Publish only from a pushed v* tag" >&2; exit 1; }
    [[ $(sh tools/release_channel.sh "$GITHUB_REF_NAME") == stable ]] || { echo "A candidate tag is never uploaded to a store" >&2; exit 1; }
    sh tools/check-version.sh "$GITHUB_REF_NAME"
    mode=()
elif [[ -n ${2:-} ]]; then
    echo "Unknown option: $2" >&2
    exit 1
fi
sh tools/check-version.sh
version=$(sed -n 's/^## Version:[[:space:]]*//p' SellThat/SellThat_Vanilla.toc | tr -d '\r')
script=$(mktemp)
trap 'rm -f "$script"' EXIT
# Fail closed if the pinned upload boundary changes.
python3 - "$packager" "$script" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text()
boundary = 'if [[ -z $skip_upload && -n $archive && -s $archive ]]; then'
if source.count(boundary) != 1:
    sys.exit('Review the BigWigs upload boundary before changing the pin')
gate = 'python3 "$topdir/tools/check_package.py" "$archive" || exit 1\n'
Path(sys.argv[2]).write_text(source.replace(boundary, gate + boundary))
PY
rm -f .release/*.zip .release/*.sha256
# -u keeps LF line endings, so the check can compare bytes. -n names the ZIP after the TOC version.
"$BASH" "$script" -t "$root" -u -n "{package-name}-v$version" ${mode[@]+"${mode[@]}"}
zip=".release/SellThat-v$version.zip"
python3 tools/check_package.py "$zip"
python3 - "$zip" <<'PY'
import hashlib
from pathlib import Path
import sys

archive = Path(sys.argv[1])
digest = hashlib.sha256(archive.read_bytes()).hexdigest()
Path(str(archive) + '.sha256').write_text(digest + '  ' + archive.name + '\n')
print('SHA-256', digest)
PY
