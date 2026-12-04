import Foundation

struct RouteAPIError: LocalizedError, Sendable {
    var message: String
    var errorDescription: String? { message }
}

/// Client for the public RunLine API. The phone and the watch both use it.
struct RouteAPI: Sendable {
    /// The public site, for links people open in a browser.
    static let publicBase = URL(string: "https://runline-nine.vercel.app")!
    /// The API itself. The site only proxies /api here, and calling it
    /// directly keeps the apps clear of the site's browser bot checkpoint,
    /// which a native client cannot pass.
    static let apiBase = URL(string: "https://runline-capstone.vercel.app")!

    var baseURL: URL = RouteAPI.apiBase
    /// Metro tiles on the regional server can take minutes on a cold start.
    var timeout: TimeInterval = 150

    func plan(_ request: RouteRequest) async throws -> RouteResponse {
        var urlRequest = URLRequest(url: baseURL.appending(path: "api/routes"), timeoutInterval: timeout)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch let error as URLError where error.code == .timedOut {
            throw RouteAPIError(message: "RunLine took too long to answer. Try again.")
        } catch let error as URLError where error.code == .notConnectedToInternet {
            throw RouteAPIError(message: "You're offline.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw RouteAPIError(message: Self.detail(from: data) ?? "RunLine could not plan that (\(status)).")
        }
        do {
            return try JSONDecoder().decode(RouteResponse.self, from: data)
        } catch {
            throw RouteAPIError(message: "RunLine sent an answer this app does not understand.")
        }
    }

    /// FastAPI errors are `{"detail": "text"}`, or a list of validation errors.
    static func detail(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let text = object["detail"] as? String { return text }
        if let list = object["detail"] as? [[String: Any]], let first = list.first?["msg"] as? String {
            return first.replacingOccurrences(of: "Value error, ", with: "")
        }
        return nil
    }
}
