import Foundation

struct HTTPFetchResult {
    let body: String
    let statusCode: Int
    let headers: [String: String]
    let finalUrl: String
}

final class NetworkClient {
    static let shared = NetworkClient()

    let defaultUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.httpAdditionalHeaders = [
            "User-Agent": defaultUserAgent,
            "Accept": "*/*",
        ]
        self.session = URLSession(configuration: config)
    }

    func fetchAsync(
        url urlString: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> HTTPFetchResult {
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "NetworkClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid URL: \(urlString)"])
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        }
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }

        let (data, response) = try await session.data(for: req)
        let http = response as? HTTPURLResponse
        let statusCode = http?.statusCode ?? 200
        var headerMap: [String: String] = [:]
        if let all = http?.allHeaderFields {
            for (k, v) in all {
                headerMap[String(describing: k)] = String(describing: v)
            }
        }
        let bodyText = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        return HTTPFetchResult(
            body: bodyText,
            statusCode: statusCode,
            headers: headerMap,
            finalUrl: http?.url?.absoluteString ?? urlString
        )
    }

    /// Synchronous HTTP request executed on a background DispatchQueue for JavaScriptCore bridge calls.
    func fetchSync(
        url urlString: String,
        method: String = "GET",
        headers: [String: String] = [:],
        bodyString: String? = nil
    ) -> HTTPFetchResult {
        guard let url = URL(string: urlString) else {
            return HTTPFetchResult(body: "", statusCode: 0, headers: [:], finalUrl: urlString)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let bodyString, method.uppercased() != "GET", method.uppercased() != "HEAD" {
            req.httpBody = bodyString.data(using: .utf8)
        }
        req.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }

        let semaphore = DispatchSemaphore(value: 0)
        var result = HTTPFetchResult(body: "", statusCode: 0, headers: [:], finalUrl: urlString)

        let task = session.dataTask(with: req) { data, response, _ in
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            var headerMap: [String: String] = [:]
            if let all = http?.allHeaderFields {
                for (k, v) in all {
                    headerMap[String(describing: k)] = String(describing: v)
                }
            }
            let text = data.flatMap { String(data: $0, encoding: .utf8) ?? String(data: $0, encoding: .isoLatin1) } ?? ""
            result = HTTPFetchResult(
                body: text,
                statusCode: status,
                headers: headerMap,
                finalUrl: http?.url?.absoluteString ?? urlString
            )
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + 30)
        return result
    }
}
