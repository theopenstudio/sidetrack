# Sidetrack

A macOS menu-bar app that tracks task context and helps users resume work after interruptions.

## Project home

- Canonical public repository: `https://github.com/theopenstudio/sidetrack`.
- All open-source projects managed by Open Studio belong under `https://github.com/theopenstudio`. Keep their code and release records there. Do not publish private development data, credentials, or unrelated repos.
- Use GitHub Issues for public project tasks and bugs; the release notes are in `CHANGELOG.md`.

## Build and test

Use macOS 15+ with Swift 6. Run `swift test` to verify package changes, `./scripts/build.sh` for an archive, and `./scripts/build.sh --install` only when explicitly installing. Keep only one discoverable installed app copy. Remove test and intermediate app bundles after use. Recheck required macOS permissions and primary flows after installing an updated binary.

Stage only files changed for the task. Push the feature branch, open a pull request, run the repository's required checks, and merge into `main` when they pass. Follow branch protection and do not force-push.

## Architecture and privacy

- `Models.swift` defines task, place and session data; `Store.swift` is the persistent source of truth for local state.
- `Watcher.swift` tracks context; `PageInfo.swift` identifies pages in browsers and supported apps.
- `CheckIn.swift`, `MenuView.swift`, `MiniBlock.swift`, `StatusBar.swift`, and `SettingsView.swift` implement the main interaction surfaces.
- `Voice.swift`, `VoiceCommands.swift`, and `Dictation.swift` implement voice answers and speech recognition.
- `AIClient.swift` handles optional AI requests, and `Todoist.swift` handles the optional task-list integration.
- `Help.swift` is the user-facing feature catalog. Keep `docs/features.md` and component specs in sync with changes.
- Keep keys and tokens in the macOS Keychain. Do not embed private service URLs or credentials. Optional self-hosted integrations use build metadata described in `server/README.md`. Public issue drafts must not attach debug logs. Be explicit about what data configured providers receive.
