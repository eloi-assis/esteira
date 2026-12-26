# esteira

Skill de processo para produto, código e manutenção de projetos. O conteúdo está em `SKILL.md`.

O núcleo não depende de agente nem de modelo: texto, scripts em bash e python3, ganchos do git e CI. Para o Claude Code há também um plugin, que acrescenta uma guarda própria, a faixa e um comando.

| | Qualquer agente | Claude Code com o plugin |
|---|---|---|
| Processo (`SKILL.md`, `references/`) | sim | sim |
| `./verificar`, `piso.py`, CI | sim | sim |
| Guarda de commit e push | ganchos do git, ligados por projeto | também automática, em projeto com a esteira |
| Trava de issues e pull requests de fora | só a regra, em texto | sim |
| Faixa e `/esteira-estado` | não | sim |

## Em qualquer agente

Clone onde o seu agente procura skills. `~/.agents/skills` é o lugar comum a vários; confira na documentação do seu:

    git clone https://github.com/eloi-assis/esteira ~/.agents/skills/esteira

Depois, na pasta de cada projeto:

    bash ~/.agents/skills/esteira/scripts/adotar.sh

Isso põe no projeto os scripts, os ganchos do git e as regras no `AGENTS.md`. Não sobrescreve nada nem faz commit. Com as regras no `AGENTS.md`, o projeto funciona até em agente que não lê skills; se o seu não lê o `AGENTS.md`, aponte o arquivo de instruções dele para lá. Para atualizar: `git pull` na skill e `adotar.sh --atualizar` no projeto.

Com `--skill`, o `adotar.sh` copia também a skill para `.agents/skills/esteira` do projeto. Use quando a skill não estiver na pasta do usuário (agente na nuvem, outra pessoa no projeto); com as duas, alguns agentes a listam duas vezes.

Conferido em 22/12/2026: o Gemini CLI e o Codex acham a skill em `.agents/skills`, na pasta do usuário e na do projeto, e o Codex lê o `AGENTS.md`.

Em cada clone novo do projeto, ligue a guarda: `git config core.hooksPath .githooks`. Ela é guarda-corpo (`git commit --no-verify` passa); o que barra de verdade é o CI, com a branch principal protegida.

## No Claude Code

O plugin está no marketplace `eloi-assis/eloipa-plugins`.

Em todas as sessões da conta, nuvem incluída: em claude.ai/customize/plugins, Add → Add marketplace → `eloi-assis/eloipa-plugins`, e ligue o plugin `esteira`.

Só num computador, como plugin:

    /plugin marketplace add eloi-assis/eloipa-plugins
    /plugin install esteira@eloipa-plugins

Só num computador, como pasta de skill (não use junto com o plugin, ou a skill aparece duas vezes):

    git clone https://github.com/eloi-assis/esteira ~/.claude/skills/esteira

Atualizar a pasta: `git -C ~/.claude/skills/esteira pull`.

## O que o plugin traz além da skill

Instalado como plugin, a esteira traz também um mod (`hooks/`, `shell/` e `types/`). Fora a trava de issues e pull requests, ele só age em projeto que adotou a esteira (tem `PISO.md` ou `verificar` na raiz). A pasta de skill não traz o mod.

**Guarda de commit e push.** Um `git` próprio entra na frente do PATH dos comandos do modelo e repassa tudo ao git de verdade, menos `commit` e `push`:

- recusa commit direto na branch principal e push para ela (a primeira publicação num remoto vazio passa); uma linha `Branch protegida: <nome>` ou `Branch protegida: nenhuma` no `PISO.md` troca qual branch é protegida;
- o git de verdade é procurado só nas pastas do PATH depois da guarda, então um git de teste posto antes dela não entra em laço com ela; `ESTEIRA_GIT_REAL=<caminho>` fixa o git de verdade;
- ramos `wip/*` guardam trabalho em andamento: commit e push neles não rodam o piso (veja `scripts/guardar.sh`);
- antes do commit, roda `scripts/piso.py --staged` sobre exatamente o que o commit vai gravar (`-a`, `-i` e caminhos incluídos);
- antes do push, roda o piso em cada branch enviada (`--tip`), inclusive em `--all`; recusa `--mirror` e refspec com curinga;
- apelidos contam (`git ci`, encadeados); apelido de shell (`!git commit ...`) é recusado, porque roda fora da guarda;
- `-h`, `--help` e `--dry-run` passam direto. Sem `piso.py` ou sem `python3`, avisa e deixa passar.

O piso usado é o `scripts/piso.py` do projeto; sem ele, o do plugin.

**Trava de issues e pull requests de fora.** Antes de o modelo agir sobre uma issue ou um pull request do GitHub (merge, revisão, comentário, fechar, baixar o código, aprovar CI), o mod confere de quem é o item. Sendo da conta do GitHub em uso, segue. Sendo de outra, ou sem conseguir conferir, pergunta ao dono; sem um sim, recusa. O sim vale para uma ação. Ler é sempre livre. Vale em qualquer projeto, com ou sem a esteira adotada, para `gh`, `gh api`, `curl` na API, `git fetch` de `pull/N`, e as ferramentas do GitHub por MCP e pelo Composio. Não vê o que um script faz por dentro, nem código baixado pelo endereço de um fork.

**Faixa acima da caixa de mensagem.** `esteira · <caminho da skill> · verificar ✓ há 3 min · piso limpo · piso-ok vence em 12 d · não salvo há 8 min`, com verde, amarelo e vermelho onde pede atenção. Aparece onde o Claude Code desenha mods: terminal, sessão local na aba Code do app de desktop e VS Code. Em sessão na nuvem, vista no desktop, no navegador ou no celular, pode não haver tela ligada, e aí a faixa não aparece; use `/esteira-estado`. O resultado do `./verificar` só conta quando o comando inteiro foi o verificar (sem pipe nem outro comando depois), para o código de saída ser o dele.

"Não salvo" conta desde a mudança mais antiga que ainda não está no remoto, nem no ramo nem na cópia `wip/` do `guardar.sh`; fica amarelo aos 30 minutos.

**`/esteira-estado`.** Responde na conversa, em texto, com a mesma linha da faixa, calculada na hora. Não depende de tela.

Limites:

- É guarda-corpo contra deslize, não barreira: `/usr/bin/git commit` passa por fora.
- Ligado no meio de uma sessão, a guarda vale a partir da próxima sessão; a faixa vale na hora. Se o PATH da sessão não puder ser mudado, o mod põe o PATH na frente dos comandos que mencionam git e commit/push.
- Custo: cerca de 5 a 10 ms por chamada de git. O piso roda em commit e push e também a cada recálculo da faixa: no início da sessão e 10 s depois da última mudança (edição de arquivo ou comando que não seja só leitura), com limite de 60 s por recálculo.
- Módulos de hooks em plugins instalados ainda estão em liberação gradual no Claude Code: onde não estiverem ligados, o plugin funciona só como skill.

## Testes

`./verificar` roda tudo; o CI chama o mesmo comando. `testes/piso.sh` cobre o `scripts/piso.py`, `testes/ganchos.sh` cobre os ganchos do git, o `scripts/adotar.sh`, o `scripts/ja-passou.sh` e o `scripts/entradas.sh`, `testes/wrapper.sh` cobre a guarda (`shell/bin/git`) e o `scripts/guardar.sh` e `claude plugin test .` cobre o módulo de hooks, com a árvore da faixa validada pelas regras de cada tela (não prova que o app a mostra) e o `/esteira-estado`. As baterias em shell precisam de bash, python3, git e do `date` do GNU.
