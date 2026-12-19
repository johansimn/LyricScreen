import Foundation

/// Deterministic contextual matcher extracting realistic payment & notification cues from lyric text.
/// Used by both Money and Notifications styles on macOS (kept mirrored in Flutter `lyric_context.dart`).
enum LyricContext {
    enum Sentiment: Sendable {
        case debit
        case credit
    }

    enum NotifAccent: Sendable {
        case violet
        case pink
        case amber
        case emerald
        case cyan
        case coral
    }

    struct MoneyCue: Sendable {
        let counterparty: String
        let amountValue: Double   // negative = debit / expense, positive = credit / income
        let statusNoun: String    // "Paid" or "Received"
    }

    struct NotifCue: Sendable {
        let app: String
        let subtitle: String?
        let glyph: String
        let accent: NotifAccent
        let widgetSymbol: String
        let widgetCaption: String
    }

    private static let fallbackFriends = [
        "Maya Ortiz", "Jonah Reed", "Ines Park", "Theo Brandt", "Lena Vos", "Omar Haddad",
        "Priya Nair", "Sam Okafor", "Nora Lind", "Felix Moreau", "Ada Kim", "Luca Bianchi",
        "Zoe Hart", "Kai Moreno", "Ruth Adler", "Milo Grant", "Esme Quinn", "Tariq Bell",
        "Johan Simon", "Amrit Ilindra", "Ethan Carrera", "Habibi"
    ]

    private static func hashPick(_ index: Int, _ seed: UInt64, _ salt: UInt64) -> UInt64 {
        var x = seed ^ UInt64(bitPattern: Int64(index)) &* 0x9E3779B97F4A7C15 ^ salt
        x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
        x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
        return x ^ (x >> 31)
    }

    private static func containsAny(_ text: String, _ keys: [String]) -> Bool {
        for key in keys where text.contains(key) { return true }
        return false
    }

    private static func parseDollarAmount(in text: String) -> Double? {
        guard let dollar = text.firstIndex(of: "$") else { return nil }
        var rest = text[text.index(after: dollar)...]
        var numStr = ""
        while let ch = rest.first, ch.isNumber || ch == "," || ch == "." {
            if ch != "," { numStr.append(ch) }
            rest = rest.dropFirst()
        }
        guard !numStr.isEmpty, var val = Double(numStr), val > 0 else { return nil }
        if let first = rest.first, first == "k" || first == "K" { val *= 1000 }
        return min(val, 250_000)
    }

    private static func initialsAndCents(_ h: UInt64) -> Double {
        let centsChoices: [Double] = [0, 0, 0.50, 0.25, 0.75, 0.99]
        if (h % 5) < 3 { return centsChoices[Int(h % UInt64(centsChoices.count))] }
        return Double(h % 99) / 100.0
    }

