#!/bin/bash
# View and search logs for a QBFT-Network deployment.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NETWORK_DIR="$SCRIPT_DIR/QBFT-Network"

# Color codes
RESET='\033[0m'
BOLD='\033[1m'

# Per-node prefix colors (cycles if > 5 nodes)
NODE_COLORS=(
    '\033[36m'          # cyan
    '\033[35m'          # magenta
    '\033[34m'          # blue
    '\033[32m'          # green
    '\033[38;5;129m'    # purple
)

# Colorize a single log line based on its level (case‑insensitive)
colorize_line() {
    local line="$1"
    # Use case‑insensitive matching with GNU sed 'I' flag.
    # For BSD/macOS sed, replace 'I' with 'i' or use [Ww][Aa][Rr][Nn] patterns.
    echo "$line" | sed -E \
        -e 's/.*(WARN|WARNING).*/'$(printf '\033[33m')'&'$(printf '\033[0m')'/I' \
        -e 's/.*(ERROR|ERR).*/'$(printf '\033[31;1m')'&'$(printf '\033[0m')'/I' \
        -e 's/.*(FATAL|CRIT).*/'$(printf '\033[41;1m')'&'$(printf '\033[0m')'/I' \
        -e 's/.*INFO.*/'$(printf '\033[37m')'&'$(printf '\033[0m')'/I'
}

# Helpers
usage() {
    echo "Usage: ./logs.sh [COMMAND] [OPTIONS]"
    echo ""
    echo "Commands:"
    echo "  tail  [NODE]         Stream logs live. NODE is 0-based index (default: all nodes)"
    echo "  show  [NODE] [LINES] Print last N lines. NODE index or 'all' (default: all, 50 lines)"
    echo "  grep  PATTERN [NODE] Search for a pattern. NODE index or 'all' (default: all)"
    echo "  clear [NODE]         Clear log file(s)"
    echo ""
    echo "Examples:"
    echo "  ./logs.sh tail           # stream all nodes, interleaved + colored"
    echo "  ./logs.sh tail 0         # stream Node-0 only"
    echo "  ./logs.sh show 1 100     # last 100 lines of Node-1"
    echo "  ./logs.sh grep istanbul  # search all logs"
    echo "  ./logs.sh clear          # clear all logs"
}

check_network() {
    if [[ ! -d "$NETWORK_DIR" ]]; then
        echo "ERROR: QBFT-Network not found at $NETWORK_DIR"
        exit 1
    fi
}

resolve_node_indices() {
    local node="$1"
    if [[ -z "$node" || "$node" == "all" ]]; then
        find "$NETWORK_DIR" -maxdepth 1 -type d -name 'Node-*' \
            | grep -oP '\d+' | sort -n
    else
        echo "$node"
    fi
}

# tail
cmd_tail() {
    local node="$1"
    local indices
    mapfile -t indices < <(resolve_node_indices "$node")

    echo "Streaming logs (Ctrl+C to stop)..."
    echo "---"

    for idx in "${indices[@]}"; do
        local log="$NETWORK_DIR/Node-$idx/geth.log"
        [[ -f "$log" ]] || continue

        local color="${NODE_COLORS[$((idx % ${#NODE_COLORS[@]}))]}"
        local prefix
        prefix="$(printf "${BOLD}${color}[Node-$idx]${RESET} ")"

        tail -f "$log" | while IFS= read -r line; do
            colored_line=$(colorize_line "$line")
            printf "%s%s\n" "$prefix" "$colored_line"
        done &
    done

    wait
}

# show: last N lines
cmd_show() {
    local node="$1"
    local lines="${2:-50}"
    local indices
    mapfile -t indices < <(resolve_node_indices "$node")

    echo "Last $lines lines:"
    echo "---"

    for idx in "${indices[@]}"; do
        local log="$NETWORK_DIR/Node-$idx/geth.log"
        [[ -f "$log" ]] || continue

        local color="${NODE_COLORS[$((idx % ${#NODE_COLORS[@]}))]}"
        local prefix
        prefix="$(printf "${BOLD}${color}[Node-$idx]${RESET} ")"

        tail -n "$lines" "$log" | while IFS= read -r line; do
            colored_line=$(colorize_line "$line")
            printf "%s%s\n" "$prefix" "$colored_line"
        done
    done
}

# grep
cmd_grep() {
    local pattern="$1"
    local node="$2"
    if [[ -z "$pattern" ]]; then
        echo "ERROR: Please provide a search pattern."
        echo "  Usage: ./logs.sh grep PATTERN [NODE]"
        exit 1
    fi

    local indices
    mapfile -t indices < <(resolve_node_indices "$node")
    echo "Searching for '$pattern'..."
    echo "---"
    local found=0

    for idx in "${indices[@]}"; do
        local log="$NETWORK_DIR/Node-$idx/geth.log"
        [[ -f "$log" ]] || continue

        local color="${NODE_COLORS[$((idx % ${#NODE_COLORS[@]}))]}"
        local prefix
        prefix="$(printf "${BOLD}${color}[Node-$idx]${RESET} ")"

        while IFS= read -r line; do
            printf "%s%s\n" "$prefix" "$line"
            found=1
        done < <(grep -i "$pattern" "$log" || true)
    done

    [[ $found -eq 0 ]] && echo "No matches found."
}

# clear
cmd_clear() {
    local node="$1"
    local indices
    mapfile -t indices < <(resolve_node_indices "$node")
    for idx in "${indices[@]}"; do
        local log="$NETWORK_DIR/Node-$idx/geth.log"
        [[ -f "$log" ]] || continue
        > "$log"
        echo "Cleared: $log"
    done
}

# Dispatch
check_network

COMMAND="${1:-}"
shift || true

case "$COMMAND" in
    tail)   cmd_tail   "$@" ;;
    show)   cmd_show   "$@" ;;
    grep)   cmd_grep   "$@" ;;
    clear)  cmd_clear  "$@" ;;
    ""|help|--help|-h) usage ;;
    *)
        echo "ERROR: Unknown command '$COMMAND'"
        usage; exit 1 ;;
esac