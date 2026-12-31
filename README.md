# 404Link

맥에서 듣는 노래를 같은 네트워크의 안드로이드 허브로 보내 가사를 띄우는 메뉴 막대 앱이에요. 소리는 맥에서만 나요.
A Mac menu bar app that tells an Android hub in the same network which song plays, so that it can show the lyrics.

- 연결: 허브에 뜬 숫자 6개를 입력하거나 카드 무늬(♠♥♦♣) 4개를 순서대로 누르기
- 통신: OSC(Open Sound Control), UDP. 내용은 평문이고 서명으로 연결한 컴퓨터만 받아들여요 → [PROTOCOL.md](PROTOCOL.md)
- 지금 되는 플레이어: Apple Music, Spotify (제목·가수·재생 상태)
- 아직 안 되는 것: 브라우저 재생, 앨범 표지, 허브에서 맥 조작, Windows·Linux

## 만들기

macOS 14 이상과 Xcode가 필요해요.

    sh mac/build.sh
    open mac/build/404Link.app

처음 켜면 macOS가 로컬 네트워크 접근을 물어봐요. 허용해야 허브를 찾을 수 있어요.

아이콘은 Icon Composer로 만든 `mac/AppIcon.icon`이에요. 고친 뒤 다시 빌드하면 바뀌어요.
