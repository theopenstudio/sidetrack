import AppKit
import SwiftUI

/// An optional, self-hosted feedback endpoint holds its own credentials.
/// Without one, open a public GitHub issue draft for the user to review.
enum Feedback {
    static let endpoint: URL? = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "SidetrackFeedbackEndpoint") as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }()

    struct Report: Encodable {
        let message: String
        let version: String
        let macOS: String
        let ai: String
        let log: String?
    }

    struct Filed: Decodable { let id: String }

    @MainActor
    static func report(_ message: String, includeLog: Bool) -> Report {
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        return Report(message: message.trimmed, version: version,
                      macOS: ProcessInfo.processInfo.operatingSystemVersionString,
                      ai: "\(Prefs.provider.label): \(Store.shared.aiHealth.text)",
                      log: includeLog ? Log.tail() : nil)
    }

    /// Files the report and returns the Linear issue id.
    static func send(_ report: Report) async throws -> String {
        guard let endpoint else { throw URLError(.unsupportedURL) }
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("sidetrack/\(report.version)", forHTTPHeaderField: "X-Sidetrack-Client")
        request.httpBody = try JSONEncoder().encode(report)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Filed.self, from: data).id
    }

    /// Open an issue draft without attaching debug logs or submitting anything.
    static func openIssue(_ report: Report) {
        let body = "\(report.message)\n\n---\nSidetrack \(report.version)\nmacOS \(report.macOS)"
        var parts = URLComponents(string: "https://github.com/theopenstudio/sidetrack/issues/new")!
        parts.queryItems = [URLQueryItem(name: "title", value: "Sidetrack feedback"), URLQueryItem(name: "body", value: body)]
        if let url = parts.url { NSWorkspace.shared.open(url) }
    }
}

/// Type a line, press ↩. Shown in place of the menu.
struct FeedbackView: View {
    @ObservedObject var store: Store
    let close: () -> Void
    @State private var text = ""
    @State private var includeLog = false
    @State private var status: Status = .writing
    @FocusState private var focused: Bool

    enum Status: Equatable { case writing, sending, sent(String), openedIssue }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                RoundButton(icon: "chevron.left", size: 24, help: "Back", action: done)
                Text("Send feedback").font(.title3.weight(.semibold))
                Spacer()
            }
            switch status {
            case .sent(let id):
                Label("Sent as \(id). Thank you.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Tint.green)
            case .openedIssue:
                Label("Opened a GitHub issue draft. Review it before posting publicly.", systemImage: "link")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .writing, .sending:
                form
            }
        }
        .onAppear {
            CheckInController.shared.keysElsewhere = true
            focused = true
        }
        .onDisappear { CheckInController.shared.keysElsewhere = false }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What's working, what's annoying, what's missing.")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField("Type here, ↩ to send", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(3...8)
                .focused($focused)
                .onSubmit(send)
                .padding(12)
                .background(Pane(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)))
            HStack {
                if Feedback.endpoint != nil {
                    Toggle("Include the debug log (has window titles)", isOn: $includeLog)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Opens a public GitHub issue draft for your review.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if status == .sending {
                    ProgressView().controlSize(.small)
                } else {
                    RoundButton(icon: "arrow.up", tint: Tint.blue, size: 32, filled: true, help: "Send (↩)", action: send)
                        .disabled(text.trimmed.isEmpty)
                        .opacity(text.trimmed.isEmpty ? 0.4 : 1)
                }
            }
        }
    }

    private func send() {
        guard !text.trimmed.isEmpty, status == .writing else { return }
        let report = Feedback.report(text, includeLog: Feedback.endpoint != nil && includeLog)
        guard Feedback.endpoint != nil else {
            Feedback.openIssue(report)
            status = .openedIssue
            return
        }
        status = .sending
        Task {
            do {
                let id = try await Feedback.send(report)
                Log.write("feedback filed as \(id)")
                status = .sent(id)
            } catch {
                Log.write("feedback endpoint failed: \(error.localizedDescription), opening issue draft")
                Feedback.openIssue(report)
                status = .openedIssue
            }
        }
    }

    private func done() {
        CheckInController.shared.keysElsewhere = false
        close()
    }
}
