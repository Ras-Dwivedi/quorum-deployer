#!/bin/bash
# Restart all nodes in an existing QBFT-Network deployment.

set -e

# Resolve the network directory relative to this script, not the caller's CWD
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NETWORK_DIR="$SCRIPT_DIR/QBFT-Network"

if [[ ! -d "$NETWORK_DIR" ]]; then
    echo "ERROR: QBFT-Network directory not found at $NETWORK_DIR"
    echo "Run ./byfn.sh first to create the network."
    exit 1
fi

# Derive N from the number of Node-* directories that actually exist
N=$(find "$NETWORK_DIR" -maxdepth 1 -type d -name 'Node-*' | wc -l)
if [[ "$N" -eq 0 ]]; then
    echo "ERROR: No Node-* directories found in $NETWORK_DIR"
    exit 1
fi
echo "Found $N node(s) to restart."

# Stop existing processes first to avoid port conflicts
echo "Stopping any running nodes..."
bash "$(dirname "${BASH_SOURCE[0]}")/killGeth.sh"

# Start each node
for ((i=0; i<N; i++)); do
    NODE_DIR="$NETWORK_DIR/Node-$i"
    HTTP_PORT=$((22000 + i))
    WS_PORT=$((32000 + i))
    P2P_PORT=$((30300 + i))

    ADDRESS=$(grep -o '"address": *"[^"]*"' "$NODE_DIR/data/keystore/accountKeystore" \
              | grep -o '"[^"]*"$' | sed 's/"//g')

    echo "Starting Node-$i (HTTP :$HTTP_PORT, WS :$WS_PORT, P2P :$P2P_PORT)..."
    PRIVATE_CONFIG=ignore \
    geth --datadir "$NODE_DIR/data" \
        --networkid 1337 --nodiscover --verbosity 3 \
        --syncmode full \
        --istanbul.blockperiod 5 --mine --miner.threads 1 --miner.gasprice 0 --emitcheckpoints \
        --http --http.addr 0.0.0.0 --http.port $HTTP_PORT --http.corsdomain "*" --http.vhosts "*" \
        --ws   --ws.addr   0.0.0.0 --ws.port   $WS_PORT   --ws.origins "*" \
        --http.api admin,eth,debug,miner,net,txpool,personal,web3,istanbul \
        --ws.api   admin,eth,debug,miner,net,txpool,personal,web3,istanbul \
        --unlock ${ADDRESS} --allow-insecure-unlock \
        --password "$NODE_DIR/data/keystore/accountPassword" \
        --port $P2P_PORT \
        >> "$NODE_DIR/geth.log" 2>&1 &
    disown

    # Wait until the RPC port responds instead of a blind sleep
    echo -n "  Waiting for Node-$i RPC..."
    for attempt in $(seq 1 20); do
        if curl -s -o /dev/null "http://127.0.0.1:$HTTP_PORT"; then
            echo " ready."
            break
        fi
        sleep 1
    done
done

echo ""
echo "Network restarted. Attach to Node-0 with:"
echo "  geth attach http://127.0.0.1:22000"