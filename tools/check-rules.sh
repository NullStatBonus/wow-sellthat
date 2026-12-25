#!/bin/sh
# Fails when any copy of Model/Rules.lua differs from shared/Model/Rules.lua.
status=0
for f in $(find . -path ./shared -prune \
    -o -name Rules.lua -path '*/Model/*' -print); do
  if cmp -s "$f" shared/Model/Rules.lua; then echo "ok       $f"; else echo "DIFFERS  $f"; status=1; fi
done
exit $status
