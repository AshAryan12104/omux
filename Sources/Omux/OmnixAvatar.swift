import Foundation
import ImageIO
import OmuxSessions

enum OmnixAvatar {
    private struct Profile: Decodable {
        let avatar_url: String?
    }

    static func image(for session: SupabaseAccountSession, project: SupabaseProject) async -> CGImage? {
        if project.url == SupabaseProject.omnix?.url {
            var request = URLRequest(url: URL(string: "https://api.omni-x.co.in/profile")!, timeoutInterval: 5)
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
            if let (data, response) = try? await SupabaseAuthAPI.secureData(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200,
               let profile = try? JSONDecoder().decode(Profile.self, from: data) {
                guard let avatar = profile.avatar_url, !avatar.isEmpty else { return nil }
                if let image = await load(avatar) { return image }
            }
            let endpoint = project.url.appending(path: "rest/v1/profiles").appending(queryItems: [
                .init(name: "id", value: "eq.\(session.identity.id.uuidString)"),
                .init(name: "select", value: "avatar_url"),
                .init(name: "limit", value: "1")
            ])
            var fallback = URLRequest(url: endpoint, timeoutInterval: 5)
            fallback.setValue(project.publicKey, forHTTPHeaderField: "apikey")
            fallback.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
            if let (data, response) = try? await SupabaseAuthAPI.secureData(for: fallback),
               (response as? HTTPURLResponse)?.statusCode == 200,
               let row = try? JSONDecoder().decode([Profile].self, from: data).first,
               let avatar = row.avatar_url, let image = await load(avatar) {
                return image
            }
            return nil
        }
        if let avatar = session.identity.avatarURL { return await load(avatar) }
        return nil
    }

    static func load(_ value: String) async -> CGImage? {
        let data: Data
        let limit = 3_000_000
        if value.hasPrefix("data:image/") {
            guard value.utf8.count <= limit * 2, let comma = value.firstIndex(of: ","),
                  ["png", "jpeg", "jpg", "webp", "gif"].contains(where: { value[..<comma] == "data:image/\($0);base64" }),
                  let decoded = Data(base64Encoded: String(value[value.index(after: comma)...])
                      .filter { !$0.isWhitespace }) else { return nil }
            data = decoded
        } else {
            guard let url = URL(string: value), url.scheme == "https",
                  url.host != nil, url.user == nil, url.password == nil,
                  let (bytes, response) = try? await SupabaseAuthAPI.secureData(
                    for: URLRequest(url: url, timeoutInterval: 8)),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            data = bytes
        }
        guard data.count <= limit, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 128
        ] as CFDictionary)
    }
}
