import Foundation

// MARK: - 考古学・制覇率共通の集計モデル
//
// 統計・考古学・制覇率は同じ履歴を1回だけ読み込む。
// 統計側のバイト走査パーサが作る [PlayEntry] を正とし、
// この集計はそこから導出する（再パースしない）。

struct TrackStat: Codable, Sendable {
    var artist: String
    var title: String
    var plays: Int = 0
    var msPlayed: Int = 0
    var skips: Int = 0
    var firstPlayed: String = ""   // yyyy-MM-dd
    var lastPlayed: String = ""

    var key: String { artist + "\u{1}" + title }
}

struct DayStat: Codable, Sendable {
    var plays: Int = 0
    var msPlayed: Int = 0
    /// その日の曲別再生数（key -> 回数）。上位表示に使う。
    var tracks: [String: Int] = [:]
}

struct ListeningAggregate: Codable, Sendable {
    var totalPlays: Int = 0
    var totalMs: Int = 0
    var firstDay: String = ""
    var lastDay: String = ""
    var tracks: [String: TrackStat] = [:]
    var days: [String: DayStat] = [:]
    var importedAt: Date = Date()
}

enum AggregateBuilder {
    /// 音楽（ポッドキャスト等を除く）だけを集計する。単純な1回走査で、
    /// 日付文字列は派生値 ord（日単位の連番）から計算し、Calendarを呼ばない。
    static func build(from entries: [PlayEntry], importedAt: Date) -> ListeningAggregate? {
        var aggregate = ListeningAggregate(importedAt: importedAt)
        var dayCache: [Int: String] = [:]
        for entry in entries where !entry.ep {
            let day: String
            if let cached = dayCache[entry.ord] {
                day = cached
            } else {
                day = dayString(ordinal: entry.ord)
                dayCache[entry.ord] = day
            }
            aggregate.totalPlays += 1
            aggregate.totalMs += entry.ms
            if aggregate.firstDay.isEmpty || day < aggregate.firstDay {
                aggregate.firstDay = day
            }
            if day > aggregate.lastDay { aggregate.lastDay = day }

            let key = entry.artist + "\u{1}" + entry.track
            var stat = aggregate.tracks[key]
                ?? TrackStat(artist: entry.artist, title: entry.track)
            stat.plays += 1
            stat.msPlayed += entry.ms
            if entry.sk == true { stat.skips += 1 }
            if stat.firstPlayed.isEmpty || day < stat.firstPlayed {
                stat.firstPlayed = day
            }
            if day > stat.lastPlayed { stat.lastPlayed = day }
            aggregate.tracks[key] = stat

            var dayStat = aggregate.days[day] ?? DayStat()
            dayStat.plays += 1
            dayStat.msPlayed += entry.ms
            dayStat.tracks[key, default: 0] += 1
            aggregate.days[day] = dayStat
        }
        return aggregate.totalPlays > 0 ? aggregate : nil
    }

    /// DayCalc.ordinal（1970-01-01からの日数）の逆変換（civil_from_days）。
    static func dayString(ordinal: Int) -> String {
        let z = ordinal + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        let year = m <= 2 ? y + 1 : y
        return String(format: "%04d-%02d-%02d", year, m, d)
    }
}
