# Produto: do pedido ao combinado

Objetivo: sair com um combinado de uma página que o dono aprovou, antes de escrever código de produção. O risco que isto cobre é construir bem a coisa errada.

## 1. Desafie o pedido antes de detalhar

Responda você mesmo, pesquisando no código e nos documentos, e pergunte ao dono só o que não der para descobrir:

- Quem tem esse problema hoje, pelo nome? O que essa pessoa faz hoje no lugar?
- Que resultado observável muda se isto existir? Transforme pedido vago em critério que dá para medir ("mais rápido" vira "lista abre em menos de 1 s com 5 mil itens").
- Qual a menor versão que entrega esse resultado? Proponha cortar antes de propor acrescentar.

Se não houver usuário nem resultado nomeável, diga isso ao dono em uma frase e pergunte se quer seguir mesmo assim. Não bloqueie.

## 2. Entrevista em rodadas

Antes da primeira rodada, levante o domínio em três listas curtas, pesquisando primeiro e perguntando só o que faltar:

- **Termos do negócio**, de cinco a dez, cada um com uma definição de uma linha, nas palavras do dono. Eles nomeiam o código, os testes e a interface; dois nomes para a mesma coisa, ou um nome para duas, é decisão a levar ao dono.
- **Eventos**, no passado e em ordem ("pedido feito", "pagamento recusado", "pedido enviado"). Cada lacuna ou ramificação entre dois eventos é um caso de borda ou uma decisão em aberto.
- **Regras que nunca quebram**, em frases ("pedido pago não muda de itens"). Cada uma vira ponto de teste, e o conjunto de dados que uma regra amarra deve mudar junto, numa única operação.

Monte a árvore de decisões em aberto. A cada rodada, pergunte de uma vez todas as decisões já destravadas, numeradas, cada uma com a sua resposta recomendada, redigida de modo que "sim" aceite a recomendação. Fatos (como o código funciona, o que a API devolve) você procura; decisões (o que o produto deve fazer) você pergunta.

Termina quando você consegue prever a resposta do dono às próximas três perguntas. Poucas decisões pedem três perguntas; algumas pedem trinta.

Havendo bifurcação que se resolve olhando (duas telas possíveis, dois fluxos), faça um protótipo descartável em vez de discutir: um comando para rodar, sem testes, sem persistência, fora do código de produção. Sem decisão a tomar, sem protótipo. O resultado é a decisão; o protótipo vai fora.

Em interface de projeto que tem design system próprio, com skill dele, as regras visuais vêm dessa skill, não daqui.

## 3. Escreva o combinado

`docs/combinados/<tema>.md`, uma página:

```markdown
# <Tema> — v1
Estado: proposto | aprovado em AAAA-MM-DD | entregue em AAAA-MM-DD

## Para quem e por quê
## Termos (termo: definição de uma linha)
## Regras que nunca quebram
## O que a pessoa consegue fazer (comportamento observável, em frases)
## Como sabemos que deu certo (critérios verificáveis)
## Fora desta versão (e por quê)
## Onde testamos (os pontos de teste combinados, ver construir.md)
## Decisões difíceis de desfazer (e a alternativa recusada)
```

Regras do combinado: descreve comportamento, não implementação; não cita caminho de arquivo nem trecho de código, porque isso envelhece em dias. "Fora desta versão" é obrigatório: é ali que ideias recusadas ficam registradas para não voltarem a ser propostas.

Mudança depois de entregue: não reescreva o combinado antigo; crie `<tema>-v2.md` dizendo o que muda.

## 4. Pare

Mostre o combinado e encerre o turno. O sim vem numa mensagem seguinte do dono. Com o sim, grave a data em "Estado" e siga para `construir.md`.

Mudança de escopo durante a construção (crescer, trocar ou cortar) volta ao dono com o trecho do combinado que muda. Cortar para caber também é mudança de escopo.
