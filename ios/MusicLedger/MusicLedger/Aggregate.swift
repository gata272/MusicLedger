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

// MARK: - エンタメ要素の集計（Web版聴取考古学の移植）
//
// 時代区分・離脱と復帰・スキップ法医学・記念日・ランダムな1日の候補日を、
// [PlayEntry] の1回走査で導出する。再パースはしない。
// shuffle/reasonEndは旧保存データでは不明（nil）のため、該当する分析は
// 情報のある再生だけを母数にし、情報が無ければ空として画面側で案内する。

struct EraSpan: Sendable, Identifiable {
    var artist: String
    var startMon: Int
    var endMon: Int
    var months: [Int]
    var ms: Int
    var plays: Int
    var colorIndex: Int
    var id: String { "\(startMon)-\(artist)" }
}

struct ComebackArtist: Sendable, Identifiable {
    var artist: String
    var gapMonths: Int
    var lastBeforeMon: Int
    var returnedMon: Int
    var beforeMs: Int
    var afterMs: Int
    var id: String { artist }
}

struct SkipTrackRow: Sendable, Identifiable {
    var key: String
    var title: String
    var artist: String
    var plays: Int
    var skips: Int
    var rate: Double
    var avgSkipSec: Double?
    var id: String { key }
}

struct AnniversaryRow: Sendable, Identifiable {
    var key: String
    var title: String
    var artist: String
    var plays: Int
    var firstPlayed: String
    var years: Int
    var diffDays: Int   // 0=今日、+=未来、-=過去
    var id: String { key }
}

/// シャッフルのときだけ飛ばされる曲（Web版と同じ条件で抽出する）。
struct ShuffleSkipRow: Sendable, Identifiable {
    var key: String
    var title: String
    var artist: String
    var plays: Int
    var shufflePlays: Int
    var nonShufflePlays: Int
    var shuffleRate: Double
    var nonShuffleRate: Double
    var diff: Double { shuffleRate - nonShuffleRate }
    var id: String { key }
}

/// 終わり方（reason_end）の内訳1行。
struct ReasonEndRow: Sendable, Identifiable {
    var reason: String   // 生値（trackdone等）
    var label: String    // 日本語ラベル
    var count: Int
    var share: Double    // 情報のある再生全体に対する割合
    var id: String { reason }
}

struct RateBucket: Sendable, Identifiable {
    var label: String
    var plays: Int
    var skips: Int
    var rate: Double { plays > 0 ? Double(skips) / Double(plays) : 0 }
    var id: String { label }
}

private struct ShuffleAgg {
    var shufflePlays: Int = 0
    var shuffleSkips: Int = 0
    var nonShufflePlays: Int = 0
    var nonShuffleSkips: Int = 0
}

struct EntertainmentData: Sendable {
    var eras: [EraSpan] = []
    var comebacks: [ComebackArtist] = []
    var skipByRate: [SkipTrackRow] = []
    var skipIntroCut: [SkipTrackRow] = []
    var skipLoved: [SkipTrackRow] = []
    var skipShuffleOnly: [ShuffleSkipRow] = []
    var reasonEndRows: [ReasonEndRow] = []
    /// shuffle/reasonEndの情報がある再生が1件でもあるか（旧データ判定用）
    var hasShuffleData: Bool = false
    var hasReasonEndData: Bool = false
    var bandRates: [RateBucket] = []
    var weekdayRates: [RateBucket] = []
    var anniversaries: [AnniversaryRow] = []
    /// 記録のある日の ord 一覧（ランダムな1日の候補）
    var recordedDays: [Int] = []
}

