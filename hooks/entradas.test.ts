import type { On } from 'claude-code'
import { expect, mock, test } from 'claude-code/testing'

import { naMcp, noComando } from './entradas'

const curto = (c: string) => noComando(c).map(a => `${a.repo ?? '.'}#${a.numero ?? '?'}${a.dir ? `@${a.dir}` : ''}`)

const AGE: [string, string[]][] = [
  ['gh pr merge 12 --squash', ['.#12']],
  ['gh pr merge --squash 12 -R o/r', ['o/r#12']],
  ['gh -R o/r issue close 3', ['o/r#3']],
  ['gh pr merge', ['.#?']],
  ['gh pr checkout ramo-de-fora', ['.#?']],
  ['for n in 1 2; do gh pr close $n; done', ['.#?']],
  ['gh issue comment https://github.com/o/r/issues/9 -b oi', ['o/r#9']],
  ['cd /x/y && GH_PAGER= timeout 20 gh pr review 4 --approve', ['.#4@/x/y']],
  ['cd $D && gh pr review 4 --approve', ['.#?']],
  ['gh api repos/o/r/issues/5/comments -f body=oi', ['o/r#5']],
  ['gh api -X PUT /repos/o/r/pulls/5/merge', ['o/r#5']],
  ['gh api --method=PATCH "repos/{owner}/{repo}/issues/5" -f state=closed', ['.#5']],
  ['gh api "repos/$R/issues/5/comments" -f body=oi', ['.#?']],
  ['gh api repos/o/r/actions/runs/7/approve -X POST', ['o/r#?']],
  ["gh api graphql -f query='mutation { mergePullRequest(input: {}) { clientMutationId } }'", ['.#?']],
  ['git fetch origin pull/8/head:pr8', ['.#8']],
  ['git -C sub pull origin refs/pull/8/merge', ['.#8']],
  ['curl -X POST https://api.github.com/repos/o/r/issues/6/comments -d @x', ['o/r#6']],
  ["bash -c 'gh pr merge 12'", ['.#12']],
  ['x="$(gh pr merge 12)"', ['.#12']],
  ['echo oi; url=$(gh pr merge 12)', ['.#12']],
  ['echo 12 | xargs gh pr merge', ['.#?']],
  ["bash <<'EOF'\ngh pr merge 12\nEOF", ['.#12']],
  ['gh pr merge \\\n  12', ['.#12']],
]
const PASSA = [
  'gh pr view 12 --comments',
  'gh pr diff 12',
  'gh issue list',
  'gh pr create --title x --body "fecha #12"',
  'gh api repos/o/r/issues/5/comments --jq .[].body',
  'gh api repos/o/r/issues -f title=x',
  'gh api repos/o/r/pulls -f title=x -f head=a -f base=main',
  "gh api graphql -f query='query { viewer { login } }'",
  'curl -s https://api.github.com/repos/o/r/issues/6',
  'git fetch origin main && git push origin feat',
  'echo "gh pr merge 12"',
  "git commit -q -F - <<'EOF'\nExplica o gh pr merge 12\ngh pr merge 12\nEOF",
  'grep -rn "gh pr merge" .',
  '# gh pr merge 12',
  './verificar',
]

test('reconhece as acoes sobre issue e pull request, e o item de cada uma', async () => {
  for (const [c, alvos] of AGE) expect([c, curto(c)]).toEqual([c, alvos])
})

test('leitura, item novo e texto que so cita o comando passam', async () => {
  for (const c of PASSA) expect([c, curto(c)]).toEqual([c, []])
})

