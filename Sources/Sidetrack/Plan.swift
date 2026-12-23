import Foundation

/// Which plan includes what. A feature that could be paid-only is listed in `Feature` with the lowest plan that has
/// it, and checked only through `featureAvailable`, so moving it between plans is a one-line edit.
enum Plan: Int, Comparable {
    case free, pro

    static func < (a: Plan, b: Plan) -> Bool { a.rawValue < b.rawValue }

    /// No billing yet. Your own OpenRouter key is the personal edition and has everything; a Sidetrack account
    /// token means the server meters and bills it.
    static var current: Plan {
        switch Prefs.provider {
        case .openRouter: return .pro
        case .sidetrack: return Prefs.secret(for: .sidetrack) == nil ? .free : .pro
        }
    }
}

enum Feature {
    /// Screenshot reads: naming new work, going back on its own, staying quiet when it's the same task, and
    /// spotting distractions that aren't on the list.
    case aiReads

    var plan: Plan {
        switch self {
        case .aiReads: return .pro
        }
    }
}

func featureAvailable(_ feature: Feature) -> Bool { Plan.current >= feature.plan }
