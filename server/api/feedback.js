// POST /api/feedback from the Sidetrack app → a Linear issue in the Sidetrack project, labeled Feedback.
// The Linear key lives in the LINEAR_API_KEY env var on Vercel, never in the app.

const TEAM_ID = process.env.LINEAR_TEAM_ID
const PROJECT_ID = process.env.LINEAR_PROJECT_ID
const LABEL_ID = process.env.LINEAR_LABEL_ID

const MAX_BODY = 64_000
const MAX_MESSAGE = 5_000
const MAX_LOG = 32_000

const json = (status, body) => Response.json(body, { status })

export async function POST(request) {
  // Not a secret (it ships in the app), just keeps stray traffic out.
  if (!(request.headers.get("x-sidetrack-client") ?? "").startsWith("sidetrack/")) return json(403, { error: "forbidden" })
  if (!process.env.LINEAR_API_KEY || !TEAM_ID || !PROJECT_ID || !LABEL_ID) return json(503, { error: "not configured" })

  const raw = await request.text()
  if (raw.length > MAX_BODY) return json(413, { error: "too large" })
  let report
  try {
    report = JSON.parse(raw)
  } catch {
    return json(400, { error: "bad json" })
  }
  const message = String(report.message ?? "").trim().slice(0, MAX_MESSAGE)
  if (!message) return json(400, { error: "empty" })

  const firstLine = message.split("\n")[0]
  const title = `Feedback: ${firstLine.length > 80 ? firstLine.slice(0, 79) + "…" : firstLine}`
  const meta = [
    `Sidetrack ${clean(report.version)}`,
    `macOS ${clean(report.macOS)}`,
    `AI ${clean(report.ai)}`,
  ].join(" · ")
  let description = `${message}\n\n---\n${meta}`
  if (report.log) {
    const log = String(report.log).slice(-MAX_LOG).replaceAll("```", "'''")
    description += `\n\n+++ Debug log (sent by the user)\n\n\`\`\`\n${log}\n\`\`\`\n\n+++`
  }

  const response = await fetch("https://api.linear.app/graphql", {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: process.env.LINEAR_API_KEY },
    body: JSON.stringify({
      query: `mutation($input: IssueCreateInput!) { issueCreate(input: $input) { success issue { identifier } } }`,
      variables: { input: { teamId: TEAM_ID, projectId: PROJECT_ID, labelIds: [LABEL_ID], title, description } },
    }),
  })
  const result = await response.json().catch(() => null)
  const issue = result?.data?.issueCreate?.issue
  if (!response.ok || !issue) {
    console.error("linear issueCreate failed", response.status, JSON.stringify(result?.errors ?? null))
    return json(502, { error: "linear failed" })
  }
  return json(200, { id: issue.identifier })
}

function clean(value) {
  return String(value ?? "?").replace(/\s+/g, " ").slice(0, 120)
}
