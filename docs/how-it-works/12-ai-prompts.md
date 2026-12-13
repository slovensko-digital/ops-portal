# 12 AI prompts

The system prompts the portal sends to Gemini, how they are stored, and the
admin **prompt playground** where admins edit and publish them.

## Code map

Each prompt has one name in every layer: the prompt `generatechecks`, the class
`Ai::GenerateChecks`, the job `Issues::Draft::GenerateChecksJob`.

| Part | Code | Runs |
|---|---|---|
| Sending a prompt | `Gemini` (`app/lib/gemini.rb`, the HTTP client), `Ai::GenerateChecks`, `Ai::GenerateSuggestions`, `Ai::ModerateComments` (request, response schema, reading the answer), called by the jobs | production |
| The live prompt | `Ai::Prompt.get`, the version of the latest `Ai::PromptPublication` | production |
| Draft, versions, publishing | `Ai::Prompt`, `Ai::PromptDraft`, `Ai::PromptVersion`, `Ai::PromptPublication` (tables `ai_prompt_*`), `Admin::AiPromptsController`, `Admin::AiPrompts::{Drafts,Versions}Controller` | admin |
| Playground page | `/admin/ai_prompts/<prompt>`, views in `app/views/admin/ai_prompts/`, `Admin::AiPromptsHelper` (helpers named `ai_prompt_*`), Stimulus controllers `ai_prompt_*_controller.js` (`ai-prompt-*`) | admin |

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
the playground's order, with their label.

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
`/admin/ai_prompts/<prompt>`, the **Testovanie promptov** section of the admin.

```mermaid
flowchart LR
  A[Edit the draft<br/>saved on the server as typed,<br/>shared by all admins] --> C[History<br/>named versions, the draft before<br/>a restore, a discard or a conflict]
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

Every prompt has a read-only **Markdown** view too, its text rendered as
markdown (HTML in it shown as text) to see that it reads as intended. The page
remembers the view of each prompt in `localStorage`.