enum EntertainmentBuilder {
    static func build(entries: [PlayEntry], aggregate: ListeningAggregate?) -> EntertainmentData {
        var monthArtistMs: [Int: [String: Int]] = [:]
        var monthMs: [Int: Int] = [:]
        var monthPlays: [Int: Int] = [:]
        var artistMonths: [String: [Int: Int]] = [:]
        var skipMsByKey: [String: Int] = [:]
        // 曲ごとのシャッフル時／通常の再生・スキップ数（情報のある再生だけ数える）
        var shuffleByKey: [String: ShuffleAgg] = [:]
        var reasonCounts: [String: Int] = [:]
        var bandPlays = [Int](repeating: 0, count: 4)
        var bandSkips = [Int](repeating: 0, count: 4)
        var wdPlays = [Int](repeating: 0, count: 7)
        var wdSkips = [Int](repeating: 0, count: 7)
        var daySet = Set<Int>()

        for entry in entries where !entry.ep {
            monthArtistMs[entry.mon, default: [:]][entry.artist, default: 0] += entry.ms
            monthMs[entry.mon, default: 0] += entry.ms
            monthPlays[entry.mon, default: 0] += 1
            artistMonths[entry.artist, default: [:]][entry.mon, default: 0] += entry.ms
            daySet.insert(entry.ord)
            let band = min(3, max(0, entry.hour / 6))
            bandPlays[band] += 1
            let wd = min(6, max(0, entry.wd))
            wdPlays[wd] += 1
            if entry.sk == true {
                skipMsByKey[entry.artist + "\u{1}" + entry.track, default: 0] += entry.ms
                bandSkips[band] += 1
                wdSkips[wd] += 1
            }
            if let shuffle = entry.shuffle {
                let key = entry.artist + "\u{1}" + entry.track
                var agg = shuffleByKey[key] ?? ShuffleAgg()
                if shuffle {
                    agg.shufflePlays += 1
                    if entry.sk == true { agg.shuffleSkips += 1 }
                } else {
                    agg.nonShufflePlays += 1
                    if entry.sk == true { agg.nonShuffleSkips += 1 }
                }
                shuffleByKey[key] = agg
            }
            if let reasonEnd = entry.reasonEnd, !reasonEnd.isEmpty {
                reasonCounts[reasonEnd, default: 0] += 1
            }
        }

        var data = EntertainmentData()
        data.recordedDays = daySet.sorted()
        data.eras = computeEras(monthArtistMs: monthArtistMs, monthMs: monthMs, monthPlays: monthPlays)
        data.comebacks = computeComebacks(artistMonths: artistMonths)
        let bandLabels = ["深夜（0〜5時）", "朝（6〜11時）", "昼（12〜17時）", "夜（18〜23時）"]
        data.bandRates = (0..<4).map {
            RateBucket(label: bandLabels[$0], plays: bandPlays[$0], skips: bandSkips[$0])
        }
        let wdLabels = ["日曜", "月曜", "火曜", "水曜", "木曜", "金曜", "土曜"]
        data.weekdayRates = (0..<7).map {
            RateBucket(label: wdLabels[$0], plays: wdPlays[$0], skips: wdSkips[$0])
        }
        data.hasShuffleData = !shuffleByKey.isEmpty
        data.hasReasonEndData = !reasonCounts.isEmpty
        data.reasonEndRows = reasonEndRows(reasonCounts: reasonCounts)
        if let aggregate {
            let rows = skipRows(aggregate: aggregate, skipMsByKey: skipMsByKey)
            data.skipByRate = Array(rows.sorted {
                $0.rate != $1.rate ? $0.rate > $1.rate : $0.plays > $1.plays
            }.prefix(10))
            data.skipIntroCut = Array(rows.filter {
                ($0.avgSkipSec ?? .infinity) <= 15 && $0.rate >= 0.3
            }.sorted { $0.rate > $1.rate }.prefix(10))
            data.skipLoved = Array(rows.filter { $0.rate >= 0.35 }
                .sorted { $0.plays > $1.plays }.prefix(10))
            data.skipShuffleOnly = shuffleOnlyRows(aggregate: aggregate,
                                                   shuffleByKey: shuffleByKey)
            data.anniversaries = computeAnniversaries(aggregate: aggregate)
        }
        return data
    }

