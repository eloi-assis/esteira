import type { EngineInterface, Register, Timer } from 'claude-code'

// Comando que pode fazer git commit/push (timeout, env, if, alias de opcao...). Pegar a mais e inofensivo:
// o wrapper repassa direto tudo o que nao e commit/push. So vale no modo de reserva (PATH recusado).
const MEXE_GIT = /\bgit\b[\s\S]*\b(commit|push)\b/
// O comando inteiro e o verificar (com cd e timeout opcionais, argumentos e redirecionamentos), para que o
// codigo de saida da ferramenta seja o dele: pipe, ';', '&&', segundo plano ou outra linha ficam de fora.
const RODA_VERIFICAR =
  /^\s*(cd[ \t]+("[^"\n]*"|'[^'\n]*'|[^\s;&|]+)[ \t]*&&[ \t]*)?(timeout[ \t]+\S+[ \t]+)?(\.\/verificar|(ba)?sh[ \t]+(\.\/)?verificar)([ \t]+(\d?>>?&?[ \t]*[^\s;&|]+|&>>?[ \t]*[^\s;&|]+|[^\s|;&<>`$()]+))*\s*$/
// Arquivo de referencia da skill lido pelo modelo: diz em que caminho ele esta.
// (pasta de skill, plugin sincronizado ou cache do marketplace: "esteira" aparece em algum ponto do caminho)
const CAMINHO = /esteira[\s\S]*\/references\/(produto|construir|piso|manter|fontes)\.md$/

const DIA = 24 * 60 * 60 * 1000
const ESPERA = 10000

type Verificacao = { ok: boolean; at: number }
type Estado = { top: string; piso: string; datas: string[] }

// Estado da sessao. Um recarregamento do mod recomeca daqui e recalcula no session.start;
// so o resultado do ./verificar fica no $.store, entre sessoes.
let caminho: string | undefined
let estado: Estado | undefined
let pendente: Timer | undefined
let relogio: Timer | undefined
let geracao = 0
// Quando o PATH da sessao nao aceita a pasta da guarda, ela vai na frente de cada comando de git.
let prefixo: string | undefined

const aspas = (s: string) => `'${s.replace(/'/g, `'\\''`)}'`
const chave = (top: string) => `verificar:${top}`

function lerEstado(saida: string): Estado | undefined {
  let top = ''
  let piso = ''
  const datas: string[] = []
  for (const linha of saida.split('\n')) {
    const i = linha.indexOf('=')
    if (i < 0) continue
    const nome = linha.slice(0, i)
    const valor = linha.slice(i + 1).trim()
    if (nome === 'top') top = valor
    else if (nome === 'piso') piso = valor
    else if (nome === 'datas' && valor) datas.push(valor)
  }
  return top ? { top, piso, datas } : undefined
}

function idade(ms: number): string {
  const min = Math.floor(ms / 60000)
  if (min < 1) return 'agora'
  if (min < 60) return `há ${min} min`
  const h = Math.floor(min / 60)
  if (h < 24) return `há ${h} h`
  return `há ${Math.floor(h / 24)} d`
}

function textoPiso(piso: string): string {
  if (piso === 'limpo') return 'piso limpo'
  if (piso === 'erro') return 'piso não rodou'
  if (piso === 'ausente') return 'sem piso.py'
  return `piso: ${piso} achado${piso === '1' ? '' : 's'}`
}

// Dia local, como o piso.py conta.
function diaLocal(ms: number): number {
  const d = new Date(ms)
  return Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / DIA
}

function textoExcecoes(datas: string[], agora: number): string | undefined {
  const hoje = diaLocal(agora)
  const dias = datas
    .map(d => Date.parse(`${d}T00:00:00Z`) / DIA - hoje)
    .filter(n => Number.isFinite(n))
  if (!dias.length) return undefined
  const vencidas = dias.filter(n => n < 0).length
  if (vencidas) return `${vencidas} piso-ok vencida${vencidas > 1 ? 's' : ''}`
  const longas = dias.filter(n => n > 90).length // o piso recusa prazo acima de 90 dias
  if (longas) return `${longas} piso-ok com prazo acima de 90 d`
  const proxima = Math.min(...dias)
  if (proxima > 30) return undefined
  return proxima === 0 ? 'piso-ok vence hoje' : `piso-ok vence em ${proxima} d`
}

async function desenhar($: EngineInterface) {
  if (!estado) {
    $.ui.status(undefined)
    return
  }
  const agora = await $.clock.now()
  const ultima = (await $.store.get(chave(estado.top))) as Verificacao | undefined
  const partes = ['esteira']
  if (caminho) partes.push(caminho)
  partes.push(ultima ? `verificar ${ultima.ok ? '✓' : '✗'} ${idade(agora - ultima.at)}` : 'verificar não rodou')
  partes.push(textoPiso(estado.piso))
  const excecoes = textoExcecoes(estado.datas, agora)
  if (excecoes) partes.push(excecoes)
  $.ui.status(partes.join(' · '))
}

async function atualizar($: EngineInterface) {
  const minha = ++geracao
  let novo: Estado | undefined
  try {
    const cwd = await $.session.cwd()
    const r = await $.process.run(['bash', `${$.plugin.root}/shell/estado.sh`], { cwd, timeoutMs: 60000 })
    novo = r.exitCode === 0 ? lerEstado(r.stdout) : undefined
  } catch {
    novo = estado ? { ...estado, piso: 'erro' } : undefined
  }
  if (minha !== geracao) return // uma execucao mais nova ja respondeu
  estado = novo
  await desenhar($)
}

// Recalcula pouco depois da ultima mudanca, para nao rodar o piso a cada chamada de ferramenta.
function agendar($: EngineInterface) {
  pendente?.cancel()
  pendente = $.clock.after(ESPERA, () => {
    pendente = undefined
    void atualizar($)
  })
}

// Poe a pasta da guarda na frente do PATH da sessao; os comandos do modelo herdam.
async function instalarGuarda($: EngineInterface) {
  const pasta = `${$.plugin.root}/shell/bin`
  const atual = (await $.env.get('PATH')) ?? ''
  if (atual.split(':').includes(pasta)) {
    prefixo = undefined
    return
  }
  const r = await $.env.set('PATH', `${pasta}:${atual}`)
  prefixo = 'deny' in r && r.deny ? `export PATH=${aspas(pasta)}:"$PATH"\n` : undefined
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const r = await next(e)
    await instalarGuarda($)
    relogio?.cancel()
    relogio = $.clock.every(60000, () => void desenhar($))
    void atualizar($)
    return r
  })

  on('tool.call', { tool: 'Bash' }, async ($, e, next) => {
    const comando = e.command
    const guardado = prefixo && MEXE_GIT.test(comando) ? { ...e, command: `${prefixo}${comando}` } : e
    const ran = await next(guardado)

    if (RODA_VERIFICAR.test(comando) && !e.run_in_background && ran.deny === undefined && estado) {
      await $.store.set(chave(estado.top), { ok: ran.isError !== true, at: await $.clock.now() })
    }
    if (ran.isReadOnly !== true) agendar($)
    return ran
  }).catch(($, e, next) => next(e))

  on('tool.call', { tool: 'Read' }, ($, e, next) => {
    const achou = CAMINHO.exec(e.file_path)
    if (achou && achou[1] !== caminho) {
      caminho = achou[1]
      void desenhar($)
    }
    return next(e)
  })

  on('tool.call', { tool: ['Edit', 'Write'] }, async ($, e, next) => {
    const ran = await next(e)
    agendar($)
    return ran
  })
}