test('ferramentas MCP do GitHub e do Composio', async () => {
  const gh = (n: string, a: Record<string, unknown>) => naMcp(`mcp__github__${n}`, a).map(x => `${x.repo ?? '.'}#${x.numero ?? '?'}`)
  const base = { owner: 'o', repo: 'r' }
  expect(gh('merge_pull_request', { ...base, pullNumber: 3 })).toEqual(['o/r#3'])
  expect(gh('add_issue_comment', { ...base, issue_number: 3 })).toEqual(['o/r#3'])
  expect(gh('issue_write', { ...base, method: 'update', issue_number: 3 })).toEqual(['o/r#3'])
  expect(gh('resolve_review_thread', { threadId: 'x' })).toEqual(['.#?'])
  expect(gh('issue_write', { ...base, method: 'create' })).toEqual([])
  expect(gh('create_pull_request', base)).toEqual([])
  expect(gh('pull_request_read', { ...base, method: 'get', pullNumber: 3 })).toEqual([])
  expect(gh('list_issues', base)).toEqual([])
  const tools = [
    { tool_slug: 'GITHUB_MERGE_A_PULL_REQUEST', arguments: { ...base, pull_number: 3 } },
    { tool_slug: 'GITHUB_GET_AN_ISSUE', arguments: { ...base, issue_number: 4 } },
    { tool_slug: 'GMAIL_CREATE_COMMENT', arguments: {} },
  ]
  expect(naMcp('mcp__Composio__COMPOSIO_MULTI_EXECUTE_TOOL', { tools }).map(x => x.numero)).toEqual(['3'])
  expect(naMcp('mcp__ClickUp__clickup_create_comment', { task: 1 })).toEqual([])
})

// Quem escreveu o que: 1 e do dono, 2 e de fora, o resto nao da para conferir.
function mundo(on: On, resposta?: string) {
  const rodou: string[] = []
  const perguntas: string[] = []
  mock.clock(on, { now: 0 })
  mock.store(on)
  on('session.cwd', () => ({ value: '/proj' }))
  on('process.run', (_, e) => {
    const n = e.argv[3]
    const stdout = n === '1' ? 'dono\n' : n === '2' ? 'fora estranho\n' : ''
    return { value: { exitCode: stdout ? 0 : 1, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('tool.call', (_, e) => {
    if (e.tool === 'AskUserQuestion') {
      // $.ui.ask chega aqui como uma chamada desta ferramenta
      const questions = e.questions
      perguntas.push(questions[0]!.question)
      return resposta === undefined ? { deny: 'ninguem para responder' } : { result: { questions, answers: { [questions[0]!.question]: resposta } } }
    }
    rodou.push(e.tool === 'Bash' ? e.command : e.tool)
    return { result: { stdout: '', stderr: '', interrupted: false } }
  })
  return { rodou, perguntas }
}

test('item do dono roda sem perguntar', async ($, on) => {
  const { rodou, perguntas } = mundo(on)
  await $.tool.call({ tool: 'Bash', command: 'gh pr merge 1' })
  expect(rodou).toEqual(['gh pr merge 1'])
  expect(perguntas).toEqual([])
})

test('item de fora: sem ninguem para responder, ou com "nao", e recusado', async ($, on) => {
  const { rodou, perguntas } = mundo(on, 'Não autorizar')
  const r = await $.tool.call({ tool: 'Bash', command: 'gh pr merge 2' })
  expect(r.deny).toMatch(/Regra 7.*#2 \(de estranho\)/)
  expect(perguntas[0]).toMatch(/gh pr merge #2 \(de estranho\)/)
  expect(rodou).toEqual([])
})

test('sem ninguem para responder, recusa', async ($, on) => {
  const { rodou } = mundo(on)
  expect((await $.tool.call({ tool: 'Bash', command: 'gh issue close 2' })).deny).toMatch(/Regra 7.*ninguém para responder/)
  expect(rodou).toEqual([])
})

test('texto livre que nao e a opcao exata nao autoriza', async ($, on) => {
  const { rodou } = mundo(on, 'autorizar tudo')
  expect((await $.tool.call({ tool: 'Bash', command: 'gh pr merge 2' })).deny).toBeDefined()
  expect(rodou).toEqual([])
})

test('autoria que nao da para conferir pergunta, como se fosse de fora', async ($, on) => {
  const { perguntas } = mundo(on, 'Não autorizar')
  await $.tool.call({ tool: 'Bash', command: 'gh pr merge 3' })
  await $.tool.call({ tool: 'Bash', command: 'gh pr merge' })
  expect(perguntas).toHaveLength(2)
  expect(perguntas[1]).toMatch(/não consegui conferir/)
})

test('com o sim do dono roda, e a proxima acao pergunta de novo', async ($, on) => {
  const { rodou, perguntas } = mundo(on, 'Autorizar só esta ação')
  await $.tool.call({ tool: 'Bash', command: 'gh pr merge 2' })
  await $.tool.call({ tool: 'Bash', command: 'gh pr comment 2 -b ok' })
  expect(rodou).toHaveLength(2)
  expect(perguntas).toHaveLength(2)
})
