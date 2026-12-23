import Testing
@testable import Sidetrack

/// Addresses and titles as Claude, Slack, Notion and Superhuman reported them.
@Suite struct PageAddresses {
    private func url(_ s: String) -> String? { PageInfo.pageURL(s) }

    @Test func claudeCodeSession() {
        #expect(url("https://claude.ai/epitaxy/local_00000000-0000-4000-8000-000000000001")
                == "https://claude.ai/epitaxy/local_00000000-0000-4000-8000-000000000001")
    }
    @Test func notionDropsViewAndPeek() {
        #expect(url("https://app.notion.com/p/1234567890abcdef1234567890abcdef?v=b5eb&p=4095&pm=s")
                == "https://app.notion.com/p/1234567890abcdef1234567890abcdef")
    }
    @Test func dropsFragmentAndTrailingSlash() { #expect(url("https://app.slack.com/client/T123/C456/#top") == "https://app.slack.com/client/T123/C456") }
    @Test func appFrameIsNotAPage() {
        #expect(url("file:///Applications/Claude.app/Contents/Resources/app.asar/.vite/renderer/main_window/index.html") == nil)
        #expect(url("superhuman-app://production/browserWindow.html") == nil)
    }
    @Test func blankNewChatIsNotAPage() { #expect(url("https://claude.ai/new") == nil) }
    @Test func missing() { #expect(url("") == nil) }
}

@Suite struct PageTitles {
    private func clean(_ s: String, _ app: String) -> String { PageInfo.cleanTitle(s, appName: app) }

    @Test func claudeCode() { #expect(clean("Implement the example feature - Claude Code", "Claude") == "Implement the example feature") }
    @Test func claudeChat() { #expect(clean("Planning notes - Claude", "Claude") == "Planning notes") }
    @Test func slackDropsCount() {
        #expect(clean("example-project (Channel) - Example Studio - 7 new items - Slack", "Slack")
                == "example-project (Channel) - Example Studio")
    }
    @Test func keepsHyphenInName() { #expect(clean("Q3 roll-out plan", "Notion") == "Q3 roll-out plan") }
    @Test func bulletLeavesOneSpace() { #expect(clean("FW: here • user@example.com", "Superhuman") == "FW: here user@example.com") }
    @Test func onlyTheAppName() { #expect(clean("Slack", "Slack") == "") }
}

@Suite struct PlacesWithPages {
    private let a = Place(bundleID: "com.anthropic.claudefordesktop", appName: "Claude", title: "Website fixes",
                          page: "https://claude.ai/epitaxy/local_a")
    private let b = Place(bundleID: "com.anthropic.claudefordesktop", appName: "Claude", title: "Website fixes",
                          page: "https://claude.ai/epitaxy/local_b")

    @Test func pageTellsWindowsApart() { #expect(a.key != b.key) }
    @Test func renamedChatStaysTheSame() {
        var renamed = a
        renamed.title = "Website fixes, round two"
        #expect(renamed.key == a.key)
    }
    @Test func olderPlaceKeyUnchanged() {
        #expect(Place(bundleID: "com.apple.Pages", appName: "Pages", title: "Invoice.pages").key == "com.apple.Pages|Invoice.pages")
    }
    @Test func pageIsNeverGeneric() {
        let titled = Place(bundleID: a.bundleID, appName: "Claude", title: "Claude", page: a.page)
        #expect(!titled.isGeneric)
    }
    @Test func backToTheRightChat() {
        let mine = FocusTask(name: "Website fixes", status: .parked, places: [a])
        let other = FocusTask(name: "Sidetrack", status: .parked, places: [b])
        #expect(FocusTask.backTo(a, among: [mine, other])?.id == mine.id)
        #expect(FocusTask.backTo(b, among: [mine, other])?.id == other.id)
    }
}

/// A browser tab is known by its address, and places saved under a tab's title before keep counting.
@Suite struct BrowserTabs {
    private let chrome = "com.google.Chrome"
    private func tab(_ title: String, _ page: String? = nil) -> Place {
        Place(bundleID: chrome, appName: "Google Chrome", title: title, page: page)
    }

    @Test func sameAddressIsSamePlaceWhateverTheTitle() {
        #expect(tab("Discord | @example", "https://discord.com/channels/@me/1").key
                == tab("Discord | @example 🔊", "https://discord.com/channels/@me/1").key)
    }
    @Test func otherAddressIsAnotherPlace() {
        #expect(tab("Discord", "https://discord.com/channels/@me/1").key != tab("Discord", "https://discord.com/channels/@me/2").key)
    }
    @Test func titleSavedBeforeStillCounts() {
        #expect(tab("Round trip to Paris | Google Flights").matches(
            tab("Round trip to Paris | Google Flights", "https://www.google.com/travel/flights/search")))
    }
    @Test func addressSavedDoesNotMatchByTitle() {
        #expect(!tab("Inbox", "https://mail.google.com/mail/u/0").matches(tab("Inbox", "https://mail.google.com/mail/u/1")))
    }
    @Test func chromeIsABrowser() { #expect(PageInfo.browsers.contains(chrome)) }
}

/// In a browser, "counts for this task" and Ignore are about the site, not the browser.
@Suite struct SiteScopes {
    private func tab(_ page: String?, _ id: String = "com.google.Chrome") -> Place {
        Place(bundleID: id, appName: "Google Chrome", title: "t", page: page)
    }

    @Test func browserTabIsItsSite() { #expect(tab("https://www.youtube.com/watch").scope == "site:youtube.com") }
    @Test func subdomainsStayApart() { #expect(tab("https://docs.google.com/d/1").scope != tab("https://mail.google.com/mail/u/0").scope) }
    @Test func sameSiteInAnotherBrowser() { #expect(tab("https://github.com/a", "com.apple.Safari").scope == tab("https://github.com/b").scope) }
    @Test func newTabIsTheBrowser() { #expect(tab(nil).scope == "com.google.Chrome") }
    @Test func electronAppStaysTheApp() {
        #expect(Place(bundleID: "com.anthropic.claudefordesktop", appName: "Claude", title: "x", page: "https://claude.ai/chat/1").scope
                == "com.anthropic.claudefordesktop")
    }
    @Test func wholeSiteOwnsItsPagesOnly() {
        var task = FocusTask(name: "PR review")
        task.wholeApps = ["site:github.com"]
        #expect(task.owns(tab("https://github.com/org/repo/pull/2")))
        #expect(!task.owns(tab("https://www.youtube.com/watch")))
    }
    @Test func browserSavedWholeStillCoversEveryTab() {
        var task = FocusTask(name: "Research")
        task.wholeApps = ["com.google.Chrome"]
        #expect(task.owns(tab("https://www.youtube.com/watch")))
    }
    @Test func ignoreIsPerSite() {
        var task = FocusTask(name: "Writing")
        task.ignoredApps = ["site:spotify.com"]
        #expect(task.ignores(tab("https://open.spotify.com/x")) == false)
        #expect(task.ignores(tab("https://spotify.com/x")))
    }
    @Test func siteNames() {
        #expect(tab("https://github.com/a").scopeName == "github.com")
        #expect(tab("https://github.com/a").everyInScope == "every github.com page")
        #expect(tab(nil).everyInScope == "every Google Chrome window")
    }
}
