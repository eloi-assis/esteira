// Regra 7 da esteira: acha, numa chamada de ferramenta, as acoes sobre issues e pull requests do GitHub.
// So reconhece; quem confere a autoria e pergunta ao dono e o register.tsx. Leitura nunca entra aqui.
// Cobre gh, gh api, curl na API, git com pull/N/head, ferramentas MCP do GitHub e as do Composio.

// numero ausente: a acao existe, mas nao da para saber sobre qual item (variavel, ramo atual...).
export type Alvo = { acao: string; repo?: string; numero?: string; dir?: string }

const ACOES_GH: Record<string, RegExp> = {
  pr: /^(merge|review|comment|close|reopen|edit|checkout|co|ready|lock|unlock|update-branch|revert)$/,
  issue: /^(comment|close|reopen|edit|delete|lock|unlock|pin|unpin|transfer|develop)$/,
}
// O que pode vir antes do comando de verdade: variavel, opcao, numero e estas palavras.
const ANTES = /^(\w+=.*|-.*|\d\S*|env|timeout|time|sudo|command|nohup|exec|xargs|if|then|else|elif|do|while|until|!|\{)$/s

// Tira o texto de heredoc (mensagem de commit, arquivo escrito), salvo quando ele alimenta um shell.
function semHeredoc(c: string): string {
  return c.replace(/^(.*?)<<-?[ \t]*(['"]?)(\w+)\2(.*)\n([\s\S]*?)\n[ \t]*\3[ \t]*(?=\n|\)|$)/gm, (tudo, antes: string) =>
    /\b(ba|z|da)?sh\b[^|;&]*$/.test(antes) ? tudo : antes,
  )
}

// Separa em comandos simples, cada um em palavras, e recolhe os trechos que o shell ainda vai executar.
function separar(c: string): { comandos: string[][]; dentro: string[] } {
  const comandos: string[][] = []
  const dentro: string[] = []
  let palavras: string[] = []
  let p: string | undefined
  const fechaPalavra = () => {
    if (p !== undefined) palavras.push(p)
    p = undefined
  }
  const fecha = () => {
    fechaPalavra()
    if (palavras.length) comandos.push(palavras)
    palavras = []
  }
  for (let i = 0; i < c.length; i++) {
    const x = c[i]!
    if (x === '\\') {
      if (c[i + 1] !== '\n') p = (p ?? '') + (c[i + 1] ?? '')
      i++
    } else if (x === "'") {
      const f = c.indexOf("'", i + 1)
      const fim = f < 0 ? c.length : f
      p = (p ?? '') + c.slice(i + 1, fim)
      i = fim
    } else if (x === '"') {
      let j = i + 1
      let s = ''
      while (j < c.length && c[j] !== '"') {
        if (c[j] === '\\') j++
        s += c[j] ?? ''
        j++
      }
      if (/\$\(|`/.test(s)) dentro.push(s.replace(/^[\s\S]*?(\$\(|`)/, ''))
      p = (p ?? '') + s
      i = j
    } else if (x === '#' && p === undefined) {
      while (i + 1 < c.length && c[i + 1] !== '\n') i++
    } else if (/[;&|\n()`]/.test(x)) fecha()
    else if (/\s/.test(x)) fechaPalavra()
    else p = (p ?? '') + x
  }
  fecha()
  return { comandos, dentro }
}

// Metodo e caminho de uma chamada a API: escreve em issue ou pull request?
function naApi(caminho: string, escreve: boolean): Alvo[] {
  if (!escreve) return []
  const m = /^\/?repos\/(.+?)\/((?:issues|pulls|actions)\/.*)$/.exec(caminho)
  if (!m) return []
  const repo = /^[\w.-]+\/[\w.-]+$/.test(m[1]!) ? m[1] : undefined
  const resto = m[2]!
  if (/^actions\/runs\/[^/]+\/(approve|pending_deployments)/.test(resto)) return [{ acao: 'aprovar execução de CI', repo }]
  const item = /^(issues|pulls)\/([^/?]+)/.exec(resto)
  if (!item) return []
  // {owner}/{repo} e o repositorio da pasta; outra coisa que nao se le (variavel) fica sem numero
  const legivel = repo !== undefined || /^(\{owner\}|:owner)\/(\{repo\}|:repo)$/.test(m[1]!)
  return [{ acao: `escrever em ${item[1]}`, repo, numero: legivel && /^\d+$/.test(item[2]!) ? item[2] : undefined }]
}

function valor(args: string[], curta: string, longa: string): string | undefined {
  for (let i = 0; i < args.length; i++) {
    const a = args[i]!
    if (a === curta || a === longa) return args[i + 1]
    if (a.startsWith(`${longa}=`)) return a.slice(longa.length + 1)
    if (a.startsWith(curta) && !a.startsWith('--') && a.length > 2) return a.slice(2).replace(/^=/, '')
  }
  return undefined
}

function doGh(args: string[]): Alvo[] {
  const bruto = valor(args, '-R', '--repo')
  const nomeado = bruto?.replace(/^(https?:\/\/)?github\.com\//, '').replace(/\.git$/, '')
  const semRepo = args.filter((a, i) => a !== '-R' && a !== '--repo' && args[i - 1] !== '-R' && args[i - 1] !== '--repo')
  const palavras = semRepo.filter(a => !a.startsWith('-'))
  const [grupo, verbo] = palavras
  if (grupo === 'api') {
    const metodo = valor(semRepo, '-X', '--method')?.toUpperCase()
    const campos = semRepo.some(a => /^(-[fF]|--(raw-)?field|--input)/.test(a))
    if (palavras.includes('graphql')) {
      const texto = semRepo.join(' ')
      const muda = /\bmutation\b/.test(texto) && /(PullRequest|Issue|Comment|Review)/.test(texto.replace(/create(PullRequest|Issue)\b/g, ''))
      return muda ? [{ acao: 'alterar por GraphQL' }] : []
    }
    const caminho = palavras.find(a => /^\/?repos\//.test(a.replace(/^https:\/\/api\.github\.com/, '')))
    const escreve = metodo ? metodo !== 'GET' && metodo !== 'HEAD' : campos
    return caminho ? naApi(caminho.replace(/^https:\/\/api\.github\.com/, ''), escreve) : []
  }
  if (!grupo || !verbo || !ACOES_GH[grupo]?.test(verbo)) return []
  const acao = `gh ${grupo} ${verbo}`
  if (nomeado !== undefined && !/^[\w.-]+\/[\w.-]+$/.test(nomeado)) return [{ acao }]
  const alvos: Alvo[] = []
  for (const a of palavras.slice(2)) {
    const url = /^https:\/\/github\.com\/([\w.-]+\/[\w.-]+)\/(?:pull|issues)\/(\d+)\b\S*$/.exec(a)
    if (url) alvos.push({ acao, repo: url[1], numero: url[2] })
    else if (/^#?\d+$/.test(a)) alvos.push({ acao, repo: nomeado, numero: a.replace('#', '') })
  }
  return alvos.length ? alvos : [{ acao, repo: nomeado }]
}

export function noComando(comando: string, fundo = 0): Alvo[] {
  if (fundo > 4) return [{ acao: 'comando aninhado demais para conferir' }]
  const { comandos, dentro } = separar(semHeredoc(comando))
  const alvos = dentro.flatMap(d => noComando(d, fundo + 1))
  let dir: string | undefined
  let perdido = false // "cd $X": nao da para saber em que repositorio esta
  for (const palavras of comandos) {
    const i = palavras.findIndex(a => !ANTES.test(a))
    if (i < 0) continue
    const nome = palavras[i]!.replace(/^.*\//, '')
    const args = palavras.slice(i + 1)
    if (nome === 'cd') {
      const d = args.find(a => !a.startsWith('-'))
      if (!d || /[$~`*]/.test(d)) perdido = true
      else dir = d.startsWith('/') || !dir ? d : `${dir}/${d}`
      continue
    }
    let achados: Alvo[] = []
    if (nome === 'gh') achados = doGh(args)
    else if (nome === 'git') {
      const n = args.map(a => /(?:^|[:+/])pull\/([^/]+)\/(?:head|merge)\b/.exec(a)?.[1]).filter(a => a !== undefined)
      achados = n.map(a => ({ acao: 'baixar código de pull request', numero: /^\d+$/.test(a) ? a : undefined }))
    } else if (nome === 'curl' || nome === 'wget') {
      const metodo = valor(args, '-X', '--request')?.toUpperCase()
      const escreve = metodo ? metodo !== 'GET' && metodo !== 'HEAD' : args.some(a => /^(-d|--data|--json|--post)/.test(a))
      achados = args.flatMap(a => (/^https:\/\/api\.github\.com\//.test(a) ? naApi(a.slice('https://api.github.com'.length), escreve) : []))
    } else if (/^((ba|z|da)?sh|eval)$/.test(nome)) achados = args.filter(a => /\s/.test(a)).flatMap(a => noComando(a, fundo + 1))
    alvos.push(...achados.map(a => (a.repo ? a : perdido ? { acao: a.acao } : { ...a, dir: a.dir ?? dir })))
  }
  return alvos
}

function naFerramenta(nome: string, args: Record<string, unknown>): Alvo[] {
  const n = nome.toLowerCase()
  if (!/(pull|issue|review|comment|(^|_)pr(_|$))/.test(n) || /^(get|list|search|read|fetch|find|check|view|download|subscribe|unsubscribe)(_|$)/.test(n)) return []
  const texto = (k: string) => (typeof args[k] === 'string' || typeof args[k] === 'number' ? String(args[k]) : undefined)
  const numero = texto('pullNumber') ?? texto('pull_number') ?? texto('issue_number') ?? texto('issueNumber') ?? texto('number')
  if (numero === undefined && (/^create_/.test(n) || args.method === 'create')) return [] // item novo, do proprio dono
  if (typeof args.method === 'string' && /^(get|list|read)/.test(args.method)) return []
  const repo = `${texto('owner') ?? ''}/${texto('repo') ?? ''}`
  const inteiro = /^[\w.-]+\/[\w.-]+$/.test(repo) && numero !== undefined && /^\d+$/.test(numero)
  return [inteiro ? { acao: nome, repo, numero } : { acao: nome }]
}

// Ferramentas MCP: as do GitHub pelo nome, e as do Composio pelo tool_slug de cada item.
export function naMcp(ferramenta: string, args: Record<string, unknown>): Alvo[] {
  const m = /^mcp__(.+?)__(.+)$/.exec(ferramenta)
  if (!m) return []
  if (/github/i.test(m[1]!)) return naFerramenta(m[2]!, args)
  if (!/composio/i.test(m[1]!) || !Array.isArray(args.tools)) return []
  return args.tools.flatMap((t: { tool_slug?: unknown; arguments?: unknown }) => {
    const slug = typeof t?.tool_slug === 'string' ? t.tool_slug : ''
    if (!slug.startsWith('GITHUB_')) return []
    return naFerramenta(slug.slice('GITHUB_'.length), (t.arguments ?? {}) as Record<string, unknown>)
  })
}
