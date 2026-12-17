# OracleX SDK — Android 연동 가이드

**SDK 버전: v1.6.12** | 최소 지원: API 21 (Android 5.0)

---

## 1. SDK 설치

[GitHub Releases](https://github.com/thezooom-kr/OracleXSDK-public/releases/latest)에서 `OracleXSDK.aar` 다운로드 후 `app/libs/`에 복사합니다.

```kotlin
// build.gradle.kts (app 모듈)
dependencies {
    implementation(files("libs/OracleXSDK.aar"))
    implementation("androidx.appcompat:appcompat:1.6.1")
    implementation("androidx.browser:browser:1.7.0")
    implementation("com.google.android.gms:play-services-ads-identifier:18.0.1")
}
```

### AndroidManifest.xml 권한 추가

```xml
<uses-permission android:name="android.permission.INTERNET" />
<!-- Android 13+ ADID 수집 권한 -->
<uses-permission android:name="com.google.android.gms.permission.AD_ID" />
```

---

## 2. SDK 초기화

앱 시작 시 1회 호출합니다 (`Application.onCreate()` 또는 `Activity.onCreate()` 권장).

```kotlin
import com.oraclex.sdk.OracleXSDK
import com.oraclex.sdk.OracleXConfig
import com.oraclex.sdk.OracleXOptions

OracleXSDK.init(
    context = this,
    config = OracleXConfig(
        channelUuid = "발급받은_채널_UUID",
        channelUserId = "사용자_고유_ID",
        // env = OracleXEnv.STAGING, // 테스트 서버 사용 시 (기본값: PRODUCTION)
        options = OracleXOptions(debug = false)
    )
)
```

---

## 3. 오퍼월 열기

```kotlin
OracleXSDK.openOracleX()
```

---

## 4. 에러 처리

```kotlin
OracleXSDK.setErrorListener { error ->
    Log.e("OracleX", "에러 [${error.code}]: ${error.message}")
}
```

### 에러 코드

| 코드 | 설명 | 대응 |
|------|------|------|
| 1001 | 유효하지 않은 채널 UUID | channelUuid 확인 |
| 1002 | 유효하지 않은 사용자 ID | channelUserId 확인 (최대 128자) |
| 1003 | SDK 미초기화 | init() 먼저 호출 |
| 2001 | WebView 로드 실패 | 재시도 안내 |
| 3001 | 네트워크 없음 | 네트워크 확인 안내 |
| 3002 | 네트워크 시간 초과 | 재시도 안내 |
| 6001 | 캠페인 조회 또는 참여 요청 실패 | `error.message` 확인 후 일시적 오류에 한해 재시도 안내 |
| 6002 | 개인정보 수집 동의 필요 | 동의를 받은 뒤 `reset()` → 동의 값 `true`로 초기화 → 다시 참여 요청 |
| 6003 | `reset()`으로 취소된 요청 | 무시 |
| 6004 | 지원하지 않는 서버 환경 (DIRECT) | STAGING 또는 PRODUCTION 사용 |

---

## 5. 전체 예시

```kotlin
class MainActivity : AppCompatActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        OracleXSDK.setErrorListener { error ->
            Log.e("OracleX", "에러 [${error.code}]: ${error.message}")
        }

        OracleXSDK.init(
            context = this,
            config = OracleXConfig(
                channelUuid = "your_channel_uuid",
                channelUserId = getCurrentUserId(),
                options = OracleXOptions(debug = BuildConfig.DEBUG)
            )
        )

        findViewById<Button>(R.id.btnOracleX).setOnClickListener {
            OracleXSDK.openOracleX()
        }
    }
}
```

---

## 6. Headless 연동 (캠페인 목록 · 상세 조회 · 참여)

Headless 연동은 SDK에서 화면 없이 기능만 가져와, 매체 앱의 자체 UI와 흐름에 직접 붙이는 방식입니다.
SDK가 캠페인 목록·상세 조회와 참여 처리를 맡고, 화면은 매체 앱이 구성합니다.

> **연동 전 필수 사항**: Headless 연동을 시작하기 전에 담당자에게 사용을 요청합니다. 담당자가 해당 채널의 캠페인 목록에서 `INSTALL` 캠페인을 제외하도록 설정합니다. 요청 없이 사용하면 목록에 `INSTALL` 캠페인이 포함될 수 있습니다.

```
init() → getCampaigns() → 사용자가 캠페인 선택 → (getCampaignDetail()) → joinCampaign() → 받은 URL 열기
```

### 초기화

```kotlin
OracleXSDK.init(
    context = this,
    config = OracleXConfig(
        channelUuid = "발급받은_채널_UUID",
        channelUserId = "사용자_고유_ID",
        privacyConsentAgreed = true // 매체 앱에서 개인정보 수집 동의를 받은 사용자만 true
    )
)
```

개인정보 수집 동의는 매체 앱에서 받습니다. 동의 여부에 따라 `privacyConsentAgreed`를 설정합니다.

| 값 | 동작 |
|------|------|
| `true` | 서버에 사용자의 동의를 기록합니다. |
| `false` (기본값) | 기존 동의 기록을 유지합니다. |

서버에 동의 기록이 없으면 캠페인 참여 시 에러 6002가 발생합니다. 초기화 후 동의를 받거나 로그인 사용자가 변경되면 `reset()` 후 다시 초기화합니다.

### 캠페인 목록 조회

```kotlin
import com.oraclex.sdk.model.OracleXCampaignQuery

OracleXSDK.getCampaigns(
    query = OracleXCampaignQuery(sortBy = "RECENT", limit = 20),
    onSuccess = { list ->
        // list.campaigns 를 매체 앱 화면에 표시
        // 다음 페이지: OracleXCampaignQuery(sortBy = "RECENT", limit = 20, cursor = list.nextCursor)
    },
    onError = { error -> Log.e("OracleX", "[${error.code}] ${error.message}") }
)
```

### 조회 조건

`OracleXCampaignQuery`의 모든 항목은 선택 사항입니다.

| 이름 | 타입 | 설명 |
|------|------|------|
| `type` | String | 캠페인 타입 필터. `ALL`(기본) 또는 캠페인 타입 값 |
| `sortBy` | String | `RECOMMENDED`(추천순, 기본) / `RECENT`(최신순) / `PRICE_DESC`(리워드 높은 순) / `PRICE_ASC`(리워드 낮은 순) |
| `limit` | Int | 한 번에 받을 개수, 1~100 (기본 100) |
| `cursor` | String | 다음 페이지 조회 시 이전 응답의 `nextCursor` |
| `imageWidth`, `imageHeight` | Int | 요청 이미지 크기(px). 두 값을 함께 지정하며 각각 1 이상 |

캠페인 타입 값: `PURCHASE`, `ACTION`, `ENGAGEMENT`, `CLICK`, `SNS`, `QUIZ`, `MULTI_REWARD`, `INSURANCE`, `LIFESTYLE`, `COUPON`.

### 응답

| 필드 | 설명 |
|------|------|
| `totalCount` | 조건에 맞는 전체 캠페인 수 |
| `totalReward` | 조건에 맞는 전체 캠페인의 리워드 합계 |
| `nextCursor` | 다음 페이지 커서. 없으면 마지막 페이지 |
| `campaigns[].id` | 캠페인 ID — 참여 요청에 사용 |
| `campaigns[].title` | 캠페인 제목 |
| `campaigns[].imageUrl`, `imageWidth`, `imageHeight` | 캠페인 이미지 |
| `campaigns[].rewardAmount` | 리워드 금액 (채널 리워드 단위) |
| `campaigns[].rewardPrefix` | 리워드 표시 방식 (아래 표 참고) |
| `campaigns[].type` | 캠페인 타입 |
| `campaigns[].targetPlatform` | `ANDROID` / `IOS` / `ALL` |
| `campaigns[].exposeType` | 노출 구분 목록 (`ZOOOMPIC`, `COUPONPIC`). 없으면 빈 목록 |
| `campaigns[].status` | `NOT_STARTED`(미참여) / `IN_PROGRESS`(참여 중) |
| `campaigns[].additionalRewards` | 추가 리워드 목록 (`name`, `unit`, `amount`, `imageUrl`). 없으면 빈 목록 |

| `rewardPrefix` 값 | 표시 방식 |
|------|------|
| `NONE` | 리워드 금액 그대로 표시 |
| `MAXIMUM` | "최대 N"으로 표시 |
| `VARIABLE_SURVEY` | 설문마다 금액이 다르므로 안내 문구 표시 |

- `nextCursor`가 없으면 마지막 페이지입니다. `campaigns`가 비어 있어도 `nextCursor`가 있으면 다음 페이지를 조회할 수 있습니다.
- 이미지 크기를 지정하면 해당 크기의 이미지가 없는 캠페인은 목록에서 제외됩니다. 이 경우 `totalCount`와 `totalReward`가 실제 조회한 목록과 다를 수 있습니다.

### 캠페인 상세 조회

`getCampaignDetail()`은 캠페인의 설명·참여 방법·주의사항과, 멀티리워드 캠페인의 단계별 리워드 및 사용자의 참여 상태를 조회합니다. SDK v1.6.12 이상에서 지원합니다.

```kotlin
OracleXSDK.getCampaignDetail(
    campaignId = campaign.id,
    onSuccess = { detail ->
        // detail.description, detail.actionDescription, detail.caution
        // detail.stages — 단계별 name, rewardAmount, participationStatus
    },
    onError = { error -> /* error.code, error.message */ }
)
```

| 필드 | 설명 |
|------|------|
| `id`, `title` | 캠페인 ID, 제목 |
| `description` | 상세 설명. 없으면 `null` |
| `actionDescription` | 참여 방법. 없으면 `null` |
| `caution` | 주의사항. 없으면 `null` |
| `imageUrl`, `imageWidth`, `imageHeight` | 캠페인 이미지 |
| `rewardAmount` | 리워드 금액 (채널 리워드 단위). 멀티리워드 캠페인은 단계 합계 |
| `rewardPrefix` | 리워드 표시 방식 (목록 응답과 동일) |
| `type`, `targetPlatform` | 캠페인 타입, 대상 플랫폼 |
| `status` | 사용자의 캠페인 참여 상태 (아래 표 참고) |
| `stages[].name` | 멀티리워드 단계 이름. 멀티리워드 캠페인이 아니면 `stages`는 빈 목록 |
| `stages[].rewardAmount` | 해당 단계를 완료하면 받는 리워드 금액 |
| `stages[].participationStatus` | 사용자의 단계 참여 상태 (아래 표 참고) |
| `additionalRewards` | 추가 리워드 목록 (`name`, `unit`, `amount`, `imageUrl`). 없으면 빈 목록 |

| 참여 상태 값 | 의미 |
|------|------|
| `NOT_STARTED` | 미참여 |
| `IN_PROGRESS` | 참여 중 |
| `REWARD_PENDING` | 리워드 지급 대기 |
| `COMPLETED` | 완료 |
| `CANCELED` | 취소 |
| `UNAVAILABLE` | 참여 불가 |

- 상세 조회만으로는 참여가 기록되지 않습니다.
- 멀티리워드 캠페인에 참여하면 모든 단계가 한 번에 `IN_PROGRESS`로 등록됩니다. 단계의 `IN_PROGRESS`는 사용자가 그 단계를 수행하고 있다는 뜻이 아니라, 참여 후 아직 완료되지 않은 단계라는 뜻입니다. 단계를 완료하면 해당 단계만 `COMPLETED`로 바뀌고, 모든 단계가 완료되면 캠페인의 `status`가 `COMPLETED`로 바뀝니다.
- `rewardAmount`와 `stages[].rewardAmount`는 조회 시점의 리워드 정책으로 계산한 금액입니다. 사용자가 이미 참여한 캠페인이라면 참여 당시의 금액이나 실제 지급된 금액과 다를 수 있습니다.
- `additionalRewards`는 구매형·쿠폰형 캠페인에 추가 리워드가 설정된 경우에만 값이 있습니다.

### 캠페인 참여 (랜딩 URL 받기)

`joinCampaign()`은 사용자가 캠페인을 선택했을 때만 호출합니다. 호출 즉시 참여가 기록되므로 목록을 표시할 때 미리 호출하지 않습니다.

```kotlin
OracleXSDK.joinCampaign(
    campaignId = campaign.id,
    onSuccess = { landingUrl ->
        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(landingUrl)))
    },
    onError = { error ->
        if (error.code == 6002) {
            // 개인정보 수집 동의 화면 표시 → 동의 후 reset() → init(privacyConsentAgreed = true)
        }
    }
)
```

콜백은 메인 스레드에서 한 번 호출됩니다. SDK는 응답을 받을 때까지 콜백을 보관하므로, 콜백에서 `Activity`를 장시간 참조하지 않도록 합니다.

---

## 7. ProGuard

SDK의 `consumer-rules.pro`가 자동 적용됩니다. **별도 설정 불필요**.
