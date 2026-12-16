import Foundation

public struct OracleXConfig {
    public let channelUuid: String
    public let channelUserId: String
    /// ADID/IDFA (선택) — 미전달 시 SDK가 자동 수집
    public let adid: String?
    public let options: OracleXOptions?
    /// 오퍼월 WebView URL (선택) — DIRECT env일 때만 적용
    public let customURL: String?
    /// 서버 환경 선택 (기본값: .production) — 미지정 시 상용 서버 자동 적용
    public let env: OracleXEnv
    /// 매체 앱이 자체 화면에서 개인정보 수집 동의를 받았으면 true (Headless 연동 전용).
    /// joinCampaign 때 서버로 전달된다. 미동의 유저의 참여는 서버가 거부한다.
    public let privacyConsentAgreed: Bool

    public init(
        channelUuid: String,
        channelUserId: String,
        adid: String? = nil,
        options: OracleXOptions? = nil,
        customURL: String? = nil,
        env: OracleXEnv = .production,
        privacyConsentAgreed: Bool = false
    ) {
        self.channelUuid = channelUuid
        self.channelUserId = channelUserId
        self.adid = adid
        self.options = options
        self.customURL = customURL
        self.env = env
        self.privacyConsentAgreed = privacyConsentAgreed
    }
}
