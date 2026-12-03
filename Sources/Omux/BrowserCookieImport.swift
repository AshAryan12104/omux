import Foundation

nonisolated enum BrowserCookieImport {
    static func cookies(from text: String, for host: String, now: Date = .now) -> [HTTPCookie] {
        text.split(whereSeparator: \.isNewline).prefix(20_000).compactMap { raw -> HTTPCookie? in
            let httpOnlyPrefix = "#HttpOnly_"
            let isHTTPOnly = raw.hasPrefix(httpOnlyPrefix)
            if raw.hasPrefix("#") && !isHTTPOnly { return nil }
            let line = isHTTPOnly ? raw.dropFirst(httpOnlyPrefix.count) : raw
            let fields = line.split(separator: "\t", maxSplits: 6, omittingEmptySubsequences: false)
            guard fields.count == 7, fields[0].trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() == host.lowercased(),
                  fields[2].hasPrefix("/"), ["TRUE", "FALSE"].contains(fields[1]),
                  ["TRUE", "FALSE"].contains(fields[3]),
                  let expiration = TimeInterval(fields[4]), expiration.isFinite, expiration >= 0,
                  !fields[5].isEmpty, fields[5].utf8.count + fields[6].utf8.count <= 4096 else { return nil }
            let domain = fields[1] == "TRUE" ? "." + host.lowercased() : host.lowercased()
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: String(fields[5]), .value: String(fields[6]), .domain: domain, .path: String(fields[2]),
            ]
            if fields[3] == "TRUE" { properties[.secure] = "TRUE" }
            if isHTTPOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if expiration > 0 {
                let expires = Date(timeIntervalSince1970: expiration)
                guard expires > now else { return nil }
                properties[.expires] = expires
            } else {
                properties[.discard] = "TRUE"
            }
            return HTTPCookie(properties: properties)
        }.prefix(2_000).map { $0 }
    }
}
