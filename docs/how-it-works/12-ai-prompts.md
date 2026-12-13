# 12 AI prompts

The system prompts the portal sends to Gemini, how they are stored, and how a
version of a prompt goes live.

## Code map

Each prompt has one name in every layer: the prompt `generatechecks`, the class
`Ai::GenerateChecks`, the job `Issues::Draft::GenerateChecksJob`.

| Part | Code | Runs |
|---|---|---|
| Sending a prompt | `Gemini` (`app/lib/gemini.rb`, the HTTP client), `Ai::GenerateChecks`, `Ai::GenerateSuggestions`, `Ai::ModerateComments` (request, response schema, reading the answer), called by the jobs | production |
| The live prompt | `Ai::Prompt.get`, the version of the latest `Ai::PromptPublication` | production |
| Draft, versions, publishing | `Ai::Prompt`, `Ai::PromptDraft`, `Ai::PromptVersion`, `Ai::PromptPublication` (tables `ai_prompt_*`) | admin (the prompt playground, to come) |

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
send it from the next request. `Ai::Prompt::DEFINITIONS` lists the prompts.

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
