# Construir

## Antes da primeira linha

1. Releia o combinado, se houver. Confira `git status` limpo; trabalho alheio não commitado não é seu para sobrescrever.
2. **Combine os pontos de teste.** Diga em que fronteira o comportamento será testado (a função pública, a rota, a tela) e por quê. O ideal é um ponto só, o mais alto possível. Em funcionalidade com combinado, eles já estão escritos lá. Teste escrito em fronteira errada é a principal causa de suíte que quebra a cada refatoração e não pega bug.
3. Nomeie a forma do dado (tipos, tabelas, estados) antes da lógica. Um segundo booleano que precisa andar junto com o primeiro é sinal de que falta um estado nomeado.
4. Tire antes de pôr: se há código morto ou duplicado no caminho, remova num commit próprio primeiro.

## O ciclo

Uma fatia fina de ponta a ponta por vez (do ponto de entrada até o dado), não uma camada inteira por vez.

1. Escreva um teste no ponto combinado. Rode. Ele tem de falhar, e pelo motivo que você esperava. Teste que passa de primeira não provou nada.
2. Escreva só o código que faz esse teste passar. Não antecipe o próximo.
3. `./verificar`. Commit pequeno, só com os arquivos dessa fatia.

Refatoração não faz parte do ciclo; faça depois, com tudo verde, em commits separados.

**Teste bom, em duas perguntas.** Se eu quebrar o comportamento, este teste falha? Se eu reescrever o miolo sem mudar o comportamento, ele continua passando? Dois "sim" ou o teste sai. O valor esperado vem de fonte independente (o combinado, um exemplo calculado à mão), nunca do próprio código sob teste. Dublê só na fronteira do sistema (rede, relógio, pagamento); banco e fila de verdade quando o projeto oferece.

Quando o caminho de teste é caro demais para o risco (ajuste visual, script descartável), não escreva teste ruim só para cumprir: verifique na superfície real e diga isso na resposta.

## Refatoração

Fixe o comportamento antes de mexer: um teste de caracterização ou uma comparação saída-antiga contra saída-nova. Checagem de tipo e lint não fixam comportamento. Sem camada de compatibilidade: migre quem chama e apague o antigo. Se no fim o código não ficou mais fácil de ler em algum ponto, reverta.

## Antes de entregar

- `./verificar` inteiro, uma vez, depois da última edição. Saída colada na resposta.
- `python3 scripts/piso.py`.
- Verificação na superfície real quando há uma (abrir a tela, chamar a rota). Se a checagem falhar, suspeite primeiro do jeito de observar, depois do sistema.
- Revisão independente, se a regra 4 do SKILL.md se aplicar. O revisor recebe o diff e o combinado, relata em duas listas separadas (fere o combinado; fere o padrão do código) e cita a linha do combinado em cada achado da primeira. Só bloqueia o que ele conseguir mostrar rodando.
- O que você viu de errado fora do escopo vai para "notei e não toquei" na resposta, não para o diff.

## Pull request

Título `tipo(escopo): assunto`. Corpo em até 40 linhas: por quê; o que mudou; prova (antes e depois, captura de tela quando é visual); o que pode dar errado e como desfazer; se a mudança é de mão única (migração, dado apagado) diga com essas palavras.
