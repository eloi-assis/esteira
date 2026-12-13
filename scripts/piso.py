#!/usr/bin/env python3
"""Piso: acusa mudancas que baixam a barra de qualidade em vez de resolver o problema.

  piso.py                 compara o trabalho atual com a base (origin/HEAD, ou $PISO_BASE)
  piso.py --base REF      compara com outra referencia
  piso.py --staged        olha so o que esta no stage (para pre-commit)
  piso.py --commits       so o que ja foi commitado desde a base (para pre-push); combina com --base
  piso.py vencidas        lista excecoes "piso-ok" com data vencida no repositorio todo

O que acusa, so em linhas ADICIONADAS ou arquivos APAGADOS pela mudanca:
  teste-pulado, teste-apagado, supressao, portao-desligado, limiar-baixado, erro-engolido

Excecao legitima: na mesma linha, ou numa linha so de comentario logo acima, escreva
  piso-ok(AAAA-MM-DD): motivo
A data e o vencimento. Vencida, volta a acusar. Sem data, nao vale.

Saida: 0 limpo, 1 achados, 2 erro de uso ou de git. Sem dependencias alem de git e Python 3.8+.
"""
import re, subprocess, sys, os
from datetime import date

HOJE = date.today().isoformat()
OK = re.compile(r"piso-ok\((\d{4}-\d{2}-\d{2})\):\s*\S")
OK_QUALQUER = re.compile(r"piso-ok")
SO_COMENTARIO = re.compile(r"\s*(#|//|/\*|\*|--|<!--|;)")  # linha de cima so vale se for so comentario

IGNORAR = re.compile(r"(\.md|\.mdx|\.lock|-lock\.json|\.snap|\.svg)$|(^|/)piso\.py$|(^|/)(node_modules|vendor|dist|build)/")
EH_TESTE = re.compile(r"(^|/)(tests?|__tests__|specs?|integration_test)/|[._-](test|spec)\.[a-z]+$|(^|/)test_[^/]+\.py$")
EH_PORTAO = re.compile(r"(^|/)\.github/|(^|/)\.gitlab-ci|(^|/)\.husky/|(^|/)verificar[^/]*$|(^|/)Makefile$|(^|/)justfile$|(^|/)package\.json$|\.(ya?ml|sh)$|(^|/)lefthook|(^|/)\.pre-commit")
EH_CONFIG = re.compile(r"\.(json|ya?ml|toml|ini|cfg|js|cjs|mjs|ts)$|(^|/)verificar[^/]*$|(^|/)Makefile$")

REGRAS = [
    ("teste-pulado", None, re.compile(
        r"\b(it|test|describe|group|testWidgets)\.(skip|only|todo)\s*\(|\b(xit|xdescribe|xtest|fit|fdescribe)\s*\("
        r"|@pytest\.mark\.(skip|skipif|xfail)|@unittest\.skip|pytest\.skip\("
        r"|\bskip:\s*(true|['\"])|@Skip\(|\bt\.Skip(f|Now)?\(|#\[ignore\]|@Disabled|@Ignore\b")),
    ("supressao", None, re.compile(
        r"@ts-ignore|@ts-expect-error|@ts-nocheck|eslint-disable|biome-ignore|#\s*noqa|#\s*type:\s*ignore"
        r"|pylint:\s*disable|//\s*ignore(_for_file)?:|//\s*nolint|#!?\[allow\(|@SuppressWarnings"
        r"|istanbul ignore|c8 ignore|pragma:\s*no cover|coverage:ignore|nosemgrep|NOSONAR")),
    ("portao-desligado", EH_PORTAO, re.compile(
        r"continue-on-error:\s*true|allow_failure:\s*true|\|\|\s*(true|:|exit 0)\s*($|[;#\"'])|--no-verify|\bif:\s*false\b"
        r"|HUSKY=0|--passWithNoTests|--no-fatal-(infos|warnings)|set \+e\b")),
    ("erro-engolido", None, re.compile(
        r"catch\s*(\([^)]*\))?\s*\{\s*\}|except[^:]*:\s*pass\b|on\s+\w+\s+catch\s*\([^)]*\)\s*\{\s*\}")),
]
LIMIAR = re.compile(r"(threshold|fail[_-]?under|min[_-]?coverage|branches|functions|lines|statements|coverage)\W{1,6}(\d+(?:\.\d+)?)", re.I)


def git(*a):
    r = subprocess.run(["git", *a], capture_output=True, text=True)
    if r.returncode:
        print(f"piso: git {' '.join(a)} falhou: {r.stderr.strip()}", file=sys.stderr)
        sys.exit(2)
    return r.stdout


