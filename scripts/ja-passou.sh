#!/usr/bin/env bash
# No CI da principal: o conteudo desta versao ja passou no ./verificar de um pull request?
# Sai 0 so com prova: um artefato verificar-<arvore>, deixado por este mesmo fluxo, num pull request do
# proprio repositorio, em execucao que terminou verde. Na duvida ou em erro sai 1, e o CI roda tudo.
# Precisa de gh, GH_TOKEN e da permissao actions: read. Modelo de uso em assets/ci.yml da esteira.
set -uo pipefail
arvore=$(git rev-parse 'HEAD^{tree}') || exit 1
fluxo=${GITHUB_WORKFLOW_REF%%@*}; fluxo=${fluxo#"$GITHUB_REPOSITORY/"}
execucoes=$(gh api "repos/$GITHUB_REPOSITORY/actions/artifacts?name=verificar-$arvore&per_page=20" --jq \
  '.artifacts[].workflow_run | select(.id != null and .head_repository_id == .repository_id) | .id') || exit 1
for id in $execucoes; do
  estado=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$id" --jq '[.event, .conclusion, .path] | join(" ")') || continue
  if [ "$estado" = "pull_request success $fluxo" ]; then
    echo "este conteudo ja passou no pull request (execucao $id): a bateria nao roda de novo."
    exit 0
  fi
done
echo "sem prova de que este conteudo ja passou: roda a bateria inteira."
exit 1
