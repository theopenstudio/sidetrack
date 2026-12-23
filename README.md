<p align="center"><img src="Resources/AppIcon.png" width="112" alt="Sidetrack icon"></p>

# Sidetrack

**Catch distractions. Get back on track.** An open-source macOS focus tracker that remembers what you were doing before you got sidetracked.

Sidetrack lives in your menu bar. It connects tasks to the apps, windows and browser tabs where you work. When you switch contexts, it helps you decide whether to continue, queue the old task, return to another task, or take a break.

## Features

- Keep track of what you're working on, how long you've spent, and where you left off.
- Switch tasks without losing your place. Resume parked tasks from Up next.
- Get configurable check-ins when you change windows or drift into distracting apps and sites.
- Open check-ins with a system-wide shortcut, type an answer, or speak it.
- Optional AI-powered check-ins using your own OpenRouter key or a compatible endpoint.
- Connect Todoist with your personal API token to view, complete and queue tasks.
- Review your activity in the dashboard, adjust site and app rules, or pause the check-ins when you need a break.

## Build from source

Requirements: macOS 15 or later and Swift 6 with the Xcode command line tools.

```sh
swift test
./scripts/build.sh             # packages a signed ZIP in build/
./scripts/build.sh --install   # installs and launches Sidetrack in /Applications
```

The build uses an Apple Development signing identity if one is available and ad-hoc signing otherwise. Ad-hoc builds may need fresh macOS permission grants. The app can use Screen Recording and optional Accessibility permissions to identify what you are working on, plus Microphone and Speech Recognition for voice answers. Follow the prompts in Settings. Build artifacts are ignored by Git.

## Privacy and optional integrations

Task history and preferences are stored locally. The debug log contains window titles. API tokens live in the macOS Keychain. Screen details and task context may be sent to your selected AI provider when AI-powered check-ins or summaries are enabled and configured. No AI request is sent without a configured provider. You can use the rules-based check-ins with AI turned off. Voice recognition uses on-device speech recognition when macOS supports it for your locale.

The default feedback action opens a GitHub issue draft for review before submitting. No debug log is attached to public issues. Optional debug logs can be sent by the user to a configured feedback endpoint. The included server code is a self-hosting example; no shared backend is bundled.

Todoist accepts a personal API token from Todoist Settings → Integrations → Developer. OAuth is optional for self-hosted builds. See [server setup](server/README.md) for the public configuration keys. Keep credentials out of the app bundle and repository.

## Open source

Sidetrack is an [Open Studio](https://github.com/theopenstudio) project. See the [feature registry](docs/features.md) for the implementation map and [changelog](CHANGELOG.md) for release notes.

MIT License. See [LICENSE](LICENSE).
