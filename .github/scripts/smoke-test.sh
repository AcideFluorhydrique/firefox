#!/usr/bin/env bash
# Start an installed Firefox headless, open a page, and check that its script ran.
# Run as a normal user, so the sandbox is tested too.
# Usage: smoke-test.sh <browser command>
set -euo pipefail
dir=$(mktemp -d)
trap 'kill ${srv:-} 2>/dev/null || true; rm -rf "$dir"' EXIT
mkdir "$dir/www" "$dir/profile"
echo '<script>new Image().src="/smoke-"+(40+2)</script>smoke test' > "$dir/www/index.html"
python3 -u -m http.server 9334 --bind 127.0.0.1 -d "$dir/www" > "$dir/server.log" 2>&1 &
srv=$!
sleep 2
timeout 120 "$1" --headless --profile "$dir/profile" --screenshot "$dir/shot.png" \
  http://127.0.0.1:9334/ > "$dir/log" 2>&1 || true
if grep -q 'GET /smoke-42' "$dir/server.log" && [ -s "$dir/shot.png" ]; then
  echo "smoke test passed"
  exit 0
fi
echo "smoke test failed, browser log:"
tail -40 "$dir/log"
cat "$dir/server.log"
exit 1
