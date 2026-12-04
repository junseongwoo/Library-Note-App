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

## Mac 없이 시작하기

iOS·iPadOS 17 이상과 **별도로 실행 중인 Windows용 LIBRARY 서버**가 필요합니다. 이 저장소에는 iPad와 iPhone에 설치하는 네이티브 앱이 들어 있습니다.

1. **설치 파일 받기.** 위 빌드 목록에서 초록색 체크가 있는 실행을 여세요. GitHub에 로그인한 뒤 **Artifacts → LIBRARY-device**를 내려받고 압축을 풀면 `LIBRARY.ipa`가 나옵니다.
2. **기기에 설치하기.** Windows의 AltServer로 기기에 AltStore Classic을 설치합니다. 기기에서 **AltStore Classic → My Apps → ＋**를 눌러 IPA를 선택하면 본인의 Apple 계정으로 앱을 서명합니다. [AltStore Windows 설치 안내](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)
3. **개인 서재 연결하기.** PC와 기기를 같은 Tailscale 계정에 연결하세요. PC 서재의 **⋯ → 기기 연결**에서 복사한 HTTPS 주소를 앱 첫 화면에 한 번 입력하면, 다음부터는 홈 화면의 **LIBRARY** 아이콘으로 엽니다.

## 저장과 동기화

| 궁금한 점 | 실제 동작 |
| --- | --- |
| 300MB 교재를 열 때마다 다시 받나요? | 기기마다 처음 열 때 원본을 한 번 내려받습니다. 다음에는 기기에 저장된 사본을 열고, 필기할 때는 변경된 필기 데이터를 전송합니다. |
| PC가 꺼져 있어도 공부할 수 있나요? | 기기에 받아 둔 교재는 오프라인에서도 열고 필기할 수 있습니다. 메모와 필기를 먼저 기기에 저장하고, PC와 다시 연결된 상태에서 앱을 열면 밀린 변경을 보냅니다. **⋯ → 지금 동기화**로 바로 요청할 수도 있습니다. |
| 두 기기에서 동시에 고치면 어떻게 되나요? | 서로 다른 PDF 페이지의 필기는 합칩니다. 같은 메모 본문을 서로 다르게 고친 경우에는 **(기기 수정본)**을 따로 보관해 두 내용을 확인할 수 있습니다. |
| 개인 교재와 메모는 어디에 있나요? | 자료는 Windows의 개인 서재와 사용한 기기에 보관합니다. 기기 간 동기화는 Tailscale을 통해 PC에 직접 연결합니다. GitHub는 앱 소스 보관과 설치 파일 빌드에 사용합니다. |

## 소스 살펴보기

메모 화면은 SwiftUI로, PDF 표시와 필기 입력은 PDFKit과 PencilKit으로 구현했습니다. Mac에서 개발하려면 Xcode 16 이상에서 [LIBRARY.xcodeproj](LIBRARY.xcodeproj)를 엽니다.

- [서재와 메모 화면](App/LibraryApp.swift)에서 검색, 메모 편집, PDF 가져오기 흐름을 볼 수 있습니다.
- [PDF 필기 화면](App/WritingController.swift)에서 페이지 이동, 펜 도구, 필기 저장을 처리합니다.
- [기기 저장소](App/Vault.swift)에서 오프라인 변경을 보관하고, [동기화 로직](App/SyncPlan.js)에서 다른 기기의 수정과 합칩니다.
