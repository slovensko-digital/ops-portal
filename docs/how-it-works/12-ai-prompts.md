# 12 AI prompts

The system prompts the portal sends to Gemini, how they are stored, and the
admin **prompt playground** where admins edit, test and publish them.

## Code map

Each prompt has one name in every layer: the prompt `generatechecks`, the class
`Ai::GenerateChecks`, the job `Issues::Draft::GenerateChecksJob`, the test cases
`Ai::PromptTestCases::GenerateChecks`, their views in
`admin/ai_prompts/test_cases/generate_checks`.

| Part | Code | Runs |
|---|---|---|
| Sending a prompt | `Gemini` (`app/lib/gemini.rb`, the HTTP client), `Ai::GenerateChecks`, `Ai::GenerateSuggestions`, `Ai::ModerateComments` (request, response schema, reading the answer), called by the jobs | production |
| The live prompt | `Ai::Prompt.get`, the version of the latest `Ai::PromptPublication` | production |
| Draft, versions, publishing | `Ai::Prompt`, `Ai::PromptDraft`, `Ai::PromptVersion`, `Ai::PromptPublication` (tables `ai_prompt_*`), `Admin::AiPromptsController`, `Admin::AiPrompts::{Drafts,Versions}Controller` | admin |
| Test cases | `Ai::PromptTestCase` and `Ai::PromptTestCases::*`, `Ai::GeminiPrice` (prices from LiteLLM's price list), `Admin::AiPrompts::TestCasesController` | admin |
| Playground page | `/admin/ai_prompts/<prompt>`, views in `app/views/admin/ai_prompts/`, `Admin::AiPromptsHelper` (helpers named `ai_prompt_*`), Stimulus controllers `ai_prompt_*_controller.js` (`ai-prompt-*`) | admin |

The classes that send the prompts know nothing of the playground: what the
playground knows of each prompt (label, test case class, checks view) is in
`Ai::Prompt::DEFINITIONS`. Production only reads the live version. The one
playground rule it applies is leaving out the disabled checks of
`generatechecks` (`Ai::GenerateChecks.without_disabled_checks`, see below).

## Prompts and versions

The portal sends three prompts to Gemini: `generatechecks` and
`generatesuggestions` (the new issue wizard,
[03](03-submission-and-triage.md)) and `moderatecomments`
([06](06-comments-likes-routing.md#comment-moderation-ai)). They are stored
in the portal. Each prompt (`ai_prompts`) has:

- one **draft** (`ai_prompt_drafts`, `Ai::PromptDraft`): the working copy,
  shared by all admins. The only text that changes in place.
- **versions** (`ai_prompt_versions`, `Ai::PromptVersion`): saved copies of the
  text, never changed. Their `kind` says how they came to be: `named` by an
  admin, a `backup` of the draft before something overwrote it (`cause`:
  `restore`, `discard` or `conflict`), `published` (the draft at its
  publication, when no version held it yet) or `imported`.
- **publications** (`ai_prompt_publications`, `Ai::PromptPublication`): a
  version made live, by whom and with what note.

The version of the latest publication is the **live** one, which
`Ai::Prompt.get` returns with `{{ CATEGORIES_TABLE }}` filled in. The jobs
send it from the next request. `Ai::Prompt::DEFINITIONS` lists the prompts in
the playground's order with their label, their test case class and whether the
checks view edits them.

Until 2026-12 the prompts were pages in the forum's AI category
(`CMS_AI_CATEGORY_ID`). The `ImportAiPromptsFromCms` migration published each
page's content as the first version (`imported`) and the draft, or the file
`db/seeds/fixtures/ai_prompt_<name>.md` where the page is missing. The pages
are still on the forum but nothing reads them. A fresh database gets the
prompts from the same files (`db/seeds/ai_prompts.rb`).

```mermaid
flowchart LR
  A[Draft<br/>shared by all admins] -->|save_as_version!| V[Versions<br/>never changed]
  A -->|replace!: restore or discard,<br/>the draft is backed up first| V
  V -->|restore| A
  A -->|publish!| P[Publication<br/>of a version]
  P --> L[Live version<br/>Ai::Prompt.get]
  L --> J[Jobs send it<br/>from the next request]
```

The draft keeps a `lock_version`, raised by every save. A save, a named version
or a publication based on an older `lock_version` is refused
(`ActiveRecord::StaleObjectError`) so nothing is overwritten unseen:

- `Ai::PromptDraft#save_typed!` saves the text an admin typed. With
  `keep_overwritten` the draft it overwrites is backed up first (`conflict`).
- `#save_as_version!` adds a `named` version of the draft.
- `#replace!` replaces the draft with a version (`restore`) or the live version
  (`discard`), backing up the draft first when it differs from the live
  version.
- `Ai::Prompt#publish!` publishes the draft: it becomes a new version unless
  the newest version holds it, and that version gets a publication. It is also
  refused when another version was published since the admin's edit started
  (`Ai::Prompt::LiveVersionChanged`). `Ai::PromptDraft#editor_ids` (the admins
  who changed the draft since the last publication) is emptied.

Going back to an older live version is restoring it, then publishing. Only the
prompt text is published: the model stays `Gemini::DEFAULT_MODEL` in code.

## Prompt playground

Admins (`ADMIN_EMAILS`, like `/admin/good_job`) edit the prompts at
`/admin/ai_prompts/<prompt>`, the **Úprava promptov** section of the admin.

```mermaid
flowchart LR
  A[Edit the draft and its checks<br/>saved on the server as typed,<br/>shared by all admins] --> B[Run the test cases<br/>with a chosen model]
  B --> A
  A --> C[History<br/>named versions, the draft before<br/>a restore, a discard or a conflict]
  C --> R[Obnoviť do konceptu:<br/>a version becomes the draft]
  R --> A
  A --> D[Publikovať: the draft against the live version,<br/>confirm, refused when the draft or<br/>the live version changed since]
  D --> E[The draft is published,<br/>becomes the live version]
  E --> F[Jobs send it from the next request]
```

The prompt box is the draft. The page saves it a second after the last
keystroke (`Admin::AiPrompts::DraftsController#update`), with the
`lock_version` of the draft it is based on. When another admin saved another
text in the draft since, the save is refused (409): the page shows who did and
lets the admin keep their edit or take the saved draft, and the draft not kept
is backed up as **prepísaná pri súbehu**. Every 10 seconds the page polls the
draft and the live version: another admin's change shows up in the box when
the admin has nothing unsaved, and a version published meanwhile becomes the
one the draft is compared with. The label above the box says when the draft
was saved, or which admin changed it last. An edit not saved yet is sent as
the page closes.

The only status is the draft against the live version: **Nepublikované zmeny**
(opens the diff) or **Rovnaký ako publikovaná verzia**. There is no automatic
history: a version is added when an admin names the draft (**Uložiť verziu**),
as a backup before the draft is replaced by a restored version or by the live
version (**Zahodiť zmeny**) or a conflict overwrites it, and at publishing.
**História** lists the 30 newest versions, shows the selected one against the
draft (what restoring it changes) or against the version before it (what
changed in it), and restores it into the draft.

**Publikovať** shows the draft's diff against the live version and names the
other admins who changed it since the last publication. It sends the id of the
live version and the `lock_version` of the draft the page showed: when another
admin published a version or changed the draft since, the publish is refused,
and the page shows the draft against the live version.

Every prompt has a read-only **Markdown** view, its text rendered as
markdown (HTML in it shown as text) to see that it reads as intended. The page
remembers the view of each prompt in `localStorage`.

### The checks view of `generatechecks`

The checks of `generatechecks` (title, info and link for the citizen, action,
rules for the model) are in its text, under `## Checks dictionary`,
separated by `---` lines. The playground edits that prompt only in its
**Kontroly** view: the intro above the heading and the list of checks, each
edited in a modal. Its **Text** view is read-only. The view writes every edit
into the text, so a check change is saved in the draft, tested, diffed and
published like any other edit of the text. A check keeps its lines in the text
unless it is edited, and the view puts the `---` line between checks, and a
blank line between the fields of a check (so markdown does not join them into
one paragraph), where it is missing. It writes the published version that way
too: one written otherwise becomes a change of the draft as the page loads, to
be published. The view lists what the wizard would not handle (a check without
a title, an action other than `back` or `confirm`, a title twice), and the
publish modal repeats it, but it does not stop publishing. A text the view
does not understand (a dictionary line it does not know, such as a rule
wrapped onto a second line without `- `, or no `## Checks dictionary`
heading) is fixed in the **Text** view: the box is editable until the view
reads the text, and **Opraviť v texte** selects the line it does not
understand. Restoring another version or discarding the changes also works.

**More Info** links a check to a published page of the CMS root category
(`/<slug>`, `Cms::Page.in_root`): the check modal searches all of them by title
or path and opens the picked one in a new tab, to see it is the right one. A
check linking a page the CMS does not have is marked, and a warning above the
page says some are.

Every check has an `Enabled: true` or `Enabled: false` line under its title:
the **Aktívna** box, the last field of its modal (ticked for a new check). The
view adds `Enabled: true` to a check without the line, like the `---` and
blank lines. A **disabled** check stays in the text, the view shows it struck
through, with a red "vypnutá" badge. `Ai::GenerateChecks.request` sends the
prompt without the disabled checks (`without_disabled_checks`, a check without
the line counts as enabled), in the wizard and in the playground's test runs
alike, so the model never returns them. Disabling is a change of the text like
any other: it takes effect when published.

### Test cases

A prompt with test cases has its own kind of them (`ai_prompt_test_cases`, one
`Ai::PromptTestCases` class per prompt, stored in `type`), sent the way
production sends it. So far only `generatechecks` has them
(`Ai::PromptTestCases::GenerateChecks`): the input is a title, a description
and an address, and a case passes when the returned check titles are exactly
the expected ones. The other prompts have no `test_case_class` in
`Ai::Prompt::DEFINITIONS`, their page says test cases are not supported yet.
The `ImportAiPromptTestCases` migration (and the seeds,
`db/seeds/fixtures/ai_prompt_test_cases.yml`) adds 24 starting cases.

A case expects checks by their title, and the titles live in the draft, so
they can change under the cases. The case form picks them with a search over
the checks of the **draft** (as the checks view reads its text, a check just
added included), never as free text: a check is added in the checks view
first. Nothing picked means the issue goes through without a check. The checks
view compares the draft with the cases as it changes: an expected title the
draft has no check for (renamed or removed, by this admin or another, or gone
after a discard or a restore), or whose check is disabled, is red on the case
and in its form (a disabled one struck through), the publish modal lists those
cases without stopping the publish, and each check shows how many cases expect
it. When an admin renames a check the cases expect, the check modal offers to
rename it in them too (ticked by default,
`Admin::AiPrompts::TestCasesController#rename_expected`). The cases are saved
right away and have no versions, so discarding the draft afterwards turns them
red. A draft the checks view cannot read marks nothing.

**Spustiť** on a case runs it against the draft in the request
(`Admin::AiPrompts::TestCasesController#run`) and shows its result; **Spustiť
všetky testy** does the same for every case. The model is picked from the
models Gemini lists (`Gemini.models`, cached for an hour), with their price,
except `Gemini::REFUSING_MODELS`: listed models that refused our request when
they were tried (no JSON mode, the Interactions API only, or no longer served
to new keys), or that Google answers with another model (`gemini-2.5-flash`).
The Gemini API has no prices, so `Ai::GeminiPrice` takes them from LiteLLM's
public price list (`model_prices_and_context_window.json` on GitHub, the
`gemini/<model>` entries: Google's Standard prices, retired models included),
cached for a day: an estimate that may lag behind Google's price list. The
list also has the day Google retires a model, the picker shows it. A model it
does not list, or a list that cannot be fetched, shows "cena neznáma". A
result shows its tokens and cost, the summary the total and an estimate per
1 000 requests. A page runs at most 3 cases at a time, the others wait, so the
playground leaves the web server's threads to the portal. Results
are not stored: a reload or a closed tab loses them. A case waits for Gemini
at most `Ai::PromptTestCase::RUN_TIMEOUT` (120 s), below the proxy's
`response_timeout` in `config/deploy.yml`.
