import type { On } from 'claude-code'
import { expect, mock, test } from 'claude-code/testing'

// Nada fica abaixo do mod: cada hook daqui faz o papel do Claude Code.
// Uma chamada em `$` responde `{ value }`; um evento, com o proprio resultado.

const AGORA = Date.parse('2026-12-13T12:00:00')

function mundo(on: On, saidaEstado: string, pathAceito = true) {
  const clock = mock.clock(on, { now: AGORA })
  mock.store(on)
  const status: (string | undefined)[] = []
  const comandos: string[] = []
  const paths: string[] = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('session.cwd', () => ({ value: '/proj' }))
  on('env.get', () => ({ value: '/usr/bin:/bin' }))
  on('env.set', (_, e) => {
    paths.push(String(e.value))
    return { value: pathAceito ? {} : { deny: 'PATH e so de lancamento aqui' } }
  })
  on('process.run', () => ({ value: { exitCode: 0, stdout: saidaEstado, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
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

test('fora de projeto com esteira a linha de status fica vazia', async ($, on) => {
  const { clock, status } = mundo(on, '')
  await $.session.start(inicio)
  await clock.settle()

  expect(status.at(-1)).toBeUndefined()
})

test('a linha de status junta caminho, verificar, piso e excecao proxima', async ($, on) => {
  const { clock, status } = mundo(on, 'top=/proj\npiso=limpo\ndatas=2026-12-25\ndatas=2027-02-01\n')
  await $.session.start(inicio)
  await clock.settle()
  expect(status.at(-1)).toBe('esteira · verificar não rodou · piso limpo · piso-ok vence em 12 d')

  await $.tool.call({ tool: 'Read', file_path: '/root/.claude/plugins/cache/eloipa-plugins/esteira/0.2.0/references/manter.md' })
  await $.tool.call({ tool: 'Bash', command: './verificar' })
  await clock.advance(3 * 60 * 1000)

  expect(status.at(-1)).toBe('esteira · manter · verificar ✓ há 3 min · piso limpo · piso-ok vence em 12 d')
})

test('so conta o verificar cujo codigo de saida e o do comando', async ($, on) => {
  const { clock, status } = mundo(on, 'top=/proj\npiso=limpo\n')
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
  expect(status.at(-1)).toBe('esteira · verificar não rodou · piso limpo')

  await $.tool.call({ tool: 'Bash', command: 'cd /proj && timeout 900 ./verificar 2>&1' })
  await clock.advance(60 * 1000)
  expect(status.at(-1)).toBe('esteira · verificar ✓ há 1 min · piso limpo')

  await $.tool.call({ tool: 'Bash', command: 'bash verificar > /tmp/v.log # FALHA' })
  await clock.advance(60 * 1000)
  expect(status.at(-1)).toBe('esteira · verificar não rodou · piso limpo'.replace('não rodou', '✗ há 1 min'))
})

test('achados e excecao vencida aparecem', async ($, on) => {
  const { clock, status } = mundo(on, 'top=/proj\npiso=2\ndatas=2026-11-01\n')
  await $.session.start(inicio)
  await clock.settle()

  expect(status.at(-1)).toBe('esteira · verificar não rodou · piso: 2 achados · 1 piso-ok vencida')
})

test('piso-ok com prazo acima de 90 dias aparece', async ($, on) => {
  const { clock, status } = mundo(on, 'top=/proj\npiso=limpo\ndatas=2027-12-01\n')
  await $.session.start(inicio)
  await clock.settle()

  expect(status.at(-1)).toBe('esteira · verificar não rodou · piso limpo · 1 piso-ok com prazo acima de 90 d')
})
