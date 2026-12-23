# Optional self-hosted integrations

The app needs no hosted Sidetrack service. The default feedback action opens a GitHub issue draft, and Todoist accepts a personal API token. All user and provider credentials stay on the user's Mac in the Keychain. Configure the following optional environment variables when running `scripts/build.sh` to include your own HTTPS integration URLs in the finished app plist.

- `SIDETRACK_FEEDBACK_ENDPOINT`: complete HTTPS URL for a feedback handler, such as `https://sidetrack.example.com/api/feedback`.
- `SIDETRACK_TODOIST_CLIENT_ID`: HTTPS URL of your Todoist client ID metadata document, such as `https://sidetrack.example.com/oauth/todoist.json`.
- `SIDETRACK_TODOIST_REDIRECT_URI`: HTTPS URL for your app redirect callback, such as `https://sidetrack.example.com/api/todoist-callback`.

## Feedback

`api/feedback.js` is an optional Linear-backed feedback route. Set `LINEAR_API_KEY`, `LINEAR_TEAM_ID`, `LINEAR_PROJECT_ID` and `LINEAR_LABEL_ID` as server-side environment variables. Use your own authentication and rate-limiting at the service boundary before enabling public submissions. The app does not require a feedback service. Review reports before attaching a debug log, which may contain personal window titles. GitHub issue drafts omit logs.

## Todoist OAuth

Copy `oauth/todoist.example.json` to `oauth/todoist.json`, replace the example URLs with your own HTTPS deployment and serve the metadata document. Deploy `api/todoist-callback.js` at the matching redirect URL. Configure both OAuth URLs in the build environment. PKCE uses no client secret; the HTTPS callback redirects to the app's `sidetrack://todoist` scheme. If OAuth is not configured, users can connect via a personal API token instead.
