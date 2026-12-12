import Foundation

// MARK: - iTunes カタログ

struct CatalogTrack: Identifiable, Codable, Sendable {
    var id: String { artist + "\u{1}" + title }
    var artist: String
    var title: String
    var collection: String
    /// 発売日（ISO8601文字列）。旧キャッシュには無いので任意項目。
    var releaseDate: String? = nil

    /// 発売年。取れなければ nil。
    var releaseYear: Int? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return Int(releaseDate.prefix(4))
    }
}

enum CatalogClient {
    /// iTunes Search API でアーティストの曲一覧を取得する（最大200件、キー不要）。
    /// 送信するのはアーティスト名だけ。再生履歴は端末外に出ない。
    static func fetchSongs(artist: String) async throws -> [CatalogTrack] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: artist),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "attribute", value: "artistTerm"),
            URLQueryItem(name: "limit", value: "200"),
            URLQueryItem(name: "country", value: "JP"),
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["results"] as? [[String: Any]] else {
            return []
        }
        let target = normalize(artist)
        var seen = Set<String>()
        var tracks: [CatalogTrack] = []
        for item in results {
            guard let name = item["trackName"] as? String,
                  let artistName = item["artistName"] as? String else { continue }
            // 別アーティストの混入を除く（完全一致か包含）
            let normalizedArtist = normalize(artistName)
            guard normalizedArtist == target || normalizedArtist.contains(target)
                    || target.contains(normalizedArtist) else { continue }
            let track = CatalogTrack(artist: artistName, title: name,
                                     collection: item["collectionName"] as? String ?? "",
                                     releaseDate: item["releaseDate"] as? String)
            let dedupeKey = normalize(name)
            if seen.insert(dedupeKey).inserted {
                tracks.append(track)
            }
        }
        return tracks.sorted { $0.title < $1.title }
    }

    /// 名寄せ用の正規化: 小文字化、feat.以降と括弧内を除去、記号・空白を除去。
    static func normalize(_ s: String) -> String {
        var t = s.lowercased()
        for marker in ["feat.", "featuring", "with "] {
            if let range = t.range(of: marker) {
                t = String(t[..<range.lowerBound])
            }
        }
        // 括弧（半角・全角）の中身を落とす
        var stripped = ""
        var depth = 0
        for ch in t {
            if ch == "(" || ch == "（" || ch == "[" { depth += 1; continue }
            if ch == ")" || ch == "）" || ch == "]" { depth = max(0, depth - 1); continue }
            if depth == 0 { stripped.append(ch) }
        }
        let kept = stripped.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }
        return String(String.UnicodeScalarView(kept))
    }

    /// アーティスト名の表記ゆれを吸収して履歴側と突き合わせる。
    static func artistMatches(_ candidate: String, target: String) -> Bool {
        let a = normalize(candidate)
        let t = normalize(target)
        guard !a.isEmpty, !t.isEmpty else { return false }
        return a == t || a.contains(t) || t.contains(a)
    }
}

// MARK: - カタログのキャッシュ

/// 取得済みカタログをアーティスト名ごとに端末内へ保存する。
enum CatalogCache {
    private static let fileName = "catalog-cache.json"

    static func load(artist: String) -> [CatalogTrack]? {
        loadAll()[artist]
    }

    /// 一覧の制覇率バー用に、全アーティスト分をまとめて読む。
    static func loadAll() -> [String: [CatalogTrack]] {
        DocStore.load([String: [CatalogTrack]].self, from: fileName) ?? [:]
    }

    static func save(artist: String, tracks: [CatalogTrack]) {
        var all = DocStore.load([String: [CatalogTrack]].self, from: fileName) ?? [:]
        all[artist] = tracks
        DocStore.save(all, to: fileName)
    }
}
