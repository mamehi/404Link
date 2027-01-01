<h1><picture><source media="(prefers-color-scheme: dark)" srcset="images/logo-dark.svg"><img src="images/logo.svg" alt="404Link" height="96"></picture></h1>

맥에서 듣는 노래를 같은 네트워크의 안드로이드 허브로 보내 가사를 띄우는 메뉴 막대 앱이에요. 소리는 맥에서만 나요.
A Mac menu bar app that tells an Android hub in the same network which song plays, so that it can show the lyrics.

- 연결: 허브에 뜬 기호(♠♦♥♣) 4개를 순서대로 누르기
- 통신: OSC(Open Sound Control), UDP. 내용은 평문이고 서명으로 연결한 컴퓨터만 받아들여요 → [PROTOCOL.md](PROTOCOL.md)
- 맥의 모든 플레이어와 브라우저. 앨범 정보가 없는 것(동영상 등)은 켜야 보내요
- 영상과 노래를 같이 틀면 노래를 계속 보내요. 한 브라우저 안에서는 macOS가 하나만 알려 줘서, 그 곡이 끝까지 이어진다고 보고 보내요
- 허브의 재생·다음·이전·이동 버튼과 음량 막대로 맥을 조작
- "전체화면 가사" 버튼으로 허브 화면을 가사로 채우기
- Claude Code가 있으면 구독 사용량도 허브로 보내기(켜야 보내요). Claude Code의 `/usage`에 물어볼 뿐, 로그인 정보는 읽지도 보내지도 않아요
- 맥에서 나는 소리의 박자에 맞춰 허브의 가사가 움직이기(켜야 보내요, macOS 14.2 이상). 허브가 가사를 화면 가득 보여 줄 때만 듣고, 녹음하지 않고 세기 숫자만 보내요
- 아직 안 되는 것: Windows·Linux
- 허브 앱은 여기에 없어요. [PROTOCOL.md](PROTOCOL.md)대로 만들면 어떤 기기든 허브가 될 수 있어요

## 만들기

macOS 14 이상과 Xcode가 필요해요.

    sh mac/build.sh
    open mac/build/404Link.app

메뉴 막대에서 동작해요. 아이콘을 누르면 펼쳐지고, 우클릭하면 종료할 수 있어요. 처음 켜면 macOS가 로컬 네트워크 접근을 물어봐요. 허용해야 허브를 찾을 수 있어요.

아이콘은 Icon Composer로 만든 `mac/AppIcon.icon`이에요. 고친 뒤 다시 빌드하면 바뀌어요.

## 개인정보

곡 정보와 켜 둔 경우 Claude 사용량은 같은 네트워크에 있는 연결한 허브로만 보내요. 404Link가 외부 서버로 보내는 것은 없어요. 암호화하지 않으니 같은 네트워크에 있는 사람은 곡 제목을 볼 수 있어요.

## 라이선스

Copyright (C) 2027 mamehi. [GNU GPL 3.0](LICENSE) 또는 그 이후 버전. 어떤 보증도 없어요.
404Link라는 이름과 로고(`images`, `mac/AppIcon.icon`)는 여기에 들어가지 않아요. 고친 것을 배포할 때는 다른 이름과 로고를 써 주세요.

- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter): 재생 정보 읽기. BSD 3-Clause, Jonas van den Berg와 기여자들 ([전문](mac/mediaremote-adapter/LICENSE))
- [Material Design Icons](https://github.com/Templarian/MaterialDesign): 기호 그림. Apache 2.0 ([전문](licenses/Material-Design-Icons-Apache-2.0.txt))
- [SUITE](https://github.com/sun-typeface/SUITE): 글꼴. OFL 1.1 ([전문](licenses/SUITE-OFL-1.1.txt))
