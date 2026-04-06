#!/bin/bash
# Stop all Quorum network processes (Geth + Tessera).

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "Stopping Geth nodes..."
bash "$SCRIPT_DIR/killGeth.sh"

echo "Stopping Tessera nodes..."
bash "$SCRIPT_DIR/killTessera.sh"

echo "All nodes stopped."