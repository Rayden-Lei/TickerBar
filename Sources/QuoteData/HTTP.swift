import Foundation

public enum FeedError: Error, Sendable, CustomStringConvertible {
    case status(Int, host: String)
    case malformed(String)

    public var description: String {
        switch self {
        case .status(let code, let host): "\(host) 返回 \(code)"
        case .malformed(let what): "\(what) 格式不对"
        }
    }
}

struct HTTP: Sendable {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0"]
        session = URLSession(configuration: config)
    }

    func data(_ url: String, _ query: [String: String] = [:]) async throws -> Data {
        var parts = URLComponents(string: url)!
        if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        let (data, response) = try await session.data(from: parts.url!)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw FeedError.status(status, host: parts.host ?? "") }
        return data
    }

    /// 报价接口是 GBK 编码
    func gbkText(_ url: String) async throws -> String {
        let data = try await data(url)
        let encoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        guard let text = String(data: data, encoding: String.Encoding(rawValue: encoding)) else { throw FeedError.malformed("报价编码") }
        return text
    }

    func json(_ url: String, _ query: [String: String] = [:]) async throws -> [String: Any] {
        let data = try await data(url, query)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw FeedError.malformed(url) }
        return object
    }
}
