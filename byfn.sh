#!/bin/bash
# This file creates a first test network, modelled after the byfn network of Hyperledger Fabric.

set -e

# Parameters
read -p 'Number of nodes: ' N

# Source environment files to load node/geth into PATH
source ~/.bash_profile 2>/dev/null || true
source ~/.bashrc       2>/dev/null || true
source ~/.profile      2>/dev/null || true

# Pre-requisite checks
echo "Checking versions..."

NODE_MAJOR=$(node --version 2>/dev/null | sed 's/v//' | cut -d. -f1)
if [[ -z "$NODE_MAJOR" ]]; then
    echo "ERROR: node not found. Please install Node.js v16 or later."
    exit 1
elif [[ "$NODE_MAJOR" -lt 16 ]]; then
    echo "ERROR: Node.js v${NODE_MAJOR} is too old. Please use v16 or later."
    exit 1
else
    echo "Node.js version OK: $(node --version)"
fi

if ! command -v geth &>/dev/null; then
    echo "ERROR: geth (GoQuorum) not found. Please install GoQuorum."
    exit 1
fi

if ! command -v npx &>/dev/null; then
    echo "ERROR: npx not found. Please install Node.js / npm."
    exit 1
fi

echo "All pre-requisites found."

# Directory setup
echo "Creating directory structure..."

if [[ -d QBFT-Network ]]; then
    echo "Deleting material from previous deployment..."
    rm -rf QBFT-Network
fi
mkdir QBFT-Network
cd QBFT-Network

for ((i=0; i<N; i++)); do
    mkdir -p Node-$i/data/keystore
done

echo "Created directories:"
tree 2>/dev/null || find . -type d | sort

# Generate artifacts
echo "Generating genesis artifacts..."
npx quorum-genesis-tool \
    --consensus qbft \
    --chainID 1337 \
    --blockperiod 5 \
    --requestTimeout 10 \
    --epochLength 30000 \
    --difficulty 1 \
    --gasLimit '0xFFFFFF' \
    --coinbase '0x0000000000000000000000000000000000000000' \
    --validators $N \
    --members 0 \
    --bootnodes 0 \
    --outputPath 'artifacts'

# Flatten the nested output folder quorum-genesis-tool creates.
# The tool writes into artifacts/<uuid>/goQuorum and artifacts/<uuid>/validator*/
# Find that single subdirectory explicitly rather than relying on ls expansion.
NESTED=$(find artifacts -mindepth 1 -maxdepth 1 -type d | head -1)
if [[ -z "$NESTED" ]]; then
    echo "ERROR: quorum-genesis-tool produced no output in artifacts/"
    exit 1
fi
echo "Flattening $NESTED -> artifacts/"
mv "$NESTED"/* artifacts/
rmdir "$NESTED"

echo "Current directory structure:"
tree 2>/dev/null || find . | sort

# Use an absolute anchor from here on — no more cd-relative navigation
NETWORK_DIR="$PWD"   # we are inside QBFT-Network at this point
GOQUORUM_DIR="$NETWORK_DIR/artifacts/goQuorum"
ARTIFACTS_DIR="$NETWORK_DIR/artifacts"

# Update IP and ports in static-nodes.json
STATIC_NODES="$GOQUORUM_DIR/static-nodes.json"

for ((i=0; i<N; i++)); do
    P2P_PORT=$((30300 + i))
    RAFT_PORT=$((53000 + i))
    echo "Patching node $i — P2P: $P2P_PORT, RAFT: $RAFT_PORT"
    sed -i "$((i+2)) s/<HOST>/127.0.0.1/" "$STATIC_NODES"
    sed -i "$((i+2)) s/30303/$P2P_PORT/"  "$STATIC_NODES"
    sed -i "$((i+2)) s/53000/$RAFT_PORT/" "$STATIC_NODES"
done

echo "Updated static-nodes.json:"
cat "$STATIC_NODES"

# Copy genesis and node keys into each node directory
for ((i=0; i<N; i++)); do
    NODE_DATA="$NETWORK_DIR/Node-$i/data"
    if [[ ! -d "$NODE_DATA" ]]; then
        echo "ERROR: $NODE_DATA does not exist. Directory setup may have failed."
        exit 1
    fi
    cp "$STATIC_NODES" "$GOQUORUM_DIR/genesis.json" "$NODE_DATA/"
    cp "$ARTIFACTS_DIR/validator$i/nodekey"* "$ARTIFACTS_DIR/validator$i/address" "$NODE_DATA/"
    cp "$ARTIFACTS_DIR/validator$i/account"* "$NODE_DATA/keystore/"
done

# Initialise each node's chain database
for ((i=0; i<N; i++)); do
    echo "Initialising Node-$i..."
    geth --datadir "$NETWORK_DIR/Node-$i/data" init "$NETWORK_DIR/Node-$i/data/genesis.json"
done

# Start nodes
for ((i=0; i<N; i++)); do
    HTTP_PORT=$((22000 + i))
    WS_PORT=$((32000 + i))
    P2P_PORT=$((30300 + i))
    NODE_DATA="$NETWORK_DIR/Node-$i/data"

    ADDRESS=$(grep -o '"address": *"[^"]*"' "$NODE_DATA/keystore/accountKeystore" \
              | grep -o '"[^"]*"$' | sed 's/"//g')

    echo "Starting Node-$i (HTTP :$HTTP_PORT, WS :$WS_PORT, P2P :$P2P_PORT)..."
    PRIVATE_CONFIG=ignore \
    geth --datadir "$NODE_DATA" \
        --networkid 1337 --nodiscover --verbosity 3 \
        --syncmode full \
        --istanbul.blockperiod 5 --mine --miner.threads 1 --miner.gasprice 0 --emitcheckpoints \
        --http --http.addr 0.0.0.0 --http.port $HTTP_PORT --http.corsdomain "*" --http.vhosts "*" \
        --ws   --ws.addr   0.0.0.0 --ws.port   $WS_PORT   --ws.origins "*" \
        --http.api admin,eth,debug,miner,net,txpool,personal,web3,istanbul \
        --ws.api   admin,eth,debug,miner,net,txpool,personal,web3,istanbul \
        --unlock ${ADDRESS} --allow-insecure-unlock \
        --password "$NODE_DATA/keystore/accountPassword" \
        --port $P2P_PORT \
        >> "$NETWORK_DIR/Node-$i/geth.log" 2>&1 &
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
echo "Network is up. Attach to Node-0 with:"
echo "  geth attach http://127.0.0.1:22000"