<img src="App/Assets.xcassets/AppIcon.appiconset/icon.png" width="64" height="64" alt="LIBRARY 앱 아이콘">

# Library-Note-App

**LIBRARY**는 PDF 교재에 쓴 손글씨와 짧은 메모를 한곳에 모으는 개인 서재입니다. Windows에서 올려 둔 교재를 iPad로 펼쳐 문제를 풀고, 이동 중에 떠오른 질문은 iPhone에 적어 두세요. 다시 PC를 열면 교재 위의 풀이와 질문을 함께 복습할 수 있습니다.

[기기별 설치 안내](사용법.md) · [iPhone·iPad 빌드 및 다운로드](https://github.com/junseongwoo/Library-Note-App/actions/workflows/ios-device.yml)

## 기기마다 이렇게 씁니다

| 기기 | 공부할 때 |
| --- | --- |
| **Windows PC** | 개인 서재 서버를 실행하고 웹에서 교재 PDF를 올립니다. 동기화된 메모를 편집하거나 iPad에서 쓴 풀이를 확인합니다. |
| **iPad** | 교재를 화면에 펼치고 Apple Pencil로 여백에 씁니다. **필기** 모드는 펜 입력을 받고, **이동** 모드에서는 손가락으로 페이지를 확대하거나 옮깁니다. |
| **iPhone** | **새 메모**를 눌러 질문이나 복습할 내용을 적습니다. 제목과 본문으로 예전 메모를 검색할 수 있습니다. |

교재 밖에 풀이를 더 쓸 때는 iPad 서재의 **펜촉**을 누르세요. 식이나 그래프에는 모눈, 강의 내용을 질문과 요약으로 나눌 때는 코넬 용지를 쓸 수 있습니다. 줄노트, 무지, 도트도 지원합니다.

## 무료로 쓸 수 있나요?

네. 내 Windows PC에 교재를 보관하고, iPad와 iPhone을 Tailscale 무료 개인 요금제로 연결합니다. 이 공개 저장소에서는 GitHub의 기본 Mac으로 설치 파일을 무료로 만들 수 있습니다. 별도 서버 대여료는 없고, PC의 전기와 인터넷은 사용합니다. [Tailscale 개인 요금](https://tailscale.com/pricing) · [GitHub 빌드 요금](https://docs.github.com/en/actions/concepts/billing-and-usage)

**기한 없이 쓰려면** Safari에서 개인 서재 주소를 열고 **공유 → 홈 화면에 추가**를 누르세요. 웹앱에서는 필요한 만큼 교재를 읽고, 수업 전에는 문서 메뉴에서 한 권 전체를 오프라인으로 보관할 수 있습니다. 네이티브 앱에서는 Apple Pencil로 필기하고 펜을 뗀 뒤 두 손가락으로 화면을 옮기거나 확대할 수 있습니다. 무료 Apple 계정의 네이티브 앱은 7일마다 갱신하며, AltStore에서 자동 갱신을 설정할 수 있습니다. [설정 순서](사용법.md) · [AltStore 갱신 안내](https://faq.altstore.io/altstore-classic/your-altstore)

## 처음 설치할 때

Windows PC와 iOS·iPadOS 17 이상 기기를 준비하세요. PC에 있는 LIBRARY 서재를 먼저 켜고, iPad와 iPhone에 앱을 한 번씩 설치합니다. 다음부터는 홈 화면의 **LIBRARY** 아이콘을 눌러 쓰면 됩니다. [Windows에서 시작하는 설치 안내](사용법.md)

## 저장과 동기화

| 궁금한 점 | 실제 동작 |
| --- | --- |
| 300MB 교재를 열 때마다 다시 받나요? | 네이티브 앱은 처음에 원본을 한 번 받습니다. 웹앱은 필요한 부분부터 받아 읽고, 전체 교재가 필요할 때 **이 기기에 오프라인 보관**을 선택합니다. 두 방식 모두 필기할 때는 변경된 필기 데이터를 전송합니다. |
| PC가 꺼져 있어도 공부할 수 있나요? | 기기에 받아 둔 교재는 오프라인에서도 열고 필기할 수 있습니다. 메모와 필기를 먼저 기기에 저장하고, PC와 다시 연결된 상태에서 앱을 열면 밀린 변경을 보냅니다. **⋯ → 지금 동기화**로 바로 요청할 수도 있습니다. |
| 두 기기에서 동시에 고치면 어떻게 되나요? | 서로 다른 PDF 페이지의 필기는 합칩니다. 같은 메모 본문을 서로 다르게 고친 경우에는 **(기기 수정본)**을 따로 보관해 두 내용을 확인할 수 있습니다. |
| 개인 교재와 메모는 어디에 있나요? | 자료는 Windows의 개인 서재와 사용한 기기에 보관합니다. 기기 간 동기화는 Tailscale을 통해 PC에 직접 연결합니다. GitHub는 앱 소스 보관과 설치 파일 빌드에 사용합니다. |

## 소스 살펴보기

메모 화면은 SwiftUI로, PDF 표시와 필기 입력은 PDFKit과 PencilKit으로 구현했습니다. Mac에서 개발하려면 Xcode 16 이상에서 [LIBRARY.xcodeproj](LIBRARY.xcodeproj)를 엽니다.

- [서재와 메모 화면](App/LibraryApp.swift)에서 검색, 메모 편집, PDF 가져오기 흐름을 볼 수 있습니다.
- [PDF 필기 화면](App/WritingController.swift)에서 페이지 이동, 펜 도구, 필기 저장을 처리합니다.
- [기기 저장소](App/Vault.swift)에서 오프라인 변경을 보관하고, [동기화 로직](App/SyncPlan.js)에서 다른 기기의 수정과 합칩니다.
