import Foundation

public final class OracleXSDK {

    public static let shared = OracleXSDK()
    public static var version: String { SdkConstants.sdkVersion }

    /// 환경별 기본 WebView URL 반환 (샘플앱 UI에서 URL 필드 초기값 세팅용)
    public static func baseURL(for env: OracleXEnv) -> String {
        switch env {
        case .staging:    return SdkConstants.baseURLStaging
        case .direct:     return SdkConstants.baseURLDirect
        case .production: return SdkConstants.baseURLProduction
        }
    }

    private let manager = OracleXManager.shared

    private init() {}

    public func initialize(config: OracleXConfig) {
        if config.channelUuid.trimmingCharacters(in: .whitespaces).isEmpty {
            let error = ErrorCode.invalidAppKey.toOracleXError()
            Logger.e(error.message)
            manager.notifyError(error)
            return
        }

        if config.channelUserId.trimmingCharacters(in: .whitespaces).isEmpty {
            let error = ErrorCode.invalidUserId.toOracleXError()
            Logger.e(error.message)
            manager.notifyError(error)
            return
        }

        if config.channelUserId.count > SdkConstants.maxUserIdLength {
            let error = ErrorCode.invalidUserId.toOracleXError(
                detail: "channelUserId must be \(SdkConstants.maxUserIdLength) characters or less"
            )
            Logger.e(error.message)
            manager.notifyError(error)
            return
        }

        if manager.isInitialized {
            Logger.w(ErrorCode.sdkAlreadyInitialized.defaultMessage)
            return
        }

        manager.initialize(config: config)
        let maskedUuid = String(config.channelUuid.prefix(6)) + "***"
        let maskedUserId = String(config.channelUserId.prefix(3)) + "***"
        Logger.i("init completed - channelUuid: \(maskedUuid), channelUserId: \(maskedUserId)")
    }

    public func openOracleX(campaignId: String? = nil) {
        guard manager.isInitialized else {
            let error = ErrorCode.sdkNotInitialized.toOracleXError()
            Logger.e(error.message)
            manager.notifyError(error)
            return
        }

        manager.openOracleX(campaignId: campaignId)
    }

    /// 캠페인 목록 조회 (Headless 연동). completion은 메인 스레드에서 한 번 호출된다.
    /// 조회만으로는 참여·방문이 기록되지 않는다.
    public func getCampaigns(
        query: OracleXCampaignQuery = OracleXCampaignQuery(),
        completion: @escaping (Result<OracleXCampaignList, OracleXError>) -> Void
    ) {
        HeadlessApi.shared.getCampaigns(query: query, completion: completion)
    }

    /// 캠페인 상세 조회 (Headless 연동). completion은 메인 스레드에서 한 번 호출된다.
    /// 설명·참여 방법·주의사항과, 멀티리워드 캠페인의 단계별 금액·유저 참여 상태를 돌려준다.
    /// 조회만으로는 참여가 기록되지 않으며, 개인정보 수집 미동의 유저도 조회할 수 있다.
    public func getCampaignDetail(
        campaignId: Int,
        completion: @escaping (Result<OracleXCampaignDetail, OracleXError>) -> Void
    ) {
        HeadlessApi.shared.getCampaignDetail(campaignId: campaignId, completion: completion)
    }

    /// 캠페인 참여 후 랜딩 URL 반환 (Headless 연동). completion은 메인 스레드에서 한 번 호출된다.
    /// 호출 시 참여가 기록되므로 유저가 캠페인을 눌렀을 때만 호출하고, 받은 URL은 매체 앱이 연다.
    /// completion은 응답이 올 때까지 SDK가 들고 있으므로 화면 객체는 [weak self]로 잡는다.
    /// 미동의 유저는 6002(privacyConsentRequired) — 동의를 받은 뒤 reset() → initialize(privacyConsentAgreed: true)로 다시 호출한다.
    public func joinCampaign(
        campaignId: Int,
        completion: @escaping (Result<String, OracleXError>) -> Void
    ) {
        HeadlessApi.shared.joinCampaign(campaignId: campaignId, completion: completion)
    }

    public func setErrorListener(_ listener: @escaping (OracleXError) -> Void) {
        manager.setErrorListener(listener)
    }

    public func close() {
        manager.closeOracleX()
    }

    public func campaignDrawerClose() {
        manager.campaignDrawerClose()
    }

    public func reset() {
        manager.reset()
    }
}