    static func moneyCue(for rawText: String, lineIndex: Int, seed: UInt64) -> MoneyCue {
        let t = rawText.lowercased()
        let h = hashPick(lineIndex, seed, 0xA41B)
        let cents = initialsAndCents(h)
        let parsed = parseDollarAmount(in: rawText)

        // Luxury fashion, eyewear, watches, jewelry -> debits!
        if containsAny(t, ["louis", "lv ", " lv", "vuitton", "gucci", "prada", "balenci", "dior",
                           "chanel", "versace", "fendi", "hermes", "birkin", "chrome hearts"]) {
            let brand = t.contains("gucci") ? "Gucci"
                : t.contains("prada") ? "Prada Milano"
                : t.contains("dior") ? "Christian Dior"
                : t.contains("chanel") ? "Chanel Boutique"
                : t.contains("chrome") ? "Chrome Hearts"
                : "Louis Vuitton"
            let amt = parsed ?? (containsAny(t, ["bag", "birkin", "coat", "jacket", "watch"])
                ? Double(1450 + (h % 2400)) : Double(640 + (h % 680))) + cents
            return MoneyCue(counterparty: brand, amountValue: -amt, statusNoun: "Paid")
        }

        if containsAny(t, ["rolex", "patek", "audemars", "ap ", "cartier", "chain", "diamond",
                           "vvs", "ring", "jewelry", "jewels", "iced", "wrist"]) {
            let shop = containsAny(t, ["rolex", "patek", "audemars", "cartier"]) ? "Tourneau Timepieces" : "Ben Baller Jewels"
            let amt = parsed ?? (Double(2800 + (h % 6200)) + cents)
            return MoneyCue(counterparty: shop, amountValue: -amt, statusNoun: "Paid")
        }

        if containsAny(t, ["glasses", "shades", "frames", "sunglasses", "drip", "kicks",
                           "jordan", "sneaker", "shoes", "outfit", "designer", "fit "]) {
            let shop = containsAny(t, ["kicks", "jordan", "sneaker", "shoes"]) ? "Flight Club"
                : containsAny(t, ["glasses", "shades", "frames"]) ? "Gentle Monster"
                : "Saks Fifth Avenue"
            let amt = parsed ?? (Double(320 + (h % 780)) + cents)
            return MoneyCue(counterparty: shop, amountValue: -amt, statusNoun: "Paid")
        }

        // Cars, jets, flights, rideshare -> debits
        if containsAny(t, ["lambo", "ferrari", "porsche", "benz", "maybach", "bentley", "rolls", "bmw", "g wagon"]) {
            let amt = parsed ?? (Double(1250 + (h % 3400)) + cents)
            return MoneyCue(counterparty: "Beverly Hills Motors", amountValue: -amt, statusNoun: "Paid")
        }

        if containsAny(t, ["jet", "first class", "flight", "ticket", "airline", "airport", "fly out"]) {
            let merchant = t.contains("jet") ? "NetJets Charter" : "Delta First Class"
            let amt = parsed ?? (t.contains("jet") ? Double(4200 + (h % 4800)) : Double(580 + (h % 1100))) + cents
            return MoneyCue(counterparty: merchant, amountValue: -amt, statusNoun: "Paid")
        }

        if containsAny(t, ["uber", "lyft", "cab", "taxi", "valet", "gas", "hotel", "suite", "penthouse"]) {
            let merchant = t.contains("uber") ? "Uber Black"
                : t.contains("lyft") ? "Lyft Lux"
                : t.contains("gas") ? "Shell Station"
                : t.contains("valet") ? "VIP Valet"
                : "Four Seasons Hotel"
            let amt = parsed ?? (containsAny(t, ["hotel", "suite", "penthouse"])
                ? Double(690 + (h % 950)) : Double(28 + (h % 85))) + cents
            return MoneyCue(counterparty: merchant, amountValue: -amt, statusNoun: "Paid")
        }

        // Dining, bottles, coffee -> debits
        if containsAny(t, ["bottle", "champagne", "patron", "henny", "casamigos", "nobu", "steak",
                           "dinner", "table", "vip", "club", "bar", "drinks", "shots", "tab"]) {
            let place = t.contains("nobu") ? "Nobu Malibu"
                : containsAny(t, ["bottle", "vip", "table", "club"]) ? "1 OAK Bottle Service"
                : "Carbone NYC"
            let amt = parsed ?? (Double(160 + (h % 940)) + cents)
            return MoneyCue(counterparty: place, amountValue: -amt, statusNoun: "Paid")
        }

        if containsAny(t, ["coffee", "matcha", "latte", "espresso", "boba", "erewhon", "brunch", "lunch"]) {
            let place = t.contains("erewhon") ? "Erewhon Market" : "Blue Bottle Coffee"
            let amt = parsed ?? (Double(9 + (h % 28)) + cents)
            return MoneyCue(counterparty: place, amountValue: -amt, statusNoun: "Paid")
        }

        // Spending verbs / bills / studio / rent / taxes -> debits
        if containsAny(t, ["bought", "buy", "copped", "cop ", "spend", "spent", "paid for", "owe ",
                           "rent", "tax", "irs", "bill", "fine", "bail", "broke", "cost", "swiped", "studio", "accountant"]) {
            let merchant = containsAny(t, ["tax", "irs"]) ? "IRS E-Payment"
                : t.contains("rent") ? "Parkside Properties"
                : t.contains("studio") ? "Record Plant Studio"
                : t.contains("accountant") ? "Chen & Partners CPA"
                : "Apple Pay"
            let amt = parsed ?? (Double(85 + (h % 740)) + cents)
            return MoneyCue(counterparty: merchant, amountValue: -amt, statusNoun: "Paid")
        }

        // Explicit positive income cues -> credits
        if containsAny(t, ["royalt", "publish", "stream", "spotify", "apple music", "tour", "sold out",
                           "deposit", "check", "paid me", "Bands", "bands", "racks", "profit", "bonus",
                           "earned", "million", "cash in", "payroll", "payout", "venmo", "zelle"]) {
            let sender = containsAny(t, ["royalt", "stream", "publish", "spotify"]) ? "UMG Royalties"
                : containsAny(t, ["tour", "sold out", "payout"]) ? "Live Nation Payout"
                : "Direct Deposit"
            let amt = parsed ?? (Double(240 + (h % 1850)) + cents)
            return MoneyCue(counterparty: sender, amountValue: amt, statusNoun: "Received")
        }

        // Balanced fallback: alternate realistic friend transfers and casual card debits
        let friend = fallbackFriends[Int(h % UInt64(fallbackFriends.count))]
        let isDebitFallback = (h / 7) % 3 == 0
        let k = Double(h % 100) / 100.0
        let baseDollars = parsed ?? (k < 0.45 ? Double(12 + h % 34) : (k < 0.85 ? Double(35 + h % 95) : Double(110 + h % 180)))
        let amt = baseDollars + cents
        return MoneyCue(counterparty: isDebitFallback ? "Apple Pay · \(friend.split(separator: " ").first ?? "Card")" : friend,
                        amountValue: isDebitFallback ? -amt : amt,
                        statusNoun: isDebitFallback ? "Paid" : "Received")
    }

