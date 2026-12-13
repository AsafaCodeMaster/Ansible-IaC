#!/usr/bin/env bash
set -e

RUNNER_USER="${SUDO_USER:-$USER}"
RUNNER_HOME=$(eval echo "~$RUNNER_USER")
BASE_RUNNER_DIR="$RUNNER_HOME/actions-runners"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/runners_config.json"

echo "[*] Initializing runners for user: $RUNNER_USER ($RUNNER_HOME)"

if ! command -v jq &> /dev/null; then
    sudo apt-get update && sudo apt-get install -y jq curl
fi

if [ -z "$GITHUB_PAT" ]; then
    echo "[!] Error: GITHUB_PAT environment variable is not set."
    exit 1
fi

if [ ! -f "$CONFIG_FILE" ]; then
    echo "[!] Error: Config file not found at $CONFIG_FILE"
    exit 1
fi

echo "[*] Fetching latest GitHub Actions runner version..."
LATEST_VERSION_TAG=$(curl -s https://api.github.com/repos/actions/runner/releases/latest | jq -r '.tag_name')
RUNNER_VERSION="${LATEST_VERSION_TAG#v}"
echo "[*] Latest runner version is: $RUNNER_VERSION"

mkdir -p "$BASE_RUNNER_DIR"
sudo chown -R "$RUNNER_USER:$RUNNER_USER" "$BASE_RUNNER_DIR"
cd "$BASE_RUNNER_DIR"

ARCHIVE="actions-runner-linux-x64-${RUNNER_VERSION}.tar.gz"
if [ ! -f "$ARCHIVE" ]; then
    echo "[*] Downloading GitHub Actions runner v${RUNNER_VERSION}..."
    curl -o "$ARCHIVE" -L "https://github.com/actions/runner/releases/download/${LATEST_VERSION_TAG}/${ARCHIVE}"
    sudo chown "$RUNNER_USER:$RUNNER_USER" "$ARCHIVE"
fi

NUM_RUNNERS=$(jq '.runners | length' "$CONFIG_FILE")

for ((i=0; i<NUM_RUNNERS; i++)); do
    OWNER=$(jq -r ".runners[$i].owner" "$CONFIG_FILE")
    REPO=$(jq -r ".runners[$i].repo" "$CONFIG_FILE")
    
    INSTANCE_NAME="${OWNER}-${REPO}"
    INSTANCE_DIR="$BASE_RUNNER_DIR/$INSTANCE_NAME"

    echo "--------------------------------------------------"
    echo "[*] Processing runner for repository: $OWNER/$REPO"

    mkdir -p "$INSTANCE_DIR"
    sudo chown -R "$RUNNER_USER:$RUNNER_USER" "$INSTANCE_DIR"
    cd "$INSTANCE_DIR"

    # IDEMPOTENCY CHECK: If .credentials exists, runner is already registered
    if [ -f ".credentials" ] && [ -f "config.sh" ]; then
        echo "[*] Runner for $OWNER/$REPO is already configured and registered. Skipping re-registration."
        continue
    fi

    if [ ! -f "config.sh" ]; then
        echo "[*] Extracting runner binaries..."
        tar xzf "$BASE_RUNNER_DIR/$ARCHIVE"
        sudo chown -R "$RUNNER_USER:$RUNNER_USER" "$INSTANCE_DIR"
    fi

    echo "[*] Fetching registration token from GitHub API for $OWNER/$REPO..."
    REG_TOKEN=$(curl -sX POST \
        -H "Authorization: token $GITHUB_PAT" \
        -H "Accept: application/vnd.github+json" \
        "https://api.github.com/repos/$OWNER/$REPO/actions/runners/registration-token" | jq -r '.token')

    if [ "$REG_TOKEN" = "null" ] || [ -z "$REG_TOKEN" ]; then
        echo "[!] Warning: Failed to obtain token for $OWNER/$REPO. Check PAT permissions. Skipping..."
        continue
    fi

    echo "[*] Configuring runner instance: $INSTANCE_NAME..."
    sudo -u "$RUNNER_USER" ./config.sh \
        --url "https://github.com/$OWNER/$REPO" \
        --token "$REG_TOKEN" \
        --name "mgmt-$INSTANCE_NAME" \
        --work "_work" \
        --replace \
        --unattended

    SERVICE_NAME="actions.runner.${OWNER}-${REPO}"
    
    if systemctl list-unit-files | grep -q "${SERVICE_NAME}.service"; then
        sudo ./svc.sh uninstall || true
    fi

    echo "[*] Installing systemd service for $INSTANCE_NAME..."
    sudo ./svc.sh install "$RUNNER_USER"
    sudo ./svc.sh start
    echo "[*] Service successfully started for $INSTANCE_NAME!"
done

sudo chown -R "$RUNNER_USER:$RUNNER_USER" "$BASE_RUNNER_DIR"
echo "--------------------------------------------------"
echo "[*] All runners verified and configured successfully!"
