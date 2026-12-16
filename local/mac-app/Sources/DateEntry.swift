import Foundation

/// The exam date, typed the way a student would write it: "14 Jan", "jan 14", "14/1",
/// "14.1.", "2027-01-14", "14th January 2027", "14 januari", "14 mei". English, Swedish and
/// Dutch month and weekday names, short or long, so a date the Calendar button writes in any
/// of the three (`long`) reads back. Day before month when it's all numbers ("3/1" is 3 January),
/// as in Europe. Without a year it's the next one to come: an exam is never in the past.
enum DateEntry {
    private static let months: [String: Int] = {
        var m: [String: Int] = [:]
        let en = ["january", "february", "march", "april", "may", "june", "july", "august",
                  "september", "october", "november", "december"]
        let sv = ["januari", "februari", "mars", "april", "maj", "juni", "juli", "augusti",
                  "september", "oktober", "november", "december"]
        let nl = ["januari", "februari", "maart", "april", "mei", "juni", "juli", "augustus",
                  "september", "oktober", "november", "december"]
        for list in [en, sv, nl] {
            for (i, name) in list.enumerated() { m[name] = i + 1; m[String(name.prefix(3))] = i + 1 }
        }
        m["sept"] = 9; m["mrt"] = 3
        return m
    }()

    /// "jan", "january", "janu", "januari": a month's name, or the start of one.
    private static func monthNamed(_ w: String) -> Int? {
        let w = w.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if let m = months[w] { return m }
        guard w.count >= 3 else { return nil }
        return months.first { $0.key.count > 3 && $0.key.hasPrefix(w) }?.value
    }

    /// "thursday", "thu", "torsdag", "tor", "donderdag", "do": the day of the week, which says nothing new.
    private static func weekday(_ w: String) -> Bool {
        let w = w.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let days = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
                    "måndag", "tisdag", "onsdag", "torsdag", "fredag", "lördag", "söndag",
                    "maandag", "dinsdag", "woensdag", "donderdag", "vrijdag", "zaterdag", "zondag"]
        let dutchShort = ["ma", "di", "wo", "do", "vr", "za", "zo"]          // too short to be found by their start
        return days.contains(w) || dutchShort.contains(w) || (w.count == 3 && days.contains { $0.hasPrefix(w) } && Int(w) == nil && monthNamed(w) == nil)
    }

    /// A date as the Calendar button writes it in the box: "Thursday 14 January 2027", "torsdag 14 januari 2027",
    /// "donderdag 14 januari 2027".
    static func long(_ d: Date, locale: Locale) -> String {
        let f = DateFormatter(); f.locale = locale; f.setLocalizedDateFormatFromTemplate("EEEE d MMMM yyyy")
        return f.string(from: d)
    }

    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let s = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        // the words that come with a date and mean nothing here
        let cleaned = s.replacingOccurrences(of: #"(\d)(st|nd|rd|th|e|a)\b"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: ",", with: " ")
        let words = cleaned.split(whereSeparator: { " \t".contains($0) }).map(String.init)
            .filter { !["the", "of", "den", "on", "exam", "tenta", "tentan"].contains($0) && !weekday($0) }

        var day: Int?, month: Int?, year: Int?
        // all numbers: 2027-01-14, 14/1, 14.1.2027, 14-01-27
        if words.count == 1, let w = words.first, w.range(of: #"^\d{1,4}[./-]\d{1,2}([./-]\d{0,4})?\.?$"#, options: .regularExpression) != nil {
            let n = w.split(whereSeparator: { "./-".contains($0) }).compactMap { Int($0) }
            if n.count >= 2 {
                if String(w.prefix(while: \.isNumber)).count == 4 {        // year first
                    year = n[0]; month = n[1]; day = n.count > 2 ? n[2] : nil
                } else {
                    day = n[0]; month = n[1]; year = n.count > 2 ? n[2] : nil
                }
            }
        } else {
            for w in words {
                if let m = monthNamed(w) {
                    month = m
                } else if let n = Int(w) {
                    if n > 31 { year = n } else if day == nil { day = n } else { year = n }
                } else {
                    return nil                                   // a word that isn't a date
                }
            }
        }
        guard let d = day, let m = month, (1...12).contains(m), (1...31).contains(d) else { return nil }
        if let y = year, y < 100 { year = 2000 + y }
        let today = calendar.startOfDay(for: now)
        func make(_ y: Int) -> Date? {
            var c = DateComponents(); c.year = y; c.month = m; c.day = d; c.hour = 12
            guard let date = calendar.date(from: c), calendar.component(.day, from: date) == d else { return nil }   // no 31 February
            return date
        }
        if let y = year { return make(y) }
        let thisYear = calendar.component(.year, from: now)
        if let date = make(thisYear), date >= today { return date }
        return make(thisYear + 1)
    }
}
