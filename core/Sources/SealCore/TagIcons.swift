import Foundation

public struct TagIcon: Equatable, Sendable, Identifiable {
    /// Stored per device, so never rename an id.
    public let id: String
    public let symbol: String
    public let material: String
    public let keywords: [String]
}

/// `spec/RULES.md` section 9.
public enum TagIcons {
    public static let all: [TagIcon] = [
        icon("home", "house", "home", "home", "house", "household", "apartment", "flat"),
        icon("work", "briefcase", "work", "work", "job", "jobs", "office", "career", "business"),
        icon("meetings", "person.2", "groups", "meeting", "standup", "standups", "team", "teams", "people", "1on1"),
        icon("person", "person", "person", "me", "personal", "self", "profile", "contacts"),
        icon("family", "figure.2.and.child.holdinghands", "family_restroom", "family", "kids", "children", "parenting"),
        icon("journal", "book.closed", "book", "journal", "diary", "log", "logs"),
        icon("books", "books.vertical", "library_books", "book", "reading", "library", "literature", "novels"),
        icon("ideas", "lightbulb", "lightbulb", "idea", "brainstorm", "inspiration", "thoughts", "thinking"),
        icon("todo", "checklist", "checklist", "todo", "task", "checklist", "gtd", "chores"),
        icon("projects", "folder", "folder", "project", "folder", "areas"),
        icon("inbox", "tray", "inbox", "inbox", "capture", "unsorted", "triage"),
        icon("archive", "archivebox", "inventory_2", "archive", "archived", "old", "storage"),
        icon("notes", "note.text", "sticky_note_2", "note", "memo", "scratch", "misc"),
        icon("docs", "doc.text", "description", "doc", "document", "spec", "specs", "rfc", "adr"),
        icon("writing", "pencil", "edit", "writing", "draft", "blog", "essay", "post", "articles"),
        icon("quotes", "quote.opening", "format_quote", "quote", "sayings", "quotations"),
        icon("code", "chevron.left.forwardslash.chevron.right", "code", "code", "dev", "programming", "software",
            "engineering", "snippet"),
        icon("terminal", "terminal", "terminal", "terminal", "shell", "cli", "script", "devops", "ops"),
        icon("bug", "ladybug", "bug_report", "bug", "issue", "debugging", "incident"),
        icon("server", "server.rack", "dns", "server", "infra", "infrastructure", "backend", "homelab", "selfhost"),
        icon("cloud", "cloud", "cloud", "cloud", "sync", "aws", "hosting"),
        icon("ai", "sparkles", "auto_awesome", "ai", "llm", "gpt", "claude", "prompt", "magic"),
        icon("hardware", "cpu", "memory", "hardware", "electronics", "tech", "gadget"),
        icon("mobile", "iphone", "smartphone", "mobile", "ios", "android", "app", "phone"),
        icon("computer", "laptopcomputer", "laptop", "mac", "macos", "computer", "laptop", "desktop"),
        icon("web", "globe", "public", "web", "internet", "website", "online", "world"),
        icon("link", "link", "link", "link", "url", "resource", "reference"),
        icon("bookmark", "bookmark", "bookmark", "bookmark", "saved", "readlater", "later"),
        icon("design", "paintbrush", "brush", "design", "ui", "ux", "art", "drawing", "sketch"),
        icon("palette", "paintpalette", "palette", "color", "colour", "palette", "painting"),
        icon("photo", "photo", "photo", "photo", "photography", "image", "picture", "camera"),
        icon("music", "music.note", "music_note", "music", "song", "playlist", "guitar", "piano"),
        icon("podcast", "mic", "mic", "podcast", "audio", "voice", "interview", "recording"),
        icon("film", "film", "movie", "movie", "film", "cinema", "video", "watchlist"),
        icon("tv", "tv", "tv", "tv", "show", "series", "anime"),
        icon("games", "gamecontroller", "sports_esports", "game", "gaming", "videogame"),
        icon("puzzle", "puzzlepiece", "extension", "puzzle", "hobby", "plugin", "extension"),
        icon("travel", "airplane", "flight", "travel", "trip", "vacation", "flight", "holiday"),
        icon("map", "map", "map", "map", "place", "location", "geography", "city"),
        icon("car", "car", "directions_car", "car", "auto", "vehicle", "commute", "driving"),
        icon("bike", "bicycle", "directions_bike", "bike", "cycling", "bicycle"),
        icon("outdoors", "mountain.2", "landscape", "hiking", "mountain", "outdoors", "trek", "climbing"),
        icon("camping", "tent", "camping", "camping", "tent", "campsite"),
        icon("beach", "beach.umbrella", "beach_access", "beach", "summer", "sea"),
        icon("nature", "leaf", "eco", "nature", "garden", "gardening", "plant", "environment", "eco"),
        icon("pets", "pawprint", "pets", "pet", "dog", "cat", "animal", "puppy"),
        icon("health", "heart", "favorite", "health", "wellness", "wellbeing", "love", "relationship"),
        icon("medical", "cross.case", "medical_services", "doctor", "medicine", "meds", "hospital", "medical"),
        icon("mind", "brain", "psychology", "mind", "mental", "therapy", "psychology", "meditation"),
        icon("fitness", "figure.run", "directions_run", "fitness", "workout", "exercise", "running", "gym", "sport",
            "training"),
        icon("food", "fork.knife", "restaurant", "food", "recipe", "cooking", "meal", "restaurant", "dinner"),
        icon("coffee", "cup.and.saucer", "local_cafe", "coffee", "tea", "cafe"),
        icon("shopping", "cart", "shopping_cart", "shopping", "grocery", "groceries", "buy", "wishlist"),
        icon("gift", "gift", "redeem", "gift", "birthday", "christmas", "present"),
        icon("money", "banknote", "payments", "money", "finance", "finances", "budget", "expense", "banking"),
        icon("invest", "chart.line.uptrend.xyaxis", "trending_up", "investing", "invest", "stock", "portfolio",
            "crypto"),
        icon("stats", "chart.bar", "bar_chart", "stats", "metric", "analytics", "data", "report", "kpi"),
        icon("receipt", "receipt", "receipt_long", "receipt", "invoice", "bill", "tax", "taxes"),
        icon("calendar", "calendar", "calendar_today", "calendar", "event", "schedule", "planning", "plan"),
        icon("daily", "sun.max", "light_mode", "daily", "today", "morning", "day"),
        icon("night", "moon", "bedtime", "night", "sleep", "dream", "evening"),
        icon("time", "clock", "schedule", "time", "timeline", "history", "reminder", "deadline"),
        icon("school", "graduationcap", "school", "school", "education", "study", "university", "college",
            "course", "class", "learning"),
        icon("science", "atom", "science", "science", "physics", "chemistry", "biology", "research"),
        icon("math", "function", "function", "math", "maths", "formula", "statistics"),
        icon("language", "character.book.closed", "translate", "language", "vocabulary", "translation", "words"),
        icon("news", "newspaper", "newspaper", "news", "article", "press", "newsletter"),
        icon("mail", "envelope", "mail", "email", "mail", "inbox zero", "correspondence"),
        icon("chat", "bubble.left.and.bubble.right", "forum", "chat", "conversation", "feedback", "discussion"),
        icon("call", "phone", "call", "call", "calls", "phonecall"),
        icon("company", "building.2", "apartment", "company", "client", "customer", "org", "organization",
            "vendor"),
        icon("star", "star", "star", "favorite", "favourite", "important", "starred", "best"),
        icon("flag", "flag", "flag", "goal", "priority", "milestone", "objective", "okr"),
        icon("target", "target", "adjust", "focus", "target", "habit"),
        icon("trophy", "trophy", "emoji_events", "achievement", "win", "award", "trophy"),
        icon("release", "shippingbox", "inventory", "release", "shipping", "package", "launch", "deploy"),
        icon("lock", "lock", "lock", "private", "secret", "password", "security", "privacy"),
        icon("key", "key", "key", "key", "credential", "auth", "license"),
        icon("settings", "gearshape", "settings", "settings", "config", "configuration", "setup", "preferences"),
        icon("tools", "wrench.and.screwdriver", "build", "tools", "tool", "repair", "fix", "maintenance", "diy"),
        icon("build", "hammer", "construction", "build", "construction", "renovation", "woodworking"),
        icon("energy", "bolt", "bolt", "energy", "power", "quick", "electric", "productivity"),
        icon("warning", "exclamationmark.triangle", "warning", "urgent", "warning", "alert", "danger", "risk"),
        icon("help", "questionmark.circle", "help", "question", "faq", "help", "support"),
        icon("pin", "pin", "push_pin", "pin", "pinned", "sticky"),
        icon("tag", "tag", "label", "tag", "label", "category", "other"),
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    private static let byKeyword: [String: TagIcon] = {
        var map: [String: TagIcon] = [:]
        for icon in all { for k in icon.keywords where map[k] == nil { map[k] = icon } }
        return map
    }()

    public static func icon(id: String) -> TagIcon? { byID[id] }

    public static func defaultIcon(forPath path: String) -> TagIcon? {
        guard let last = path.split(separator: "/").last?.lowercased() else { return nil }
        let words = last.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" }).map(String.init)
        for candidate in [last] + words {
            if let icon = byKeyword[candidate] { return icon }
            if candidate.hasSuffix("s"), let icon = byKeyword[String(candidate.dropLast())] { return icon }
        }
        return nil
    }

    private static func icon(_ id: String, _ symbol: String, _ material: String, _ keywords: String...) -> TagIcon {
        TagIcon(id: id, symbol: symbol, material: material, keywords: keywords)
    }
}
