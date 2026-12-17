import Foundation

/// Headless 연동 — 캠페인 목록·상세 조회와 참여(랜딩 URL 발급)를 media-api에 직접 호출한다
final class HeadlessApi {

    static let shared = HeadlessApi()

    private static let ecodePrivacyConsentRequired = "500110"
    private static let ecodeNonceAlreadyUsed = "100013"
    private static let timeout: TimeInterval = 10

    private let listQueue = DispatchQueue(label: "com.oraclex.sdk.headless.list")

    private let joinQueue = DispatchQueue(label: "com.oraclex.sdk.headless.join")

    /// 토큰 발급은 한 번에 하나만 (목록 큐의 상세 조회와 참여 큐가 같이 쓴다)
    private let tokenLock = NSLock()

    private let stateLock = NSLock()
    /// reset()마다 증가 — 그 전에 시작한 요청은 토큰을 저장하지 않고 취소 오류로 끝난다
    private var generation = 0
    /// 메모리에만 둔다 (앱 재시작 시 참여 때 다시 발급)
    private var accessToken: String?
    private var pendingJoins: [String: [(Result<String, OracleXError>) -> Void]] = [:]

    /// 쿠키를 저장하지 않는 전용 세션 (upsert가 내려주는 refreshToken 쿠키는 쓰지 않는다)
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = HeadlessApi.timeout
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    private struct Response {
        let status: Int
        let data: Data
        var isSuccess: Bool { (200...299).contains(status) }
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:] }
    }

    private init() {}

    func reset() {
        locked {
            generation += 1
            accessToken = nil
        }
    }

    func getCampaigns(
        query: OracleXCampaignQuery,
        completion: @escaping (Result<OracleXCampaignList, OracleXError>) -> Void
    ) {
        guard let (cfg, baseURL, gen) = prepare(completion) else { return }

        listQueue.async {
            let result = self.attempt { () throws -> OracleXCampaignList in
                let params: [(String, String?)] = [
                    ("channelUUID", cfg.channelUuid),
                    ("channelUserId", cfg.channelUserId),
                    ("targetPlatform", SdkConstants.platform),
                    ("type", query.type),
                    ("sortBy", query.sortBy),
                    ("limit", query.limit.map(String.init)),
                    ("cursor", query.cursor),
                    ("width", query.imageWidth.map(String.init)),
                    ("height", query.imageHeight.map(String.init)),
                ]
                // URLComponents는 '+'를 인코딩하지 않아 커서 값이 깨질 수 있으므로 직접 인코딩한다
                let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
                let queryString = params
                    .compactMap { name, value in
                        value.map { "\(name)=\($0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
                    }
                    .joined(separator: "&")
                let res = try self.request("GET", "\(baseURL)/extern/v1/campaigns?\(queryString)")
                return try JSONDecoder().decode(OracleXCampaignList.self, from: self.checked(res).data)
            }
            self.deliver(gen, result, completion)
        }
    }

    /// 참여 처리 후 랜딩 URL을 돌려준다. 참여가 기록되므로 유저가 캠페인을 눌렀을 때만 호출한다
    func joinCampaign(campaignId: Int, completion: @escaping (Result<String, OracleXError>) -> Void) {
        guard let (cfg, baseURL, gen) = prepare(completion) else { return }

        // 같은 캠페인을 연달아 누르면 진행 중인 요청 하나에 묶는다
        let key = "\(gen):\(campaignId)"
        let isFirst: Bool = locked {
            pendingJoins[key, default: []].append(completion)
            return pendingJoins[key]?.count == 1
        }
        guard isFirst else { return }

        joinQueue.async {
            let result = self.attempt { try self.join(cfg, baseURL, gen, campaignId) }
            let callbacks = self.locked { self.pendingJoins.removeValue(forKey: key) } ?? []
            self.deliver(gen, result) { r in callbacks.forEach { $0(r) } }
        }
    }

    /// 캠페인 상세(설명·참여 방법·주의사항·멀티리워드 단계와 유저의 단계별 상태)를 조회한다.
    /// 유저 토큰이 필요해 첫 호출 때 유저가 등록된다. 참여는 기록되지 않는다.
    func getCampaignDetail(
        campaignId: Int,
        completion: @escaping (Result<OracleXCampaignDetail, OracleXError>) -> Void
    ) {
        guard let (cfg, baseURL, gen) = prepare(completion) else { return }

        listQueue.async {
            let result = self.attempt { () throws -> OracleXCampaignDetail in
                let res = try self.authorized(cfg, baseURL, gen) { token in
                    try self.request("GET", "\(baseURL)/campaigns/\(campaignId)", token: token)
                }
                return try JSONDecoder().decode(OracleXCampaignDetail.self, from: self.checked(res).data)
            }
            self.deliver(gen, result, completion)
        }
    }

    private func join(_ cfg: OracleXConfig, _ baseURL: String, _ gen: Int, _ campaignId: Int) throws -> String {
        let joinURL = "\(baseURL)/campaigns/\(campaignId)/join"
        let res = try authorized(cfg, baseURL, gen) { token in
            try self.request("POST", joinURL, token: token, body: [:])
        }
        guard let landingUrl = try checked(res).json["landingUrl"] as? String else {
            throw ErrorCode.apiRequestFailed.toOracleXError(detail: "landingUrl missing")
        }
        return landingUrl
    }

    /// 유저 토큰으로 요청한다. 401(토큰 만료 등)이면 재발급 후 한 번만 다시 시도한다
    private func authorized(
        _ cfg: OracleXConfig,
        _ baseURL: String,
        _ gen: Int,
        _ call: (String) throws -> Response
    ) throws -> Response {
        let token = try self.token(cfg, baseURL, gen)
        let res = try call(token)
        if res.status != 401 { return res }
        return try call(try self.token(cfg, baseURL, gen, rejected: token))
    }

    /// 저장된 토큰을 돌려주고, 없으면 발급한다. rejected(401을 받은 토큰)가 아직 저장돼 있으면 버리고 새로 발급한다.
    /// 발급을 기다린 호출은 앞선 호출이 받은 토큰을 그대로 쓴다.
    private func token(_ cfg: OracleXConfig, _ baseURL: String, _ gen: Int, rejected: String? = nil) throws -> String {
        tokenLock.lock()
        defer { tokenLock.unlock() }
        let saved: String? = try locked {
            if gen != generation { throw ErrorCode.requestCancelled.toOracleXError() }
            if accessToken == rejected { accessToken = nil }
            return accessToken
        }
        return try saved ?? issueToken(cfg, baseURL, gen)
    }

    private func issueToken(_ cfg: OracleXConfig, _ baseURL: String, _ gen: Int) throws -> String {
        var res = try upsert(cfg, baseURL)
        // 연결 재시도로 같은 nonce가 두 번 도착한 경우 — 새 nonce로 한 번만 다시 보낸다
        if res.status == 409, ecode(res) == HeadlessApi.ecodeNonceAlreadyUsed { res = try upsert(cfg, baseURL) }
        guard let token = try checked(res).json["accessToken"] as? String else {
            throw ErrorCode.apiRequestFailed.toOracleXError(detail: "accessToken missing")
        }
        try locked {
            if gen != generation { throw ErrorCode.requestCancelled.toOracleXError() }
            accessToken = token
        }
        return token
    }

    private func upsert(_ cfg: OracleXConfig, _ baseURL: String) throws -> Response {
        try request("POST", "\(baseURL)/auth/upsert", body: [
            "channelUuid": cfg.channelUuid,
            "channelUserId": cfg.channelUserId,
            "deviceOs": SdkConstants.platform,
            "adid": cfg.adid ?? DeviceInfo.idfa,
            "timestamp": Int64(Date().timeIntervalSince1970 * 1000),
            "nonce": UUID().uuidString,
            "deviceOsVersion": DeviceInfo.osVersion,
            "deviceModel": DeviceInfo.model,
            "privacyConsentAgreed": cfg.privacyConsentAgreed,
        ])
    }

    /// 설정·서버 주소·현재 세대를 돌려준다. 초기화 전이거나 direct 환경이면 completion으로 알리고 nil
    private func prepare<T>(
        _ completion: @escaping (Result<T, OracleXError>) -> Void
    ) -> (OracleXConfig, String, Int)? {
        let cfg = OracleXManager.shared.config
        let baseURL: String?
        switch cfg?.env {
        case .staging?:    baseURL = SdkConstants.mediaApiURLStaging
        case .production?: baseURL = SdkConstants.mediaApiURLProduction
        default:           baseURL = nil
        }
        guard let cfg = cfg, let baseURL = baseURL else {
            let error = (cfg == nil ? ErrorCode.sdkNotInitialized : ErrorCode.unsupportedEnv).toOracleXError()
            Logger.e(error.message)
            DispatchQueue.main.async { completion(.failure(error)) }
            return nil
        }
        return (cfg, baseURL, locked { generation })
    }

    /// 메인 스레드에서 결과를 전달한다. 전달 직전에 다시 확인해, 그 사이 reset()됐으면 취소 오류로 바꾼다
    /// (이전 유저의 결과가 새 유저에게 성공으로 넘어가지 않게)
    private func deliver<T>(
        _ gen: Int,
        _ result: Result<T, OracleXError>,
        _ completion: @escaping (Result<T, OracleXError>) -> Void
    ) {
        DispatchQueue.main.async {
            let isStale = self.locked { gen != self.generation }
            completion(isStale ? .failure(ErrorCode.requestCancelled.toOracleXError()) : result)
        }
    }

    /// block을 실행한다. 실패는 모두 OracleXError로 바꾼다
    private func attempt<T>(_ block: () throws -> T) -> Result<T, OracleXError> {
        let result: Result<T, OracleXError>
        do {
            result = .success(try block())
        } catch let error as OracleXError {
            result = .failure(error)
        } catch let error as URLError where error.code == .timedOut {
            result = .failure(ErrorCode.networkTimeout.toOracleXError(detail: error.localizedDescription))
        } catch let error as URLError {
            result = .failure(ErrorCode.networkNotAvailable.toOracleXError(detail: error.localizedDescription))
        } catch {
            // 응답 형식이 예상과 다른 경우 (DecodingError 등)
            result = .failure(ErrorCode.apiRequestFailed.toOracleXError(detail: "\(error)"))
        }
        if case .failure(let error) = result {
            Logger.e("Headless request failed: [\(error.code)] \(error.message) (\(error.detail ?? ""))")
        }
        return result
    }

    private func ecode(_ res: Response) -> String {
        res.json["ecode"].map { "\($0)" } ?? ""
    }

    /// 2xx가 아니면 서버 오류를 OracleXError로 던진다
    private func checked(_ res: Response) throws -> Response {
        if res.isSuccess { return res }
        let ecode = ecode(res)
        let isConsentRequired = res.status == 403 && ecode == HeadlessApi.ecodePrivacyConsentRequired
        let code: ErrorCode = isConsentRequired ? .privacyConsentRequired : .apiRequestFailed
        let message = (res.json["message"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? code.defaultMessage
        throw OracleXError(
            code: code.rawValue,
            message: message,
            detail: "HTTP \(res.status)" + (ecode.isEmpty ? "" : " ecode=\(ecode)")
        )
    }

    /// 큐 스레드에서 동기로 요청한다 (메인 스레드에서 부르지 않는다)
    private func request(
        _ method: String,
        _ urlString: String,
        token: String? = nil,
        body: [String: Any]? = nil
    ) throws -> Response {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body = body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        var result: Result<Response, Error> = .failure(URLError(.unknown))
        let done = DispatchSemaphore(value: 0)
        session.dataTask(with: request) { data, response, error in
            // 본문 수신 중 끊긴 경우도 네트워크 오류로 처리하도록 error를 먼저 본다
            if let error = error {
                result = .failure(error)
            } else if let http = response as? HTTPURLResponse {
                result = .success(Response(status: http.statusCode, data: data ?? Data()))
            } else {
                result = .failure(URLError(.badServerResponse))
            }
            done.signal()
        }.resume()
        done.wait()
        return try result.get()
    }

    private func locked<T>(_ block: () throws -> T) rethrows -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return try block()
    }
}
