# Piso

O que este projeto exige e o que faz cumprir. Regra sem mecanismo não entra na tabela; vai para "Padrões".
Apertar é livre. Afrouxar pede o sim do dono e fica registrado em "Exceções".
<!-- Se a branch protegida não for a principal do remoto, escreva numa linha: Branch protegida: <nome> (ou: nenhuma) -->

| Regra | O que faz cumprir | Hoje | Portão visto fechando em |
|---|---|---|---|
| Formatação | `./verificar` → formato | | |
| Sem avisos de lint | `./verificar` → lint | | |
| Tipos | `./verificar` → tipos | | |
| Testes passam | `./verificar` → testes | | |
| A barra não baixa | `./verificar` → `scripts/piso.py` | | |
| Principal só recebe com CI verde | proteção de branch | | |

## Padrões (julgamento, lidos na revisão)

## Exceções em aberto
Ver `python3 scripts/piso.py vencidas`. Cada `piso-ok` no código tem data de vencimento.

## Deploy
- Como publicar:
- Como desfazer (exercitado em AAAA-MM-DD):
- Checagem de fumaça:
