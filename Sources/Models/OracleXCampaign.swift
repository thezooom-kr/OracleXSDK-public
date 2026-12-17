import Foundation

/// getCampaigns 조회 조건 — 모두 선택. 미지정 시 서버 기본값(전체 타입, 추천순, 100개)
public struct OracleXCampaignQuery {
    /// 캠페인 타입 필터 (예: "ALL", "ACTION", "PURCHASE") — 허용 값은 연동 가이드 참고
    public var type: String?
    /// 정렬: "RECOMMENDED"(기본) | "RECENT" | "PRICE_DESC" | "PRICE_ASC"
    public var sortBy: String?
    /// 한 페이지 결과 수 (1~100)
    public var limit: Int?
    /// 다음 페이지 커서 — 이전 응답의 nextCursor
    public var cursor: String?
    /// 요청 이미지 크기 (px)
    public var imageWidth: Int?
    public var imageHeight: Int?

    public init(
        type: String? = nil,
        sortBy: String? = nil,
        limit: Int? = nil,
        cursor: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil
    ) {
        self.type = type
        self.sortBy = sortBy
        self.limit = limit
        self.cursor = cursor
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
    }
}

public struct OracleXCampaignList: Decodable {
    public let totalCount: Int
    /// 조건에 맞는 전체 캠페인의 리워드 합계 (채널 리워드 단위)
    public let totalReward: Double
    public let campaigns: [OracleXCampaign]
    /// 다음 페이지가 없으면 nil
    public let nextCursor: String?
}

public struct OracleXCampaign: Decodable {
    public let id: Int
    public let title: String
    public let imageUrl: String
    public let imageWidth: Int
    public let imageHeight: Int
    /// "NONE": 정확한 금액, "MAXIMUM": "최대 N" 표기, "VARIABLE_SURVEY": 금액 대신 문구 표기(설문마다 금액 상이)
    public let rewardPrefix: String
    /// 채널 리워드 단위 금액
    public let rewardAmount: Double
    public let type: String
    public let targetPlatform: String
    /// "NOT_STARTED" | "IN_PROGRESS"
    public let status: String
    public let exposeType: [String]
    public let additionalRewards: [OracleXAdditionalReward]

    private enum CodingKeys: String, CodingKey {
        case id, title, image, rewardPrefix, rewardAmount, type, targetPlatform, status, exposeType, additionalRewards
    }

    private enum ImageKeys: String, CodingKey {
        case url, width, height
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let image = try c.nestedContainer(keyedBy: ImageKeys.self, forKey: .image)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        imageUrl = try image.decode(String.self, forKey: .url)
        imageWidth = try image.decodeIfPresent(Int.self, forKey: .width) ?? 0
        imageHeight = try image.decodeIfPresent(Int.self, forKey: .height) ?? 0
        rewardPrefix = try c.decode(String.self, forKey: .rewardPrefix)
        rewardAmount = try c.decode(Double.self, forKey: .rewardAmount)
        type = try c.decode(String.self, forKey: .type)
        targetPlatform = try c.decode(String.self, forKey: .targetPlatform)
        status = try c.decode(String.self, forKey: .status)
        exposeType = try c.decodeIfPresent([String].self, forKey: .exposeType) ?? []
        additionalRewards = try c.decodeIfPresent([OracleXAdditionalReward].self, forKey: .additionalRewards) ?? []
    }
}

/// getCampaignDetail 응답
public struct OracleXCampaignDetail: Decodable {
    public let id: Int
    public let title: String
    /// 상세 설명 — 없으면 nil
    public let description: String?
    /// 참여 방법 — 없으면 nil
    public let actionDescription: String?
    /// 주의사항 — 없으면 nil
    public let caution: String?
    public let imageUrl: String
    public let imageWidth: Int
    public let imageHeight: Int
    /// "NONE": 정확한 금액, "MAXIMUM": "최대 N" 표기, "VARIABLE_SURVEY": 금액 대신 문구 표기(설문마다 금액 상이)
    public let rewardPrefix: String
    /// 채널 리워드 단위 금액 — 멀티리워드는 단계 합계
    public let rewardAmount: Double
    public let type: String
    public let targetPlatform: String
    /// 유저의 캠페인 참여 상태: "NOT_STARTED" | "IN_PROGRESS" | "COMPLETED" | "UNAVAILABLE" | "REWARD_PENDING" | "CANCELED"
    public let status: String
    /// 멀티리워드 단계 — 멀티리워드가 아니면 빈 배열
    public let stages: [OracleXCampaignStage]
    public let additionalRewards: [OracleXAdditionalReward]

    private enum CodingKeys: String, CodingKey {
        case id, title, description, actionDescription, caution, imageUrl, imageWidth, imageHeight
        case rewardPrefix, rewardAmount, type, targetPlatform, status, stages, additionalRewards
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        actionDescription = try c.decodeIfPresent(String.self, forKey: .actionDescription)
        caution = try c.decodeIfPresent(String.self, forKey: .caution)
        imageUrl = try c.decode(String.self, forKey: .imageUrl)
        imageWidth = try c.decodeIfPresent(Int.self, forKey: .imageWidth) ?? 0
        imageHeight = try c.decodeIfPresent(Int.self, forKey: .imageHeight) ?? 0
        rewardPrefix = try c.decode(String.self, forKey: .rewardPrefix)
        rewardAmount = try c.decode(Double.self, forKey: .rewardAmount)
        type = try c.decode(String.self, forKey: .type)
        targetPlatform = try c.decode(String.self, forKey: .targetPlatform)
        status = try c.decode(String.self, forKey: .status)
        stages = try c.decodeIfPresent([OracleXCampaignStage].self, forKey: .stages) ?? []
        additionalRewards = try c.decodeIfPresent([OracleXAdditionalReward].self, forKey: .additionalRewards) ?? []
    }
}

/// 멀티리워드 캠페인의 한 단계
public struct OracleXCampaignStage: Decodable {
    public let name: String
    /// 이 단계를 완료하면 받는 금액 (채널 리워드 단위)
    public let rewardAmount: Double
    /// 유저의 단계 참여 상태: "NOT_STARTED" | "IN_PROGRESS" | "COMPLETED" | "UNAVAILABLE" | "REWARD_PENDING" | "CANCELED"
    public let participationStatus: String
}

/// 포인트와 별도로 지급되는 추가 리워드 — 구매형·쿠폰형 캠페인에 설정된 경우에만 채워진다
public struct OracleXAdditionalReward: Decodable {
    public let name: String
    public let unit: String
    public let amount: Double
    public let imageUrl: String
}
