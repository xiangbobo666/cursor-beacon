#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

python3 -m unittest discover -s hooks/tests -v
swift run CoreProbe
python3 hooks/install.py --install
echo '{}' | /usr/bin/python3 hooks/publish.py >/dev/null
echo "hooks installed: $HOME/.cursor/hooks.json"
