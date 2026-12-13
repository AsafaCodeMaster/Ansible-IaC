#!/usr/bin/env bash
set -e

# Utilisation : ./deploy-app.sh <target_host> <app_name> <backend|frontend> <new_version>
# Exemple : ./deploy-app.sh service_web gestion-projet backend sha-abc1234

TARGET_HOST="$1"
APP_NAME="$2"
SERVICE="$3"
NEW_VERSION="$4"

if [ -z "$TARGET_HOST" ] || [ -z "$APP_NAME" ] || [ -z "$SERVICE" ] || [ -z "$NEW_VERSION" ]; then
    echo "Error: Arguments manquants."
    echo "Utilisation : $0 <target_host> <app_name> <backend|frontend> <new_version>"
    exit 1
fi

if [ "$SERVICE" != "backend" ] && [ "$SERVICE" != "frontend" ]; then
    echo "Error: Le service doit etre 'backend' ou 'frontend'."
    exit 1
fi

# Chemins fixes sur la machine de gestion
CONFIG_PATH="/home/vagrant/deployments/$APP_NAME/config.yml"
ANSIBLE_DIR="/home/vagrant/ansible"

echo "1/5 Verification du fichier de configuration $CONFIG_PATH..."
if [ ! -f "$CONFIG_PATH" ]; then
    echo "Error: Fichier de configuration introuvable : $CONFIG_PATH"
    exit 1
fi

echo "2/5 Mise a jour de la version de $SERVICE vers $NEW_VERSION pour $APP_NAME..."

# Mise a jour de la cle version sous la section du service cible dans config.yml
python3 -c "
config_file = '$CONFIG_PATH'
target_service = '$SERVICE'
new_ver = '$NEW_VERSION'

with open(config_file, 'r') as f:
    lines = f.readlines()

in_service = False
updated = False
new_lines = []

for line in lines:
    stripped = line.strip()
    if stripped == f'{target_service}:':
        in_service = True
    elif in_service and line.startswith('  ') and not line.startswith('    ') and stripped.endswith(':'):
        in_service = False

    if in_service and stripped.startswith('version:'):
        indent = line[:len(line) - len(line.lstrip())]
        new_lines.append(f'{indent}version: {new_ver}\n')
        updated = True
    else:
        new_lines.append(line)

if not updated:
    raise SystemExit(f'Cle version introuvable pour {target_service} dans {config_file}')

with open(config_file, 'w') as f:
    f.writelines(new_lines)
"

echo "3/5 Fichier $CONFIG_PATH mis a jour."

# Execution du playbook Ansible depuis le repertoire Ansible
echo "4/5 Verification du repertoire Ansible $ANSIBLE_DIR..."
if [ ! -d "$ANSIBLE_DIR" ]; then
    echo "Error: Repertoire Ansible introuvable : $ANSIBLE_DIR"
    exit 1
fi

echo "5/5 Lancement du playbook de deploiement sur $TARGET_HOST..."
cd "$ANSIBLE_DIR"
ansible-playbook playbooks/deploy.yml --extra-vars "target_host=$TARGET_HOST app_name=$APP_NAME"
