#!/bin/bash
export DEBIAN_FRONTEND=noninteractive

echo "[*] Updating system packages and installing dependencies..."
sudo apt update && sudo apt install -y ansible git curl build-essential

echo "[*] Installing required Ansible collections (community.docker)..."
ansible-galaxy collection install community.docker
ansible-galaxy collection install "community.general:<8.0.0" -p ~/.ansible/collections --force
echo "[*] Setting up Ansible vault password..."
if [ ! -f ~/.vault_pass.txt ]; then
    read -s -p "Enter your master Ansible Vault password: " vault_pass
    echo "$vault_pass" > ~/.vault_pass.txt
    chmod 600 ~/.vault_pass.txt
    echo -e "\n[*] Vault password stored successfully in ~/.vault_pass.txt"
fi

echo "[*] Ensuring SSH key exists for inter-VM communication..."
if [ ! -f ~/.ssh/id_ed25519 ]; then
    ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
fi

echo "[*] Bootstrap completed successfully! You can now sync your ansible/ and deployments/ folders."
