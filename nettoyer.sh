#!/usr/bin/env bash
# Efface les rendus finis : branches film/<nom> et resultat/<nom>, plus les
# exécutions « rendu » et leurs morceaux de vidéo, publics eux aussi.
#
#   AGE_MIN=30 ESSAI=true bash nettoyer.sh
#
# Un trailer est gardé si :
#   - une de ses branches a moins de AGE_MIN minutes (il faut pouvoir la récupérer) ;
#   - son rendu tourne encore ;
#   - sa branche film/ contient un fichier « .garder ».
# Rien d'autre n'est touché, `main` compris. ESSAI=true : dit quoi, n'efface rien.
set -euo pipefail

AGE_MIN=${AGE_MIN:-30}
ESSAI=${ESSAI:-false}
[[ "$AGE_MIN" =~ ^[0-9]+$ ]] || { echo "AGE_MIN doit être un nombre de minutes"; exit 1; }
limite=$(( $(date +%s) - AGE_MIN * 60 ))
note() { echo "$1"; echo "- $1" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"; }

# Sans aucune branche à lire, git fetch échoue : on ne l'appelle que s'il y en a.
if [ -n "$(git ls-remote --heads origin 'film/*' 'resultat/*')" ]; then
  git fetch -q --prune --no-tags --depth 1 --filter=blob:none origin \
    '+refs/heads/film/*:refs/rendus/film/*' '+refs/heads/resultat/*:refs/rendus/resultat/*'
else
  git for-each-ref --format='delete %(refname)' refs/rendus | git update-ref --stdin
fi

# Exécutions « rendu » : id, état, branche, date de début.
runs=$(gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs?per_page=100" --jq \
  '.workflow_runs[] | select(.name == "rendu" and (.head_branch | startswith("film/")))
   | [.id, .status, .head_branch, (.run_started_at | fromdate)] | @tsv')
en_cours() { awk -F'\t' -v b="film/$1" '$3 == b && $2 != "completed" { t = 1 } END { exit !t }' <<< "$runs"; }

gardes=" "
rates=0
effaces=0
noms=$(git for-each-ref --format='%(refname)' refs/rendus | sed -E 's#^refs/rendus/(film|resultat)/##' | sort -u)
for nom in $noms; do
  refs=$(git for-each-ref --format='%(refname)' "refs/rendus/film/$nom" "refs/rendus/resultat/$nom")
  recente=0
  for r in $refs; do
    t=$(git log -1 --format=%ct "$r")
    if [ "$t" -gt "$recente" ]; then recente=$t; fi
  done
  raison=""
  if [ "$recente" -gt "$limite" ]; then raison="trop récent"
  elif en_cours "$nom"; then raison="rendu en cours"
  elif [ -n "$(git ls-tree --name-only "refs/rendus/film/$nom" .garder 2>/dev/null)" ]; then raison="marqué à garder"
  fi
  if [ -n "$raison" ]; then
    note "$nom : gardé ($raison)"
    gardes+="$nom "
    continue
  fi
  options=(); cibles=()
  for r in $refs; do
    b=${r#refs/rendus/}
    # Si la branche bouge entre-temps (nouveau rendu), GitHub refuse de l'effacer.
    options+=("--force-with-lease=refs/heads/$b:$(git rev-parse "$r")")
    cibles+=(":refs/heads/$b")
  done
  if [ "$ESSAI" = true ]; then note "$nom : serait effacé (${cibles[*]#:refs/heads/})"; continue; fi
  if git push -q --atomic "${options[@]}" origin "${cibles[@]}"; then
    note "$nom : effacé"
    effaces=$((effaces + 1))
  else
    note "$nom : NON effacé"
    gardes+="$nom "
    rates=1
  fi
done

# Exécutions finies dont le trailer n'est pas gardé : leurs morceaux partent avec.
while IFS=$'\t' read -r id etat branche debut; do
  [ -n "$id" ] && [ "$etat" = completed ] && [ "$debut" -le "$limite" ] || continue
  case "$gardes" in *" ${branche#film/} "*) continue ;; esac
  if [ "$ESSAI" = true ]; then note "exécution $id ($branche) : serait effacée"; continue; fi
  gh api -X DELETE "repos/$GITHUB_REPOSITORY/actions/runs/$id" > /dev/null \
    || { note "exécution $id ($branche) : NON effacée"; rates=1; }
done <<< "$runs"

note "Trailers effacés : $effaces"
exit $rates