def base_padrao():
    if os.environ.get("PISO_BASE"):
        return os.environ["PISO_BASE"]
    for ref in ("origin/HEAD", "origin/main", "origin/master", "main", "master"):
        if subprocess.run(["git", "rev-parse", "--verify", "-q", ref], capture_output=True).returncode == 0:
            return ref
    print("piso: nao achei a base; passe --base REF ou defina PISO_BASE", file=sys.stderr)
    sys.exit(2)


def excecao(texto):
    """True se ha excecao valida; 'vencida' se venceu; 'sem-data' se mal escrita; None se nao ha."""
    m = OK.search(texto)
    if m:
        return True if m.group(1) >= HOJE else "vencida"
    return "sem-data" if OK_QUALQUER.search(texto) else None


def analisar(args):
    achados = []
    for linha in git("diff", "--name-status", "--diff-filter=D", *args).splitlines():
        caminho = linha.split("\t")[-1]
        if EH_TESTE.search(caminho) and not IGNORAR.search(caminho):
            achados.append((caminho, 0, "teste-apagado", "arquivo de teste removido"))

    arquivo, n, anterior = None, 0, ""
    removidos, adicionados = {}, {}
    for l in git("diff", "--unified=0", "--no-color", "--diff-filter=AM", *args).splitlines():
        if l.startswith("+++ "):
            arquivo = l[6:] if l.startswith("+++ b/") else None
            anterior = ""
            continue
        if l.startswith("--- ") or arquivo is None or IGNORAR.search(arquivo):
            continue
        if l.startswith("@@"):
            m = re.search(r"\+(\d+)", l)
            n = int(m.group(1)) - 1 if m else 0
            anterior = ""
            continue
        if l.startswith("-"):
            if EH_CONFIG.search(arquivo):
                for chave, num in LIMIAR.findall(l[1:]):
                    removidos.setdefault((arquivo, chave.lower()), []).append(float(num))
            continue
        if not l.startswith("+"):
            continue
        n += 1
        texto = l[1:]
        if EH_CONFIG.search(arquivo):
            for chave, num in LIMIAR.findall(texto):
                adicionados.setdefault((arquivo, chave.lower()), []).append((float(num), n, texto))
        ex = excecao(texto) or (excecao(anterior) if SO_COMENTARIO.match(anterior) else None)
        for nome, onde, padrao in REGRAS:
            if onde is not None and not onde.search(arquivo):
                continue
            if padrao.search(texto) or (nome == "erro-engolido" and texto.strip() == "pass" and re.match(r"\s*except\b", anterior)):
                if ex is True:
                    continue
                sufixo = {"vencida": " (excecao VENCIDA)", "sem-data": " (piso-ok sem data nao vale)"}.get(ex, "")
                achados.append((arquivo, n, nome + sufixo, texto.strip()[:110]))
        anterior = texto

    for chave, novos in adicionados.items():
        velhos = removidos.get(chave)
        if not velhos:
            continue
        for num, n, texto in novos:
            if num < max(velhos) and excecao(texto) is not True:
                achados.append((chave[0], n, "limiar-baixado", f"{chave[1]}: {max(velhos):g} -> {num:g}"))
    return achados


def vencidas():
    r = subprocess.run(["git", "grep", "-nI", "piso-ok", "--", ".", ":!*.md", ":!*piso.py"], capture_output=True, text=True)
    ruins = []
    for l in r.stdout.splitlines():
        estado = excecao(l)
        if estado is not True:
            ruins.append(f"{l.strip()[:140]}   <- {estado}")
    print("\n".join(ruins) if ruins else "piso: nenhuma excecao vencida")
    return 1 if ruins else 0


def main():
    a = sys.argv[1:]
    if a[:1] == ["vencidas"]:
        sys.exit(vencidas())
    if a[:1] in (["-h"], ["--help"]):
        print(__doc__); sys.exit(0)
    staged = commits = False
    base = None
    i = 0
    while i < len(a):
        if a[i] == "--staged":
            staged = True
        elif a[i] == "--commits":
            commits = True
        elif a[i] == "--base" and i + 1 < len(a):
            base = a[i + 1]
            i += 1
        else:
            print(__doc__, file=sys.stderr); sys.exit(2)
        i += 1
    if staged and (commits or base):
        print("piso: --staged nao combina com --base nem --commits", file=sys.stderr); sys.exit(2)
    if staged:
        args = ["--cached"]
    else:
        mb = git("merge-base", base or base_padrao(), "HEAD").strip()
        args = [mb, "HEAD"] if commits else [mb]
    achados = analisar(args)
    if not achados:
        print("piso: limpo"); sys.exit(0)
    for arq, n, nome, trecho in achados:
        print(f"{arq}:{n}: [{nome}] {trecho}")
    print(f"\npiso: {len(achados)} mudanca(s) baixam a barra. Resolva a causa, ou registre a excecao com\n"
          "      piso-ok(AAAA-MM-DD): motivo   (a data e o vencimento) e avise o dono.")
    sys.exit(1)


if __name__ == "__main__":
    main()
