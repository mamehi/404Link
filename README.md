<h1><picture><source media="(prefers-color-scheme: dark)" srcset="images/logo-dark.svg"><img src="images/logo.svg" alt="404Link" height="96"></picture></h1>

맥에서 듣는 노래를 같은 네트워크의 안드로이드 허브로 보내 가사를 띄우는 메뉴 막대 앱이에요. 소리는 맥에서만 나요.
A Mac menu bar app that tells an Android hub in the same network which song plays, so that it can show the lyrics.

- 연결: 허브에 뜬 기호(♠♦♥♣) 4개를 순서대로 누르기
- 통신: OSC(Open Sound Control), UDP. 내용은 평문이고 서명으로 연결한 컴퓨터만 받아들여요 → [PROTOCOL.md](PROTOCOL.md)
- 맥의 모든 플레이어와 브라우저. 앨범 정보가 없는 것(동영상 등)은 켜야 보내요
- 허브의 재생·다음·이전·이동 버튼으로 맥을 조작
- 아직 안 되는 것: Windows·Linux

## 만들기

macOS 14 이상과 Xcode가 필요해요.

    sh mac/build.sh
    open mac/build/404Link.app

처음 켜면 macOS가 로컬 네트워크 접근을 물어봐요. 허용해야 허브를 찾을 수 있어요.

아이콘은 Icon Composer로 만든 `mac/AppIcon.icon`이에요. 고친 뒤 다시 빌드하면 바뀌어요.

## 다른 사람의 코드

재생 정보는 [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)(BSD 3-Clause, Jonas van den Berg와 기여자들)로 읽어요. `mac/mediaremote-adapter`에 라이선스와 함께 들어 있어요. 기호 그림은 [Material Design Icons](https://github.com/Templarian/MaterialDesign)(Apache 2.0)의 것이에요.
