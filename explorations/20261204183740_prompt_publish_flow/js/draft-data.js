// Sample data of option E: one shared draft per prompt, saved on the server, and its history.
// Built from the same texts as the other options (data.js), so the diffs read the same.
import { ME, SNAPSHOTS, EDITED } from "./data.js"

export { ME }
export const JANA = "Jana Nováková"

const text = (id) => SNAPSHOTS.find(snapshot => snapshot.id === id).content

const THREAT = `
Category: threat
Description: The comment threatens violence against a person or property.
`

// Jana adds a category to the shared draft while Jozef has the page open.
export const JANA_CHANGE = EDITED + THREAT

// newest first. reason: what made the entry; name: given with „Uložiť verziu“; publishedAt: it went live then.
export const HISTORY = [
  { id: 5, time: "4. 12. 2026 17:20", reason: "uložená verzia", author: ME, name: "kratšie kritériá", content: text(4) },
  { id: 4, time: "4. 12. 2026 16:55", reason: "automaticky", author: ME, name: "", content: text(3) },
  { id: 3, time: "4. 12. 2026 16:30", reason: "uložená verzia", author: ME, name: "spam aj weby", content: text(2) },
  { id: 2, time: "4. 12. 2026 16:12", reason: "automaticky", author: JANA, name: "", content: text(5) },
  { id: 1, time: "4. 12. 2026 16:03", reason: "import", author: null, name: "Importované z CMS", content: text(1),
    publishedAt: "4. 12. 2026 16:03", publishedBy: null }
]

export const PUBLISHED_ID = 1

// The draft on the server as the page loads. editors: who changed it since the last publish.
export const SCENARIOS = {
  mine: { content: EDITED, by: ME, at: "17:51", editors: [JANA, ME] },
  jana: { content: JANA_CHANGE, by: JANA, at: "17:58", editors: [JANA, ME] },
  published: { content: text(1), by: ME, at: "16:03", editors: [] }
}
