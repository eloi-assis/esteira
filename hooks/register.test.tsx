import type { On, RenderSurface } from 'claude-code'
import { expect, mock, test } from 'claude-code/testing'
import type { Engine } from 'claude-code/testing'

// Nada fica abaixo do mod: cada hook daqui faz o papel do Claude Code.
// Uma chamada em `$` responde `{ value }`; um evento, com o proprio resultado.

const AGORA = Date.parse('2026-12-13T12:00:00')

function mundo(on: On, saida: string | (() => string), pathAceito = true) {
  const clock = mock.clock(on, { now: AGORA })
  mock.store(on)
  const status: (string | undefined)[] = []
  const comandos: string[] = []
  const paths: string[] = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('session.cwd', () => ({ value: '/proj' }))
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('env.get', () => ({ value: '/usr/bin:/bin' }))
  on('env.set', (_, e) => {
    paths.push(String(e.value))
    return { value: pathAceito ? {} : { deny: 'PATH e so de lancamento aqui' } }
  })
  on('process.run', () => ({ value: { exitCode: 0, stdout: typeof saida === 'string' ? saida : saida(), stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.status', (_, e) => {
    status.push(e.text)
    return { value: undefined }
  })
  on('tool.call', (_, e) => {
    if (e.tool === 'Bash') comandos.push(e.command)
    const falhou = e.tool === 'Bash' && e.command.includes('FALHA')
    return falhou
      ? { result: { stdout: '', stderr: 'falhou', interrupted: false }, isError: true }
      : { result: { stdout: '', stderr: '', interrupted: false } }
  })
  return { clock, status, comandos, paths }
}

const inicio = { cwd: '/proj', surface: 'terminal', isInteractive: true } as const

const TELAS = ['terminal', 'desktop', 'vscode', 'mobile'] as const
const BANDA = {
  hasSurvey: false,
  isCollapsed: false,
  isWorking: false,
  maxRows: 20,
  bodyColumns: 36,
  scroll: { offset: 0, bodyRows: 20 },
  view: {},
}

function montar($: Engine, surface: RenderSurface = 'mobile', hasSurvey = false) {
  return $.ui.mount({ plugin: 'esteira', surface, component: 'AbovePrompt', props: { ...BANDA, hasSurvey } })
}

type Montada = Awaited<ReturnType<typeof montar>>

// O texto da faixa como a pessoa le, ou undefined quando o plugin nao desenhou linha.
async function ler(ui: Montada) {
  const textos = await ui.findAll({ type: 'Text' })
  return textos.length ? textos.map(t => t.text).join('') : undefined
}

async function faixa($: Engine, surface: RenderSurface = 'mobile') {
  const ui = await montar($, surface)
  const texto = await ler(ui)
  await ui.unmount()
  return texto
}

test('com o PATH aceito, a guarda entra pelo PATH e nenhum comando e reescrito', async ($, on) => {
  const { clock, comandos, paths } = mundo(on, '')
  await $.session.start(inicio)
  await clock.settle()
  await $.tool.call({ tool: 'Bash', command: 'git add -A && git commit -m "x"' })

  expect(paths).toHaveLength(1)
  expect(paths[0]).toMatch(/\/shell\/bin:\/usr\/bin:\/bin$/)
  expect(comandos).toEqual(['git add -A && git commit -m "x"'])
})

test('com o PATH recusado, todo comando com git e commit ou push recebe o prefixo', async ($, on) => {
  const { clock, comandos } = mundo(on, '', false)
  await $.session.start(inicio)
  await clock.settle()
  const sem = ['ls -la', 'grep -r push src', 'git status', 'git log --oneline -3']
  const com = [
    'git add -A && git commit -m "x"',
    'cd app && git -C sub push -u origin feat',
    'git \\\n  commit -m y',
    'timeout 60 git commit -m z',
    'env GIT_AUTHOR_DATE=now git commit -m z',
    'git -c user.name="Fulano de Tal" -c user.email=f@x commit -m z',
    'git -C "meu projeto" push origin main',
    'if git push origin main; then echo ok; fi',
    'time git push origin main',
    'for r in a b; do git -C $r push origin main; done',
    '{ git commit -m z; }',
    'ls | xargs git commit -m z',
  ]
  for (const command of [...sem, ...com]) await $.tool.call({ tool: 'Bash', command })

  expect(comandos.slice(0, sem.length)).toEqual(sem)
  const resto = comandos.slice(sem.length)
  expect(resto.filter(c => c.startsWith("export PATH='"))).toHaveLength(com.length)
  expect(resto[0]).toMatch(/^export PATH='.*\/shell\/bin':"\$PATH"\ngit add -A && git commit -m "x"$/)
})

test('fora de projeto com esteira nenhuma tela ganha faixa', async ($, on) => {
  const { clock, status } = mundo(on, '')
  await $.session.start(inicio)
  await clock.settle()

  for (const tela of TELAS) expect(await faixa($, tela)).toBeUndefined()
  // a linha de status de versoes antigas e limpa, e nada mais e posto nela
  expect(status).toEqual([undefined])
})

test('a faixa junta caminho, verificar, piso e excecao proxima, igual em toda tela', async ($, on) => {
  const { clock, status } = mundo(on, 'top=/proj\npiso=limpo\ndatas=2026-12-25\ndatas=2027-02-01\n')
  await $.session.start(inicio)
  await clock.settle()
  for (const tela of TELAS) {
    expect(await faixa($, tela)).toBe('esteira · verificar não rodou · piso limpo · piso-ok vence em 12 d')
  }

  // aberta no celular, a faixa se redesenha sozinha quando o estado muda
  const ui = await montar($, 'mobile')
  await $.tool.call({ tool: 'Read', file_path: '/root/.claude/plugins/cache/eloipa-plugins/esteira/0.2.0/references/manter.md' })
  await $.tool.call({ tool: 'Bash', command: './verificar' })
  await clock.advance(3 * 60 * 1000)
  expect(await ler(ui)).toBe('esteira · manter · verificar ✓ há 3 min · piso limpo · piso-ok vence em 12 d')
  expect((await ui.find({ type: 'Text', text: 'verificar ✓' }))?.props.color).toBe('success')
  await ui.unmount()

  expect(status).toEqual([undefined])
})

test('com uma pesquisa na faixa, o plugin cede a vez', async ($, on) => {
  const { clock } = mundo(on, 'top=/proj\npiso=limpo\n')
  await $.session.start(inicio)
  await clock.settle()

  const ui = await montar($, 'mobile', true)
  expect(await ler(ui)).toBeUndefined()
  await ui.unmount()
})

test('so conta o verificar cujo codigo de saida e o do comando', async ($, on) => {
  const { clock } = mundo(on, 'top=/proj\npiso=limpo\n')
  await $.session.start(inicio)
  await clock.settle()
  for (const command of [
    './verificar | tail -5',
    './verificar 2>&1 | tail -20',
    './verificar; echo "codigo=$?"',
    './verificar > /tmp/v.log; tail /tmp/v.log',
    './verificar && git commit -am x',
    './verificar\ngit status',
    './verificar &',
    'cat ./verificar',
    'chmod +x ./verificar',
  ]) {
    await $.tool.call({ tool: 'Bash', command })
  }
  await $.tool.call({ tool: 'Bash', command: './verificar', run_in_background: true })
  await clock.advance(60 * 1000)
  expect(await faixa($)).toBe('esteira · verificar não rodou · piso limpo')

  await $.tool.call({ tool: 'Bash', command: 'cd /proj && timeout 900 ./verificar 2>&1' })
  await clock.advance(60 * 1000)
  expect(await faixa($)).toBe('esteira · verificar ✓ há 1 min · piso limpo')

  await $.tool.call({ tool: 'Bash', command: 'bash verificar > /tmp/v.log # FALHA' })
  await clock.advance(60 * 1000)
  expect(await faixa($)).toBe('esteira · verificar ✗ há 1 min · piso limpo')
})

test('achados e excecao vencida aparecem', async ($, on) => {
  const { clock } = mundo(on, 'top=/proj\npiso=2\ndatas=2026-11-01\n')
  await $.session.start(inicio)
  await clock.settle()

  const ui = await montar($, 'mobile')
  expect(await ler(ui)).toBe('esteira · verificar não rodou · piso: 2 achados · 1 piso-ok vencida')
  expect((await ui.find({ type: 'Text', text: 'piso: 2 achados' }))?.props.color).toBe('error')
  expect((await ui.find({ type: 'Text', text: 'piso-ok vencida' }))?.props.color).toBe('error')
  await ui.unmount()
})

test('piso-ok com prazo acima de 90 dias aparece', async ($, on) => {
  const { clock } = mundo(on, 'top=/proj\npiso=limpo\ndatas=2027-12-01\n')
  await $.session.start(inicio)
  await clock.settle()

  const ui = await montar($, 'mobile')
  expect(await ler(ui)).toBe('esteira · verificar não rodou · piso limpo · 1 piso-ok com prazo acima de 90 d')
  expect((await ui.find({ type: 'Text', text: 'prazo acima de 90 d' }))?.props.color).toBe('error')
  await ui.unmount()
})

// Tom de cada parte: [saida do estado.sh, verificar (undefined: nao rodou), texto da parte, cor esperada ou 'apagado']
const TONS: [string, boolean | undefined, string, string][] = [
  ['top=/proj\npiso=limpo\n', undefined, 'verificar não rodou', 'apagado'],
  ['top=/proj\npiso=limpo\n', true, 'verificar ✓', 'success'],
  ['top=/proj\npiso=limpo\n', false, 'verificar ✗', 'error'],
  ['top=/proj\npiso=limpo\n', undefined, 'piso limpo', 'success'],
  ['top=/proj\npiso=1\n', undefined, 'piso: 1 achado', 'error'],
  ['top=/proj\npiso=erro\n', undefined, 'piso não rodou', 'warning'],
  ['top=/proj\npiso=ausente\n', undefined, 'sem piso.py', 'warning'],
  ['top=/proj\npiso=limpo\ndatas=2026-12-13\n', undefined, 'piso-ok vence hoje', 'warning'],
  ['top=/proj\npiso=limpo\ndatas=2026-12-20\n', undefined, 'piso-ok vence em 7 d', 'warning'],
  ['top=/proj\npiso=limpo\ndatas=2026-12-21\n', undefined, 'piso-ok vence em 8 d', 'apagado'],
]

for (const [saida, verificou, parte, cor] of TONS) {
  test(`tom de "${parte}": ${cor}`, async ($, on) => {
    const { clock } = mundo(on, saida)
    await $.session.start(inicio)
    await clock.settle()
    if (verificou !== undefined) {
      await $.tool.call({ tool: 'Bash', command: verificou ? './verificar' : './verificar # FALHA' })
      await clock.advance(60 * 1000)
    }
    const ui = await montar($, 'mobile')
    const el = await ui.find({ type: 'Text', text: parte })
    await ui.unmount()
    expect(el).toBeDefined()
    if (cor === 'apagado') {
      expect(el?.props.color).toBeUndefined()
      expect(el?.props.dimColor).toBe(true)
    } else {
      expect(el?.props.color).toBe(cor)
    }
  })
}

const ESTADO = {
  command: 'esteira-estado',
  args: '',
  origin: { kind: 'composer' },
  presentation: { isFullscreen: false, columns: 80 },
} as const

test('/esteira-estado responde em texto, sem tela nenhuma, com o estado da hora', async ($, on) => {
  let saida = 'top=/proj\npiso=limpo\n'
  const { clock } = mundo(on, () => saida)
  await $.session.start(inicio)
  await clock.settle()
  await $.tool.call({ tool: 'Bash', command: './verificar' })
  saida = 'top=/proj\npiso=2\ndatas=2026-12-25\n'

  const r = await $.command.run(ESTADO)
  expect(r.text).toBe('verificar ✓ agora · piso: 2 achados · piso-ok vence em 12 d')
})

test('/esteira-estado fora de projeto com esteira diz isso; se a consulta quebra, avisa', async ($, on) => {
  let quebra = false
  const { clock } = mundo(on, () => {
    if (quebra) throw new Error('tempo esgotado')
    return ''
  })
  await $.session.start(inicio)
  await clock.settle()
  expect((await $.command.run(ESTADO)).text).toMatch(/não é de um projeto/)
  quebra = true
  expect((await $.command.run(ESTADO)).text).toMatch(/não consegui consultar/)
})

test('verificar logo ao entrar no projeto tambem conta', async ($, on) => {
  let saida = ''
  const { clock } = mundo(on, () => saida)
  await $.session.start(inicio)
  await clock.settle()
  saida = 'top=/proj\npiso=limpo\n'
  await $.tool.call({ tool: 'Bash', command: 'cd /proj && ./verificar' })

  expect((await $.command.run(ESTADO)).text).toBe('verificar ✓ agora · piso limpo')
})

test('nao salvo: aparece a partir de um minuto, envelhece e vira alerta aos 30', async ($, on) => {
  const { clock } = mundo(on, `top=/proj\npiso=limpo\nnao_salvo=${AGORA / 1000 - 30}\n`)
  await $.session.start(inicio)
  await clock.settle()
  expect(await faixa($)).toBe('esteira · verificar não rodou · piso limpo')
  await clock.advance(5 * 60 * 1000)
  expect(await faixa($)).toBe('esteira · verificar não rodou · piso limpo · não salvo há 5 min')
  expect((await $.command.run(ESTADO)).text).toMatch(/não salvo há 5 min$/)
  await clock.advance(25 * 60 * 1000)
  const ui = await montar($)
  expect((await ui.find({ type: 'Text', text: 'não salvo' }))?.props.color).toBe('warning')
  await ui.unmount()
})
