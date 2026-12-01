// The comment with the links and the status of the PR's preview environment, see preview/README.md. The workflow
// .github/workflows/preview.yml runs it with actions/github-script, it updates the one comment it wrote before.
// ENV: ID (p123), STATUS (building, ready, failed, limit, removed), TRIAGE_BRANCH, BACKOFFICE_BRANCH, LOG (the output
// of preview/preview, for the wildcard certificate's warnings).
const MARKER = '<!-- preview-environment -->'
const DOMAIN = 'ops.dev.slovensko.digital'

const STATUSES = {
  building: '⏳ Building',
  ready: '✅ Ready',
  failed: '❌ Failed',
  limit: '⛔ Not started, the server has the most preview environments it can run. Close a PR with one, then push a commit or add the label `preview` again',
  removed: '🗑️ Removed, the PR was closed'
}

module.exports = async ({ github, context, onlyUpdate = false }) => {
  const { ID: id, STATUS: status, TRIAGE_BRANCH: triageBranch, BACKOFFICE_BRANCH: backofficeBranch } = process.env
  const pr = context.payload.pull_request
  const run = `${context.serverUrl}/${context.repo.owner}/${context.repo.repo}/actions/runs/${context.runId}`
  const url = (host) => `https://${host}.${DOMAIN}`
  const branch = (repo, name) =>
    name === 'main' ? `\`main\`` : `[\`${name}\`](https://github.com/slovensko-digital/${repo}/tree/${encodeURIComponent(name)})`

  const lines = [
    MARKER,
    `### Preview environment \`${id}\``,
    '',
    `**${STATUSES[status] || status}** · commit ${pr.head.sha.slice(0, 7)} · [log](${run})`,
    ''
  ]
  if (status !== 'removed') {
    lines.push(
      '| | URL | Branch |',
      '|---|---|---|',
      `| Portal | ${url(id)} | \`${pr.head.ref}\` |`,
      `| Triage | ${url(`${id}-triage`)} | ${branch('ops-triage-zammad', triageBranch)} |`,
      `| Backoffice Malacky | ${url(`${id}-malacky`)} | ${branch('ops-backoffice-saas', backofficeBranch)} |`,
      `| Mailpit (every email) | ${url(`${id}-mail`)} | |`,
      '',
      'Portal and Mailpit ask for a basic auth: user `ops`, password `PORTAL_PASSWORD` of the GitHub environment `preview`. Portal users are the seeded ones, ' +
        'e.g. `admin@example.com` / `password`. Triage and Backoffice: `admin@example.org`, the volunteer ' +
        '`dobrovolnik@example.org` in Triage, password `ZAMMAD_ADMIN_PASSWORD` of the GitHub environment `preview`.',
      '',
      'A new commit updates the environment and keeps its data. To wipe the data (e.g. after changing a migration), ' +
        'add the label `preview-reset`. Closing the PR removes the environment.'
    )
  }
  const log = process.env.LOG || ''
  const expiresSoon = log.match(/PREVIEW_TLS_EXPIRES_SOON (.+)/)
  if (log.includes('PREVIEW_TLS_EXPIRED')) {
    lines.push('', '> [!WARNING]', '> The wildcard certificate expired, each host name got its own Let\'s Encrypt certificate. Renew it, see "Wildcard certificate" in `preview/README.md`.')
  } else if (expiresSoon) {
    lines.push('', '> [!WARNING]', `> The wildcard certificate expires on ${expiresSoon[1]}. Renew it, see "Wildcard certificate" in \`preview/README.md\`.`)
  }
  const body = lines.join('\n')

  const comments = await github.paginate(github.rest.issues.listComments, { ...context.repo, issue_number: pr.number })
  const existing = comments.find((comment) => comment.body?.startsWith(MARKER))
  if (existing) {
    await github.rest.issues.updateComment({ ...context.repo, comment_id: existing.id, body })
  } else if (!onlyUpdate) {
    await github.rest.issues.createComment({ ...context.repo, issue_number: pr.number, body })
  }
}