    /// 月ごとに最も長く聴いたアーティストで時代を区切る。
    /// 1か月だけの時代は前後の長い方へ吸収する（Web版と同じ）。
    private static func computeEras(monthArtistMs: [Int: [String: Int]],
                                    monthMs: [Int: Int],
                                    monthPlays: [Int: Int]) -> [EraSpan] {
        let months = monthMs.keys.sorted()
        var eras: [EraSpan] = []
        for mon in months {
            guard let dominant = monthArtistMs[mon]?.max(by: { $0.value < $1.value })?.key
            else { continue }
            if var last = eras.last, last.artist == dominant, last.endMon == mon - 1 {
                last.endMon = mon
                last.months.append(mon)
                last.ms += monthMs[mon] ?? 0
                last.plays += monthPlays[mon] ?? 0
                eras[eras.count - 1] = last
            } else {
                eras.append(EraSpan(artist: dominant, startMon: mon, endMon: mon,
                                    months: [mon], ms: monthMs[mon] ?? 0,
                                    plays: monthPlays[mon] ?? 0, colorIndex: 0))
            }
        }
        var merged = true
        while merged && eras.count > 2 {
            merged = false
            for i in eras.indices where eras[i].months.count == 1 {
                let prev = i > 0 ? eras[i - 1] : nil
                let next = i + 1 < eras.count ? eras[i + 1] : nil
                let targetIndex: Int?
                if let prev, let next {
                    targetIndex = prev.months.count >= next.months.count ? i - 1 : i + 1
                } else {
                    targetIndex = prev != nil ? i - 1 : (next != nil ? i + 1 : nil)
                }
                guard let target = targetIndex else { continue }
                eras[target].months = (eras[target].months + eras[i].months).sorted()
                eras[target].startMon = eras[target].months.first ?? eras[target].startMon
                eras[target].endMon = eras[target].months.last ?? eras[target].endMon
                eras[target].ms += eras[i].ms
                eras[target].plays += eras[i].plays
                eras.remove(at: i)
                merged = true
                break
            }
        }
        // 吸収の結果、同じアーティストの時代が隣り合ったら1つにまとめる
        var coalesced: [EraSpan] = []
        for era in eras {
            if var last = coalesced.last, last.artist == era.artist {
                last.months = (last.months + era.months).sorted()
                last.startMon = last.months.first ?? last.startMon
                last.endMon = last.months.last ?? last.endMon
                last.ms += era.ms
                last.plays += era.plays
                coalesced[coalesced.count - 1] = last
            } else {
                coalesced.append(era)
            }
        }
        eras = coalesced
        var colorByArtist: [String: Int] = [:]
        for i in eras.indices {
            if let index = colorByArtist[eras[i].artist] {
                eras[i].colorIndex = index
            } else {
                eras[i].colorIndex = colorByArtist.count
                colorByArtist[eras[i].artist] = eras[i].colorIndex
            }
        }
        return eras
    }

    /// 半年以上の空白のあとに戻ってきたアーティスト（Web版と同じ条件:
    /// 空白前1時間以上、復帰後30分以上、アーティストごとに最大の空白1件）。
    private static func computeComebacks(artistMonths: [String: [Int: Int]]) -> [ComebackArtist] {
        var out: [ComebackArtist] = []
        for (artist, months) in artistMonths {
            let active = months.filter { $0.value > 0 }.keys.sorted()
            guard active.count >= 2 else { continue }
            var best: ComebackArtist? = nil
            for i in 1..<active.count {
                let gap = active[i] - active[i - 1] - 1
                guard gap >= 6 else { continue }
                var beforeMs = 0
                var afterMs = 0
                for mon in active {
                    if mon < active[i] { beforeMs += months[mon] ?? 0 }
                    else { afterMs += months[mon] ?? 0 }
                }
                guard beforeMs >= 3_600_000, afterMs >= 1_800_000 else { continue }
                if best == nil || gap > (best?.gapMonths ?? 0) {
                    best = ComebackArtist(artist: artist, gapMonths: gap,
                                          lastBeforeMon: active[i - 1],
                                          returnedMon: active[i],
                                          beforeMs: beforeMs, afterMs: afterMs)
                }
            }
            if let best { out.append(best) }
        }
        return Array(out.sorted { $0.beforeMs > $1.beforeMs }.prefix(20))
    }

    private static func skipRows(aggregate: ListeningAggregate,
                                 skipMsByKey: [String: Int]) -> [SkipTrackRow] {
        aggregate.tracks.values.filter { $0.plays >= 10 }.map { stat in
            SkipTrackRow(
                key: stat.key, title: stat.title, artist: stat.artist,
                plays: stat.plays, skips: stat.skips,
                rate: Double(stat.skips) / Double(stat.plays),
                avgSkipSec: stat.skips > 0
                    ? Double(skipMsByKey[stat.key] ?? 0) / Double(stat.skips) / 1000
                    : nil)
        }
    }

