#!/bin/bash
set -eu
umask 077
cd "$(dirname "$0")"
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$PATH"
for py in python3 python3.13 python3.12 python3.11 python3.10; do
    if command -v "$py" >/dev/null && "$py" -I -c 'import sys; sys.exit(sys.version_info < (3, 10))' 2>/dev/null; then
        exec "$py" -I setup.py uninstall
    fi
done
echo "Python 3.10+ required. https://www.python.org/downloads/macos/" >&2
exit 1
