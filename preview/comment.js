// The links and the status of a preview environment, see preview/README.md. .github/workflows/preview-environment.yml
// runs it with actions/github-script: it writes the run's summary, and for a PR it updates the one comment it wrote
// there before.
// ENV: STATUS (building, ready, failed, cancelled, removed), PR (0 when none), APPS (the workflow's inputs: name, action, portal,
// triage, backoffice_malacky, backoffice_trnava), COMMITS (the checked out commits by directory), STARTED (the run's
// start, Unix seconds), LOG (the output of bin/preview: the limit, a needed reset, the wildcard certificate's
// warnings).
const MARKER = '<!-- preview-environment -->'
const DOMAIN = 'ops.dev.slovensko.digital'

const STATUSES = {
  building: '⏳ Building',
  ready: '✅ Ready',
  failed: '❌ Failed',
  cancelled: '⚪ Cancelled',
  removed: '🗑️ Removed'
}

// how long the run took, after the status
const DURATIONS = {
  ready: 'built in',
  failed: 'after',
  cancelled: 'after',
  removed: 'in'
}

const duration = (seconds) => (seconds < 60 ? `${seconds}s` : `${Math.floor(seconds / 60)}m ${seconds % 60}s`)

const commitLink = (repo, sha) => `[\`${sha.slice(0, 7)}\`](https://github.com/slovensko-digital/${repo}/commit/${sha})`

// the branch (or tag) and its commit, only the commit when a commit was asked for
const source = (repo, ref, sha) => {
  if (!sha) return `\`${ref}\``
  if (/^[0-9a-f]{40}$/.test(ref)) return commitLink(repo, sha)
  return `[\`${ref}\`](https://github.com/slovensko-digital/${repo}/tree/${ref.split("/").map(encodeURIComponent).join("/")}) @ ${commitLink(repo, sha)}`
}