    /// シャッフルのときだけ飛ばされる曲（Web版と同じ条件:
    /// 10回以上再生、シャッフル時・通常とも5回以上、スキップ率の差30pt以上）。
    /// Web版は通常側の母数を「全再生−シャッフル再生」とするが、こちらは
    /// shuffle情報のある再生だけを母数にする（旧データ混在時に不明分を
    /// 通常扱いして率を薄めないため）。
    private static func shuffleOnlyRows(aggregate: ListeningAggregate,
                                        shuffleByKey: [String: ShuffleAgg]) -> [ShuffleSkipRow] {
        var out: [ShuffleSkipRow] = []
        for stat in aggregate.tracks.values where stat.plays >= 10 {
            guard let agg = shuffleByKey[stat.key],
                  agg.shufflePlays >= 5, agg.nonShufflePlays >= 5 else { continue }
            let shuffleRate = Double(agg.shuffleSkips) / Double(agg.shufflePlays)
            let nonShuffleRate = Double(agg.nonShuffleSkips) / Double(agg.nonShufflePlays)
            guard shuffleRate - nonShuffleRate >= 0.3 else { continue }
            out.append(ShuffleSkipRow(
                key: stat.key, title: stat.title, artist: stat.artist,
                plays: stat.plays,
                shufflePlays: agg.shufflePlays,
                nonShufflePlays: agg.nonShufflePlays,
                shuffleRate: shuffleRate,
                nonShuffleRate: nonShuffleRate))
        }
        return Array(out.sorted { $0.diff > $1.diff }.prefix(15))
    }

    /// 終わり方の内訳。割合はreason_end情報のある再生全体に対するもの。
    private static func reasonEndRows(reasonCounts: [String: Int]) -> [ReasonEndRow] {
        let total = reasonCounts.values.reduce(0, +)
        guard total > 0 else { return [] }
        return reasonCounts
            .map { reason, count in
                ReasonEndRow(reason: reason,
                             label: reasonEndLabel(reason),
                             count: count,
                             share: Double(count) / Double(total))
            }
            .sorted { $0.count > $1.count }
    }

    /// reason_endの生値を日本語にする（Web版のラベルと同じ。未知の値は生値のまま）。
    static func reasonEndLabel(_ reason: String) -> String {
        switch reason {
        case "trackdone": return "最後まで再生"
        case "fwdbtn": return "次へボタン"
        case "backbtn": return "戻るボタン"
        case "clickrow": return "別の曲を選択"
        case "playbtn": return "再生ボタン"
        case "remote": return "リモート操作"
        case "trackerror": return "再生エラー"
        case "endplay": return "再生終了"
        case "logout": return "ログアウト"
        case "unexpected_exit": return "予期しない終了"
        case "appload": return "アプリ起動"
        default: return reason
        }
    }

    /// 今日から前後7日以内に、初聴取からちょうど◯年になる曲。
    private static func computeAnniversaries(aggregate: ListeningAggregate) -> [AnniversaryRow] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let currentYear = calendar.component(.year, from: today)
        var out: [AnniversaryRow] = []
        for stat in aggregate.tracks.values {
            let parts = stat.firstPlayed.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { continue }
            let years = currentYear - parts[0]
            guard years >= 1 else { continue }
            var components = DateComponents()
            components.year = currentYear
            components.month = parts[1]
            components.day = parts[2]
            guard let thisYear = calendar.date(from: components) else { continue }
            let diff = calendar.dateComponents([.day], from: today,
                                               to: calendar.startOfDay(for: thisYear)).day ?? 99
            guard abs(diff) <= 7 else { continue }
            out.append(AnniversaryRow(key: stat.key, title: stat.title, artist: stat.artist,
                                      plays: stat.plays, firstPlayed: stat.firstPlayed,
                                      years: years, diffDays: diff))
        }
        return Array(out.sorted {
            abs($0.diffDays) != abs($1.diffDays)
                ? abs($0.diffDays) < abs($1.diffDays)
                : $0.plays > $1.plays
        }.prefix(20))
    }

    /// mon（年*12 + 月-1）を「2024年3月」にする。
    static func monthLabel(_ mon: Int) -> String {
        "\(mon / 12)年\(mon % 12 + 1)月"
    }
}
