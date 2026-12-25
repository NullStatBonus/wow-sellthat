#!/bin/sh
# Prints the release channel of an addon tag. Any other tag name fails, so nothing is published for it.
#   v1.2.3                          stable     (stores and GitHub release)
#   v1.2.3-rc1, -beta.2, -alpha     candidate  (GitHub pre-release only)
tag=${1-}
number='(0|[1-9][0-9]*)'
if printf '%s\n' "$tag" | grep -Eqx "v$number\.$number\.$number"; then
  echo stable
elif printf '%s\n' "$tag" | grep -Eqx "v$number\.$number\.$number-(alpha|beta|rc)(\.?[0-9]+)?"; then
  echo candidate
else
  echo "Not an addon release tag: '$tag'" >&2
  exit 1
fi