module.exports = async ({ github, context, core }) => {
  const apps = JSON.parse(process.env.APPS || '{}')
  const commits = JSON.parse(process.env.COMMITS || '{}')
  const pr = Number(process.env.PR || 0)
  const log = process.env.LOG || ''
  const id = apps.name
  let status = process.env.STATUS
  const run = `${context.serverUrl}/${context.repo.owner}/${context.repo.repo}/actions/runs/${context.runId}`
  const url = (host) => `https://${host}.${DOMAIN}`
  // a reset, from a PR by its label, otherwise by running the workflow again
  const reset = pr ? 'add the label `preview-reset`' : 'run the workflow "Preview environment" again with the action `reset`'

  const started = Number(process.env.STARTED || 0)
  const header = [`**${STATUSES[status] || status}**`]
  if (started && DURATIONS[status]) header.push(`${DURATIONS[status]} ${duration(Math.round(Date.now() / 1000) - started)}`)
  header.push(`[log](${run})`)

  const lines = [MARKER, `### Preview environment \`${id}\``, '', header.join(' · ')]
  // bin/preview check: PREVIEW_LIMIT_REACHED and the environments there are, p<number> is a PR's
  const limit = log.match(/PREVIEW_LIMIT_REACHED(.*)/)
  // bin/preview check: the host names of the name belong to another app of kamal-proxy (staging, another environment)
  const nameTaken = log.match(/PREVIEW_NAME_TAKEN(.*)/)
  if (status === 'failed' && limit) {
    const others = limit[1].trim().split(/\s+/).filter(Boolean)
      .map((name) => (/^p\d+$/.test(name) ? `\`${name}\` (#${name.slice(1)})` : `\`${name}\` (by hand)`))
    lines.push(
      '',
      `Not started: the server runs at most ${others.length} preview environments, all of them are taken: ${others.join(', ')}.`,
      '',
      `Close a PR that doesn't need its environment anymore, or remove one started by hand (the workflow "Preview ` +
        `environment" with the action \`down\`, or \`bin/preview down <name>\`). Then [re-run this workflow](${run}) ` +
        '("Re-run all jobs") or push a commit.'
    )
  } else if (status === 'failed' && nameTaken) {
    const hosts = nameTaken[1].trim()
    lines.push(
      '',
      `Not started: kamal-proxy routes by the host name, and ${hosts ? `these are taken by other apps already: ${hosts}` : 'the name ends with the host name of another environment (`-triage`, `-mail`, `-malacky`, `-trnava`)'}. ` +
        'Run the workflow again with another name.'
    )
  } else if (status === 'failed' && log.includes('PREVIEW_RESET_NEEDED')) {
    lines.push('', `Its Backoffices changed since it was started, to change them ${reset}.`)
  }

  // nothing to link to when it did not start for the limit or the name
  if (status !== 'removed' && !(status === 'failed' && (limit || nameTaken))) {
    const rows = [
      ['Portal', id, 'ops-portal', apps.portal, 'ops-portal'],
      ['Triage', `${id}-triage`, 'ops-triage-zammad', apps.triage, 'ops-triage-zammad'],
      ['Backoffice Malacky', `${id}-malacky`, 'ops-backoffice-saas', apps.backoffice_malacky, 'ops-backoffice-saas-malacky'],
      ['Backoffice Trnava', `${id}-trnava`, 'ops-backoffice-saas', apps.backoffice_trnava, 'ops-backoffice-saas-trnava']
    ].filter(([, , , ref]) => ref)
    lines.push(
      '',
      '| | URL | Branch @ commit |',
      '|---|---|---|',
      ...rows.map(([label, host, repo, ref, dir]) => `| ${label} | ${url(host)} | ${source(repo, ref, commits[dir])} |`),
      `| Mailpit (every email) | ${url(`${id}-mail`)} | |`,
      '',
      '| Login | User | Password |',
      '|---|---|---|',
      '| Portal, Mailpit (basic auth) | `ops` | `PORTAL_PASSWORD` |',
      '| Portal | `admin@example.com`, the `ADMIN_EMAILS` | `password` |',
      '| Triage, Backoffices | `admin@example.org`, `dobrovolnik@example.org` (Triage) | `ZAMMAD_ADMIN_PASSWORD` |',
      '',
      '`PORTAL_PASSWORD` and `ZAMMAD_ADMIN_PASSWORD` are secrets of the GitHub environment `preview`.',
      '',
      `**Reset** (wipe the data, e.g. after changing a migration): ${reset}.`
    )

    // a PR's environment follows only the PR's events: new commits of Triage or a Backoffice need a run again
    if (pr) {
      lines.push(
        '',
        '<details><summary>Update it with new commits of Triage or the Backoffice</summary>',
        '',
        'A commit in their repos doesn\'t update this environment. To get the latest commits of their branches (or of ' +
          '`main`, or of a branch of the same name created since), [re-run this workflow](' + run + ') ("Re-run all ' +
          'jobs"), or:',
        '',
        '```bash',
        `gh run rerun ${context.runId} -R ${context.repo.owner}/${context.repo.repo}`,
        '```',
        '',
        'The data stays, only the changed images are built again.',
        '',
        '</details>'
      )
    }

    // a manual environment: the same run again, with another action
    if (!pr) {
      const inputs = ['portal', 'triage', 'backoffice_malacky', 'backoffice_trnava']
        .filter((name) => apps[name])
        .map((name) => ` -f ${name}=${apps[name]}`)
        .join('')
      const run = (action) => `gh workflow run preview-environment.yml -R ${context.repo.owner}/${context.repo.repo} -f name=${id} -f action=${action}`
      lines.push(
        '',
        '<details><summary>Update, reset or remove it</summary>',
        '',
        'In Actions, "Preview environment", "Run workflow" with the same name, or:',
        '',
        '```bash',
        `${run('up')}${inputs}      # update it, keeps the data`,
        `${run('reset')}${inputs}   # wipe the data, start it like a new one`,
        `${run('down')}             # remove it`,
        '```',
        '',
        '</details>'
      )
    }

    const appNames = ['portal', 'triage', ...['malacky', 'trnava'].filter((name) => apps[`backoffice_${name}`])]
    // from an ops-portal checkout, bin/preview runs them on the server over ssh (user kamal)
    const script = (command) => `bin/preview ${command}`
    lines.push(
      '',
      '<details><summary>Rails console</summary>',
      '',
      'From your ops-portal checkout, with ssh access to `kamal@dev.slovensko.digital`:',
      '',
      '```bash',
      ...appNames.map((app) => script(`console ${id} ${app}`)),
      '```',
      '',
      'The app is `portal`, `triage`, `malacky` or `trnava`.',
      '',
      '</details>',
      '',
      '<details><summary>Logs</summary>',
      '',
      'Follow them (Ctrl+C stops):',
      '',
      '```bash',
      ...appNames.map((app) => script(`logs ${id} ${app} -f --since 10m`)),
      '```',
      '',
      'Grep them:',
      '',
      '```bash',
      `${script(`logs ${id} portal --tail all`)} | grep Error`,
      `${script(`logs ${id} portal -f`)} | grep --line-buffered Error`,
      '```',
      '',
      'The app is `portal`, `triage`, `malacky` or `trnava`, the options are those of `docker compose logs`.',
      '',
      '</details>'
    )
  }

  const expiresSoon = log.match(/PREVIEW_TLS_EXPIRES_SOON (.+)/)
  if (log.includes('PREVIEW_TLS_EXPIRED')) {
    lines.push('', '> [!WARNING]', '> The wildcard certificate expired, each host name got its own Let\'s Encrypt certificate. Renew it, see "Wildcard certificate" in `preview/README.md`.')
  } else if (expiresSoon) {
    lines.push('', '> [!WARNING]', `> The wildcard certificate expires on ${expiresSoon[1]}. Renew it, see "Wildcard certificate" in \`preview/README.md\`.`)
  }
  const body = lines.join('\n')

  if (status !== 'building') await core.summary.addRaw(body.replace(MARKER, '')).write()
  if (!pr) return

  const comments = await github.paginate(github.rest.issues.listComments, { ...context.repo, issue_number: pr })
  const existing = comments.find((comment) => comment.body?.startsWith(MARKER))
  if (existing) {
    await github.rest.issues.updateComment({ ...context.repo, comment_id: existing.id, body })
  } else if (!['building', 'cancelled', 'removed'].includes(status)) {
    // GitHub emails a new comment, not an edit: the first one comes when the first run ends, with the links. A
    // cancelled run (e.g. the PR merged before its environment was built) or a removed environment of a PR that never
    // had one needs no comment
    await github.rest.issues.createComment({ ...context.repo, issue_number: pr, body })
  }
}
