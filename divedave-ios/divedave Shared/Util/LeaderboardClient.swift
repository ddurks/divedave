import CryptoKit
import Foundation

struct LeaderboardEntry: Decodable {
    let name: String
    let score: Int
}

struct LeaderboardTop: Decodable {
    let web: [LeaderboardEntry]
    let ios: [LeaderboardEntry]
}

private struct SubmitResult: Decodable {
    let ok: Bool
    let error: String?
}

enum SubmitOutcome {
    case accepted
    case blockedName
    case notSaved
}

@MainActor
enum LeaderboardClient {
    static func refreshTop(onFinished: (() -> Void)? = nil) {
        guard !Game.leaderboardURL.isEmpty else { return }
        Task {
            if let top = await fetchTop() {
                GameState.shared.leaderboardTop = top
            }
            onFinished?()
        }
    }

    static func qualifies(score: Int) -> Bool {
        guard score > 0, let entries = GameState.shared.leaderboardTop?.ios else { return false }
        return entries.count < Game.leaderboardTopN || score > (entries.last?.score ?? 0)
    }

    static func sanitizeName(_ raw: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 .-")
        let filtered = raw.unicodeScalars.filter { allowed.contains($0) }.map { String($0) }.joined()
        return String(filtered.trimmingCharacters(in: .whitespaces).prefix(Game.leaderboardNameMax))
    }

    static func submit(name: String, score: Int, streak: Int, onFinished: @escaping (SubmitOutcome) -> Void) {
        guard !Game.leaderboardURL.isEmpty, let url = URL(string: Game.leaderboardURL + "/score") else {
            onFinished(.notSaved)
            return
        }
        Task {
            let ts = Int(Date().timeIntervalSince1970)
            let payload = "ios|\(name)|\(score)|\(streak)|\(ts)|\(Game.leaderboardSecret)"
            let sig = SHA256.hash(data: Data(payload.utf8)).map { String(format: "%02x", $0) }.joined()
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 3
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: [
                "platform": "ios",
                "name": name,
                "score": score,
                "streak": streak,
                "ts": ts,
                "sig": sig,
            ] as [String: Any])
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let result = try? JSONDecoder().decode(SubmitResult.self, from: data) else {
                onFinished(.notSaved)
                return
            }
            guard result.ok else {
                onFinished(result.error == "blocked_name" ? .blockedName : .notSaved)
                return
            }
            GameState.shared.leaderboardTop = await fetchTop()
            onFinished(.accepted)
        }
    }

    static func report(platform: String, entry: LeaderboardEntry, onFinished: @escaping (Bool) -> Void) {
        guard !Game.leaderboardURL.isEmpty, let url = URL(string: Game.leaderboardURL + "/report") else {
            onFinished(false)
            return
        }
        Task {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 3
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: [
                "platform": platform,
                "name": entry.name,
                "score": entry.score,
            ] as [String: Any])
            let response = try? await URLSession.shared.data(for: request).1
            onFinished((response as? HTTPURLResponse)?.statusCode == 200)
        }
    }

    private static func fetchTop() async -> LeaderboardTop? {
        guard let url = URL(string: Game.leaderboardURL + "/top") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(LeaderboardTop.self, from: data)
    }
}
