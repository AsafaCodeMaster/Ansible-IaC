#!/usr/bin/env bash
# rollback.sh <application> [service]
#
# Appelé par le webhook sur le noeud de gestion. Restaure la version "rollback"
# d'un service (ou de toute l'application si aucun service n'est donné), puis
# redéploie via Ansible.
#
# Exemples : rollback.sh gestion-projet backend
#            rollback.sh gestion-projet
set -euo pipefail

# Le webhook tourne sous un autre utilisateur (via sudo) : on fixe HOME et PATH
# explicitement car ~/deployments, ~/.ansible et ansible-playbook en dépendent.
HOME="$(getent passwd "$(id -un)" | cut -d: -f6)"
export HOME
export PATH="${HOME}/.local/bin:/usr/local/bin:/usr/bin:/bin"
export ANSIBLE_NOCOLOR=1

# ---- Paramètres (seule partie à modifier) -----------------------------------
DEPLOYMENTS_DIR="${HOME}/deployments"       # contient <application>/config.yml
ANSIBLE_DIR="${HOME}/ansible"               # contient ansible.cfg, l'inventaire, rollback.yml
PLAYBOOK="${ANSIBLE_DIR}/playbooks/rollback.yml"
TIMEOUT=900                                 # secondes avant d'abandonner Ansible
LOCK_WAIT=600                               # secondes d'attente si un rollback est déjà en cours
LOG_FILE="${DEPLOYMENTS_DIR}/rollback.log"  # journal d'audit de tous les rollbacks
# -----------------------------------------------------------------------------

log() { echo "$(date '+%F %T') [rollback] $*"; }
die() { log "ERREUR : $*"; exit 1; }

[[ -d $DEPLOYMENTS_DIR ]] || { echo "Erreur : $DEPLOYMENTS_DIR introuvable"; exit 1; }

# Tout ce qui est affiché est aussi ajouté au journal (demandes refusées comprises)
exec > >(tee -a "$LOG_FILE") 2>&1

HOST="${1:-}"
APP="${2:-}"
SERVICE="${3:-}"

# Les arguments viennent du réseau (via le webhook) : on n'accepte que des noms
# simples. Cela bloque les chemins ("../") et toute injection dans la commande.
NOM_VALIDE='^[a-z0-9][a-z0-9_-]{0,62}$'
[[ $APP =~ $NOM_VALIDE ]] || die "nom d'application invalide : '${APP}'"
if [[ -n $SERVICE ]]; then
  [[ $SERVICE =~ $NOM_VALIDE ]] || die "nom de service invalide : '${SERVICE}'"
fi

command -v ansible-playbook >/dev/null || die "ansible-playbook introuvable"
CONFIG="${DEPLOYMENTS_DIR}/${APP}/config.yml"
[[ -f $CONFIG ]] || die "application inconnue, fichier absent : ${CONFIG}"

# Un seul rollback à la fois par application : deux services qui plantent en
# même temps réécriraient config.yml en parallèle. Le second attend son tour.
exec 9>"${DEPLOYMENTS_DIR}/${APP}/.rollback.lock"
flock -w "$LOCK_WAIT" 9 || die "un autre rollback de ${APP} est toujours en cours"

log "Début du rollback : application=${APP} service=${SERVICE:-tous}"
cd "$ANSIBLE_DIR"

if timeout "$TIMEOUT" ansible-playbook "$PLAYBOOK" \
     -e "target_host=${HOST}" -e "rollback_service=${SERVICE}"; then
  log "Rollback terminé avec succès : ${APP} ${SERVICE:-tous}"
else
  rc=$?
  die "ansible-playbook a échoué (code ${rc}) pour ${APP} ${SERVICE:-tous}"
fi
