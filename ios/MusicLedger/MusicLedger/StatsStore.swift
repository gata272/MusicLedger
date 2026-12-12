import Foundation

/// 読み込んだ再生履歴の保持・保存・追加読み込みを担当する。
/// データはアプリ内のDocumentsにJSONで保存され、次回起動時もそのまま見られる（Web版との違い）。
@MainActor
final class StatsStore: ObservableObject {
    @Published var entries: [PlayEntry] = []   // 時系列順（古い→新しい）
    @Published var isBusy = false
    @Published var statusText: String = ""
    @Published var progressText: String = ""
    /// 考古学・制覇率が使う集計。entriesから導出し、読み込みは1回だけ。
    @Published var aggregate: ListeningAggregate? = nil
    @Published var importedAt: Date? = UserDefaults.standard.object(forKey: "musicLedger.importedAt") as? Date
    private var didLoadSaved = false

    var dataMin: Date? { entries.first?.date }
    var dataMax: Date? { entries.last?.date }

    private var saveURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("music-ledger-data.json")
    }

    func loadSaved() {
        guard !didLoadSaved else { return }
        didLoadSaved = true
        let url = saveURL
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        isBusy = true
        statusText = "保存済みデータを読み込み中…"
        Task.detached(priority: .userInitiated) {
            let decoded = Self.loadEntriesFromDisk(url: url)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.entries = decoded
                self.rebuildAggregate()
                self.isBusy = false
                self.progressText = ""
                self.statusText = decoded.isEmpty ? "" : "保存済みデータを読み込みました（\(Fmt.num(decoded.count)) 件）"
            }
        }
    }

    /// 保存済みデータの読み出し。保存形式はJSON Lines（1行=1件）。
    /// 旧形式（PlayEntry配列のJSON）が残っていたら読み替えて移行する。
    /// ※旧実装は [PlayEntry] 全体をJSONDecoderで復元しており、起動のたびに
    ///   重い処理が走って初回画面がなかなか出なかったため、行単位の軽量パースに変更した。
    nonisolated private static func loadEntriesFromDisk(url: URL) -> [PlayEntry] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") {
            if let data = text.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([PlayEntry].self, from: data) {
                // v1.0形式の保存データには派生値がないので計算し直す
                var fixed: [PlayEntry] = []
                fixed.reserveCapacity(decoded.count)
                for var e in decoded { e.refreshDerived(); fixed.append(e) }
                return fixed
            }
            return []
        }
        var out: [PlayEntry] = []
        out.reserveCapacity(160000)
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if let e = parseLine(line) { out.append(e) }
        }
        return out
    }

    /// 1行のJSONオブジェクトから必要な項目だけを取り出す（文字列スキャンのみで軽量）
    nonisolated private static func parseLine(_ line: Substring) -> PlayEntry? {
        guard let t = jsonInt(line, key: "t"),
              let ms = jsonInt(line, key: "ms"),
              let track = jsonString(line, key: "track"),
              let artist = jsonString(line, key: "artist"),
              let album = jsonString(line, key: "album"),
              let key = jsonString(line, key: "key") else { return nil }
        // sh/reは任意項目。旧保存データには無いので、その場合はnil（不明）のまま
        let shuffle: Bool? = line.range(of: "\"sh\":true") != nil ? true
            : (line.range(of: "\"sh\":false") != nil ? false : nil)
        return PlayEntry(t: t, ms: Int(ms), track: track, artist: artist,
                         album: album, key: key,
                         ep: line.range(of: "\"ep\":true") != nil,
                         sk: line.range(of: "\"sk\":true") != nil ? true : nil,
                         shuffle: shuffle,
                         reasonEnd: jsonString(line, key: "re"))
    }

    nonisolated private static func jsonInt(_ line: Substring, key: String) -> Int64? {
        guard let r = line.range(of: "\"\(key)\":") else { return nil }
        var v: Int64 = 0
        var any = false
        var i = r.upperBound
        while i < line.endIndex {
            let c = line[i]
            if c >= "0" && c <= "9" {
                v = v * 10 + Int64(c.unicodeScalars.first!.value - 48)
                any = true
                i = line.index(after: i)
            } else { break }
        }
        return any ? v : nil
    }

    /// 文字列値の取り出し。\uXXXX はデコードせず残す（JSONEncoderはデフォルトで
    /// 非ASCIIをエスケープしないため、保存データに \u 形式は現れない）
    nonisolated private static func jsonString(_ line: Substring, key: String) -> String? {
        guard let r = line.range(of: "\"\(key)\":\"") else { return nil }
        var out = ""
        var i = r.upperBound
        while i < line.endIndex {
            let c = line[i]
            if c == "\\" {
                let j = line.index(after: i)
                if j >= line.endIndex { break }
                let e = line[j]
                switch e {
                case "n": out.append("\n")
                case "t": out.append("\t")
                case "r": out.append("\r")
                case "/": out.append("/")
                case "\\": out.append("\\")
                case "\"": out.append("\"")
                default: out.append(e)
                }
                i = line.index(after: j)
            } else if c == "\"" {
                return out
            } else {
                out.append(c)
                i = line.index(after: i)
            }
        }
        return nil
    }

    /// ZIP／JSONを取り込む。既存データとは重複を除いてマージされるので、
    /// 新しいZIPをそのまま読み直しても二重に数えられない。
    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty, !isBusy else { return }
        isBusy = true
        statusText = "読み込み中…"
        progressText = "開始しています…"
        let reporter: @Sendable (String) -> Void = { [weak self] msg in
            Task { @MainActor in self?.progressText = msg }
        }
        Task.detached(priority: .userInitiated) {
            var fresh: [PlayEntry] = []
            for url in urls {
                switch url.pathExtension.lowercased() {
                case "zip":
                    fresh += Self.parseZip(url, progress: reporter)
                case "json":
                    if let data = try? Data(contentsOf: url) {
                        fresh += StreamingHistoryParser.parse(data: data)
                    }
                default:
                    break
                }
            }
            // マージ（重複除去＋並べ替え）も重い処理なので、メインスレッドではなく
            // ここ（バックグラウンド）で済ませてから結果だけを渡す。
            // ※v1.1まではこの処理をメインスレッドで実行しており、進捗表示が
            //   14/14 のまま固まって見えた
            let existing = await MainActor.run { [weak self] in self?.entries ?? [] }
            let merged = Self.mergeEntries(existing: existing, fresh: fresh)
            // 14/14の直後、ホーム画面の準備に入ったことが分かるようにする
            reporter("集計中…")
            await MainActor.run { [weak self] in
                guard let self else { return }
                if fresh.isEmpty {
                    self.statusText = "再生履歴のJSONが見つかりませんでした。Spotifyの「拡張ストリーミング履歴」のzipかどうか確認してください。"
                } else {
                    self.entries = merged.entries
                    self.saveSnapshot(merged.entries)
                    self.markImported()
                    self.rebuildAggregate()
                    self.statusText = merged.added > 0
                        ? "\(Fmt.num(merged.added)) 件を追加しました（全 \(Fmt.num(merged.entries.count)) 件）"
                        : "新しい再生履歴はありませんでした（全 \(Fmt.num(merged.entries.count)) 件）"
                }
                self.isBusy = false
                self.progressText = ""
            }
        }
    }

    private func markImported() {
        importedAt = Date()
        UserDefaults.standard.set(importedAt, forKey: "musicLedger.importedAt")
    }

    /// entries（音楽のみ）から考古学・制覇率共通の集計を作る。
    /// 生データの再パースはしない。145,432件でも単純な1回走査。
    func rebuildAggregate() {
        let snapshot = entries
        let at = importedAt ?? Date()
        Task.detached(priority: .userInitiated) {
            let agg = AggregateBuilder.build(from: snapshot, importedAt: at)
            await MainActor.run { [weak self] in
                // 途中でデータが差し替わっていたら古い結果を捨てる
                if self?.entries.count == snapshot.count {
                    self?.aggregate = agg
                }
            }
        }
    }

    // MARK: - バックアップ

    /// 保存データのファイルサイズ（バイト数）。保存ファイルが無ければ nil。
    var savedDataBytes: Int? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: saveURL.path),
              let size = attrs[.size] as? NSNumber else {
            return nil
        }
        return size.intValue
    }

    /// 保存データをバックアップ用ファイルとして一時フォルダにコピーし、そのURLを返す。
    func makeBackupFile() -> URL? {
        guard FileManager.default.fileExists(atPath: saveURL.path) else {
            return nil
        }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MusicLedger-backup.json")
        try? FileManager.default.removeItem(at: tmp)
        do {
            try FileManager.default.copyItem(at: saveURL, to: tmp)
            return tmp
        } catch {
            return nil
        }
    }

    /// バックアップファイル（このアプリの保存形式JSON）から復元する。
    /// 既存データとは重複を除いてマージされるので、現在のデータが失われることはない。
    func restoreBackup(_ url: URL) {
        guard !isBusy else { return }
        isBusy = true
        statusText = "バックアップを復元中…"
        progressText = "読み込み中…"
        Task.detached(priority: .userInitiated) {
            let fresh = Self.loadEntriesFromDisk(url: url)
            let existing = await MainActor.run { [weak self] in self?.entries ?? [] }
            let merged = Self.mergeEntries(existing: existing, fresh: fresh)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if fresh.isEmpty {
                    self.statusText = "バックアップから再生履歴が読み取れませんでした。このアプリで書き出したファイルか確認してください。"
                } else {
                    self.entries = merged.entries
                    self.saveSnapshot(merged.entries)
                    self.rebuildAggregate()
                    self.statusText = "バックアップから復元しました（\(Fmt.num(merged.added)) 件を追加、全 \(Fmt.num(merged.entries.count)) 件）"
                }
                self.isBusy = false
                self.progressText = ""
            }
        }
    }

    func deleteAllData() {
        entries = []
        aggregate = nil
        importedAt = nil
        UserDefaults.standard.removeObject(forKey: "musicLedger.importedAt")
        statusText = ""
        try? FileManager.default.removeItem(at: saveURL)
    }

    private func saveSnapshot(_ snapshot: [PlayEntry]) {
        let url = saveURL
        Task.detached(priority: .utility) {
            // JSON Lines形式（1行=1件）で保存する。起動時の読み戻しを軽くするため
            var text = ""
            text.reserveCapacity(snapshot.count * 160)
            let enc = JSONEncoder()
            for e in snapshot {
                if let d = try? enc.encode(e), let line = String(data: d, encoding: .utf8) {
                    text += line
                    text += "\n"
                }
            }
            try? text.data(using: .utf8)?.write(to: url, options: .atomic)
        }
    }

    /// ZIP展開は自前ZipReader（考古学・制覇率と共通）。外部依存なし。
    /// ZIP全体をDataに読み、履歴JSONを1つずつ展開してバイト走査パーサへ渡す。
    nonisolated private static func parseZip(_ url: URL, progress: (@Sendable (String) -> Void)? = nil) -> [PlayEntry] {
        guard let data = try? Data(contentsOf: url),
              let archive = try? ZipArchive(data: data) else { return [] }
        let targets = archive.entries.filter { !$0.isDirectory && HistoryParser.isHistoryJson($0.name) }
        var out: [PlayEntry] = []
        var done = 0
        for entry in targets {
            if let extracted = try? archive.extract(entry, from: data) {
                out += StreamingHistoryParser.parse(data: extracted)
            }
            done += 1
            progress?("読み込み中… \(done) / \(targets.count) ファイル（\(Fmt.num(out.count)) 件）")
        }
        return out
    }

    /// 重複判定のキー。文字列を作らず構造体で持つ（14万件分の文字列生成を避ける）
    private struct DedupKey: Hashable {
        let t: Int64
        let key: String
        let ms: Int
    }

    /// 既存データと新規データを重複除去してマージし、時系列順に並べ替える。
    /// 重複した再生でも、既存側で不明（nil）な項目（sk/shuffle/reasonEnd）は
    /// 新規側の値で補う。旧保存データを読み込んだ状態で同じZIPを読み直すと、
    /// 件数は増えずにシャッフル・終わり方の情報だけが埋まる。
    nonisolated private static func mergeEntries(existing: [PlayEntry], fresh: [PlayEntry]) -> (entries: [PlayEntry], added: Int) {
        var result = existing
        var indexByKey: [DedupKey: Int] = [:]
        indexByKey.reserveCapacity(existing.count + fresh.count)
        for (i, e) in existing.enumerated() {
            let k = DedupKey(t: e.t, key: e.key, ms: e.ms)
            if indexByKey[k] == nil { indexByKey[k] = i }
        }
        var added = 0
        for e in fresh {
            let k = DedupKey(t: e.t, key: e.key, ms: e.ms)
            if let i = indexByKey[k] {
                if result[i].sk == nil { result[i].sk = e.sk }
                if result[i].shuffle == nil { result[i].shuffle = e.shuffle }
                if result[i].reasonEnd == nil { result[i].reasonEnd = e.reasonEnd }
            } else {
                indexByKey[k] = result.count
                result.append(e)
                added += 1
            }
        }
        result.sort { $0.t < $1.t }
        return (result, added)
    }
}
