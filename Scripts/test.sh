#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/env.sh
python3 Scripts/strings.py
swift test "$@"
