// GET /api/todoist-callback: where Todoist sends you back after "Sign in with Todoist".
// Todoist only redirects to HTTPS, so this bounces the answer to sidetrack://todoist, which the app's sign-in
// window catches. It never sees a token: the app trades the code for one itself, with PKCE (no client secret).
// The client is described by /oauth/todoist.json, Todoist's "Client ID Metadata Document".

const PASS = ["code", "state", "error"]

export function GET(request) {
  const from = new URL(request.url).searchParams
  const to = new URLSearchParams()
  for (const key of PASS) {
    const value = from.get(key)
    if (value) to.set(key, value.slice(0, 512))
  }
  return new Response(null, { status: 302, headers: { Location: `sidetrack://todoist?${to}`, "Cache-Control": "no-store" } })
}
