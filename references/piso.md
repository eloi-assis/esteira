# Piso: o que a máquina faz cumprir

Instrução em texto é conselho; o modelo cumpre quase sempre, e "quase" não serve para o que não pode falhar. Tudo o que der para checar por máquina sai do texto e entra aqui.

## Montar num projeto

1. **Descubra** a pilha e os comandos reais (manifestos, scripts existentes, CI existente). Respeite o que já há; não troque ferramenta sem pedido.
2. **`./verificar`** na raiz: um script que roda, nesta ordem e parando no primeiro erro, formatação (modo checagem), lint, tipos, testes e `python3 scripts/piso.py`. Modelo em `assets/verificar`. Tem de rodar igual na máquina e no CI, sem segredo e sem rede sempre que possível.
3. **Adote**: na pasta do projeto, rode o `scripts/adotar.sh` desta skill. Ele copia `piso.py`, `guarda.sh`, `guardar.sh` e `ja-passou.sh` para `scripts/`, põe os ganchos do git em `.githooks/` e as regras no `AGENTS.md`, sem sobrescrever o que existe. O projeto não pode depender de a skill, ou de um agente específico, estar instalada. Se o projeto será usado por agente que lê skills do repositório, acrescente `--skill`.
4. **CI**: um fluxo que, em todo pull request e em todo push na principal, chama `./verificar` e nada mais. Modelo em `assets/ci.yml`; ele não repete na principal a bateria que o mesmo conteúdo já passou no pull request. Passo dado como "só no CI" precisa ter sido tentado localmente (Docker incluso); os que sobrarem vão para o `PISO.md` com o motivo: segredo, assinatura, publicação, sistema operacional. Proteja a branch principal para exigir esse fluxo verde (isto muda configuração do repositório: peça o sim do dono).
5. **`PISO.md`** na raiz, a partir de `assets/PISO.md`: uma tabela de regra, o que faz cumprir, número de hoje.
6. **Prove que o portão fecha.** Para cada linha do `PISO.md`, introduza uma violação de propósito, veja o `./verificar` falhar, desfaça, veja passar. Portão que nunca foi visto fechando conta como inexistente. Cole as duas saídas na resposta.
7. Complete a seção `## Esteira` do `AGENTS.md` com os comandos reais do projeto. Curto: o que o agente descobre sozinho não entra.

A guarda de commit e push (ganchos em `.githooks/`; no Claude Code, também a do plugin) protege a branch principal do remoto. Os ganchos precisam ser ligados em cada clone: `git config core.hooksPath .githooks`. Se o dono decidir outra coisa (trabalhar direto na principal, ou proteger outra branch), grave a decisão no `PISO.md` numa linha própria, `Branch protegida: <nome>` ou `Branch protegida: nenhuma`, em vez de escolher entre a guarda e a instrução do dono.

Projeto herdado com muita violação: não tente zerar. Grave o número de hoje no `PISO.md` como teto e faça o `./verificar` falhar só se piorar (catraca). Apertar é silencioso; afrouxar é barulhento.

## As cinco saídas fáceis

O `piso.py` olha só as linhas que a mudança acrescenta e os arquivos que ela apaga:

| Achado | Exemplos |
|---|---|
| teste-pulado, teste-comentado, teste-apagado | `.skip`, `.only`, `xit(`, `@pytest.mark.skip`, `t.Skip`, `#[ignore]`, `# def test_`, arquivo de teste removido |
| supressao | `@ts-ignore`, `eslint-disable`, `// ignore:`, `# noqa`, `# type: ignore` |
| portao-desligado | `continue-on-error: true`, `\|\| true`, `\|\| echo`, `--exit-zero`, `if: ${{ false }}`, passo de CI comentado, `--no-verify` |
| limiar-baixado | número de cobertura ou limite menor que o anterior, em configuração de teste ou de CI |
| erro-engolido | `catch {}` vazio, `.catch(() => {})`, `except: pass` |

Exceção legítima existe (biblioteca sem tipos, teste de plataforma indisponível). Marque `piso-ok(AAAA-MM-DD): motivo` na própria linha ou numa linha só de comentário logo acima. A data é o vencimento, no máximo 90 dias; sem `: motivo` não vale. Vencida, o guarda volta a acusar; `python3 scripts/piso.py vencidas` lista as vencidas e as mal escritas. Para apagar um teste de propósito, acrescente ao `PISO.md` a linha `piso-ok(AAAA-MM-DD): apaga <caminho> porque <motivo>`.

Modos: sem opção compara o trabalho atual com a base (`$PISO_BASE`, `origin/HEAD`, `main`, `master`, `trunk`); `--com-novos` inclui arquivos ainda não adicionados; `--staged` para pre-commit; `--commits` ou `--tip REF` para pre-push. Saída 0 limpo, 1 achados, 2 erro.

O guarda é uma rede de padrões de texto: pega o descuido e a pressa, não pega quem quer burlar (dá para enfraquecer um teste trocando a asserção). Por isso a revisão independente continua existindo para mudança sensível.

## Entrega e deploy

- Produção só é publicada pelo CI, a partir da principal verde. Nunca da máquina, nunca de branch.
- Antes do primeiro deploy do projeto, escreva no `PISO.md` como desfazer (comando ou passo exato) e execute uma vez em ambiente de teste. Caminho de volta nunca exercitado não conta.
- Mudança de esquema em duas etapas: primeiro acrescenta (compatível com o código atual), publica, migra os dados, só então remove num deploy posterior. Migração destrutiva pede o sim do dono e backup conferido.
- Depois do deploy, uma checagem de fumaça na superfície real (a rota principal responde, a tela abre) e a taxa de erro por alguns minutos. Erro acima do dobro do normal: desfaça primeiro, investigue depois.
- Falha intermitente no CI ganha uma nova execução, uma só. Repetiu, é bug: conserte ou isole com `piso-ok` e data.
- Entrada controlada pelo usuário em fluxo do GitHub Actions passa por variável de ambiente, nunca interpolada direto no `run:`.