    static func notificationCue(for rawText: String, lineIndex: Int, seed: UInt64) -> NotifCue {
        let t = rawText.lowercased()
        let h = hashPick(lineIndex, seed, 0xC109)

        // Incoming phone / FaceTime / Girl calling cues
        if containsAny(t, ["calling", "call me", "call ", "ringing", "phone", "facetime", "voicemail", "missed",
                           "girl", "shorty", "babe", "baby", "ex ", "her ", "she "]) {
            let callerNames = ["Maya", "Sofia", "Madison", "Elena", "Chloe", "Nadia"]
            let caller = callerNames[Int(h % UInt64(callerNames.count))]
            if containsAny(t, ["facetime", "video"]) {
                return NotifCue(app: "FaceTime", subtitle: "Incoming Video · \(caller)", glyph: "video.fill",
                                accent: .emerald, widgetSymbol: "video.fill", widgetCaption: "FaceTime · \(caller)")
            }
            if containsAny(t, ["missed", "voicemail"]) {
                return NotifCue(app: "Phone", subtitle: "Missed Call · \(caller)", glyph: "phone.arrow.down.left.fill",
                                accent: .coral, widgetSymbol: "phone.badge.waveform.fill", widgetCaption: "Missed · \(caller)")
            }
            if containsAny(t, ["call", "ring", "phone"]) {
                return NotifCue(app: "Phone", subtitle: "Incoming Call · \(caller)", glyph: "phone.fill",
                                accent: .emerald, widgetSymbol: "phone.fill", widgetCaption: "\(caller) · mobile")
            }
            return NotifCue(app: "Messages", subtitle: caller, glyph: "message.fill",
                            accent: .pink, widgetSymbol: "heart.fill", widgetCaption: caller)
        }

        // Accountant / Money / Spending alert cues
        if containsAny(t, ["accountant", "cpa", "tax", "irs", "overspend", "budget",
                           "bought", "spend", "spent", "louis", "gucci", "rolex", "broke", "bank", "card", "money"]) {
            if containsAny(t, ["accountant", "cpa", "tax", "irs", "spend", "spent", "bought", "broke"]) {
                return NotifCue(app: "Accountant · David", subtitle: "Spending Alert", glyph: "exclamationmark.triangle.fill",
                                accent: .amber, widgetSymbol: "dollarsign.circle.fill", widgetCaption: "CPA Review")
            }
            return NotifCue(app: "Chase Private", subtitle: "Card Activity", glyph: "creditcard.fill",
                            accent: .cyan, widgetSymbol: "creditcard.fill", widgetCaption: "Spending Alert")
        }

        // Texts / DMs / Social
        if containsAny(t, ["text", "dm", "reply", "read", "typed", "typing", "ghost", "message", "snap"]) {
            let sender = ["Jordan", "Tessa", "Sam", "Kai"][Int(h % 4)]
            return NotifCue(app: "Messages", subtitle: "iMessage · \(sender)", glyph: "message.fill",
                            accent: .cyan, widgetSymbol: "bubble.left.and.bubble.right.fill", widgetCaption: sender)
        }

        // Flights / Travel
        if containsAny(t, ["flight", "plane", "fly", "airport", "jet", "boarding", "Gate", "passport", "tokyo", "paris", "london"]) {
            return NotifCue(app: "Delta", subtitle: "Gate B14 · Boarding", glyph: "airplane",
                            accent: .cyan, widgetSymbol: "airplane", widgetCaption: "Flight Status")
        }

        // Cars / Rides / Streets
        if containsAny(t, ["car", "drive", "whip", "porsche", "lambo", "benz", "uber", "lyft", "highway", "road", "home"]) {
            return NotifCue(app: "Uber Black", subtitle: "Driver nearby", glyph: "car.fill",
                            accent: .violet, widgetSymbol: "car.fill", widgetCaption: "2 min away")
        }

        // Music / Studio / Voice memos
        if containsAny(t, ["studio", "mic", "beat", "track", "song", "sing", "record", "music", "radio", "vibe"]) {
            return NotifCue(app: "Voice Memos", subtitle: "Studio B · Take 4", glyph: "waveform",
                            accent: .violet, widgetSymbol: "music.note", widgetCaption: "Now Playing")
        }

        // Love / Heartbreak
        if containsAny(t, ["love", "heart", "miss", "kiss", "hold", "alone", "cry", "tears"]) {
            return NotifCue(app: "Messages", subtitle: "Maya", glyph: "heart.fill",
                            accent: .pink, widgetSymbol: "heart.fill", widgetCaption: "Pinned")
        }

        // Late night / Weather / Clock
        if containsAny(t, ["night", "moon", "stars", "2am", "3am", "midnight", "late", "morning", "rain", "storm"]) {
            if containsAny(t, ["rain", "storm", "cold", "cloud", "wind"]) {
                return NotifCue(app: "Weather", subtitle: "Storm Warning", glyph: "cloud.rain.fill",
                                accent: .cyan, widgetSymbol: "cloud.moon.rain.fill", widgetCaption: "Tonight")
            }
            return NotifCue(app: "Focus", subtitle: "Do Not Disturb", glyph: "moon.stars.fill",
                            accent: .violet, widgetSymbol: "moon.stars.fill", widgetCaption: "Tonight")
        }

        // Fallback rotation of believable notifications
        let fallbacks: [NotifCue] = [
            NotifCue(app: "Messages", subtitle: "Sam", glyph: "message.fill", accent: .cyan, widgetSymbol: "message.fill", widgetCaption: "Messages"),
            NotifCue(app: "Spotify", subtitle: "On Repeat", glyph: "music.note", accent: .emerald, widgetSymbol: "music.note.list", widgetCaption: "Playing"),
            NotifCue(app: "Calendar", subtitle: "Up next", glyph: "calendar", accent: .coral, widgetSymbol: "calendar", widgetCaption: "Tonight"),
            NotifCue(app: "Night Mode", subtitle: nil, glyph: "moon.stars.fill", accent: .violet, widgetSymbol: "sparkles", widgetCaption: "For you")
        ]
        return fallbacks[Int(h % UInt64(fallbacks.count))]
    }
}
