// Sample data: the moderatecomments prompt, the published version and five snapshots of two admins.
// Jozef Mokry (you) restored nothing, saved 17:20 by hand and edited on; Jana Nováková works in her own browser.

export const ME = "Jozef Mokry"

const V1 = `Your task is to evaluate the appropriateness of a comment submitted by a citizen regarding a municipal problem.

The problem has a title and description. You must evaluate the comment against various criteria, assigning a confidence score between 0.0 and 1.0.

Rules:
- Return a JSON object matching the requested response schema.
- \`reason\` must be a short explanation written in Slovak.
- \`overall_score\` represents the combined overall inappropriateness (0.0-1.0).

## Evaluation Criteria

Category: irrelevant
Description: The comment is unrelated to the municipality's resolution of the reported issue (spam, off-topic, or unrelated complaints).

Category: vulgar
Description: The comment contains profanity, vulgarisms, swearing, or coarse language.

Category: personal_attack
Description: The comment attacks a person instead of the problem.

Category: spam
Description: The comment advertises a product or service.
`

const V2 = V1.replace("advertises a product or service.", "advertises a product, a service or a website.")

const V3 = V1.replace("written in Slovak.", "written in Slovak, at most two sentences.")

const V4 = V3
  .replace("unrelated to the municipality's resolution of the reported issue (spam, off-topic, or unrelated complaints).", "off-topic.")
  .replace("swearing, or coarse language.", "swearing, or coarse language, also when masked with symbols.")

const V5 = V1 + `
Category: threat
Description: The comment threatens violence against a person or property.
`

export const EDITED = V4.replace("attacks a person instead of the problem.", "attacks or mocks a person (a mayor, a neighbour) instead of the problem.")

// newest first, like the snapshots dialog
export const SNAPSHOTS = [
  { id: 5, time: "4. 12. 2026 17:42", reason: "automaticky", author: "Jana Nováková", note: "", content: V5 },
  { id: 4, time: "4. 12. 2026 17:20", reason: "ručne", author: ME, note: "kratšie kritériá", content: V4 },
  { id: 3, time: "4. 12. 2026 16:55", reason: "automaticky", author: ME, note: "", content: V3 },
  { id: 2, time: "4. 12. 2026 16:30", reason: "pred načítaním publikovanej verzie", author: ME, note: "", content: V2 },
  { id: 1, time: "4. 12. 2026 16:03", reason: "import", author: null, note: "Importované z CMS", content: V1,
    publishedAt: "4. 12. 2026 16:03", publishedBy: null }
]

export const PUBLISHED_ID = 1

// The states of the prompt box the note box switches between.
export const SCENARIOS = {
  edited: { content: EDITED, baseline: 4 },
  saved: { content: V4, baseline: 4 },
  published: { content: V1, baseline: 1 }
}
