# 404Link protocol

A computer tells a hub (an Android screen in the same network) which song it plays. The hub shows it with its lyrics and sends its
buttons back. Everything is [Open Sound Control 1.0](https://opensoundcontrol.stanford.edu/spec-1_0.html) over UDP, one message per
packet, no bundles. Any OSC program can read the messages; only a paired one can write them.

- The hub listens on port **6974** (use IPv4: over IPv6 it may answer from another of its addresses) and announces itself by mDNS as `_osc._udp` with the TXT record `hub=1`.
- Types: `i` int32, `h` int64, `f` float32, `s` string (UTF-8), `b` blob. Times are milliseconds unless said otherwise.
- `HMAC(key, a, b…)` is HMAC-SHA256 over the parts one after the other. Public keys are P-256 in DER (SubjectPublicKeyInfo).

## Signed messages

After pairing every message carries two more values at its end: a count (`h`) that goes up with every message of that side, and a
blob of 16 bytes: the first half of `HMAC(key, packet)`, over the packet up to and without this blob and its length (4 + 16 bytes). A
receiver drops a message whose signature is wrong or whose count is not higher than the last one.

Titles are **not encrypted**. Don't use this for anything that others in the network must not read.

## Pairing

The hub shows a code of four suits out of `♠♦♥♣` for two minutes. It takes one computer, and 3 tries.
Packets get lost, so a computer sends `start` and `enter` again until there is an answer; the hub counts the same `enter` once and gives the same answer.

| Message | From | Values |
|---|---|---|
| `/hub/pair/start` | computer | |
| `/hub/pair/key` | hub | its public key `b` |
| `/hub/pair/enter` | computer | its public key `b`, its id `s` (a UUID), its name `s`, proof `b` |
| `/hub/pair/done` | hub | proof `b` |
| `/hub/pair/wrong` | hub | tries left `i` |
| `/hub/pair/closed` | hub | no code is shown now |

    shared   = ECDH (P-256)
    pairKey  = HMAC(shared, "hub pair", hub's public key, computer's public key)
    proof    = HMAC(pairKey, "computer" or "hub", code)
    key      = HMAC(pairKey, "key", code)          kept by both

Known limit: somebody who can change packets in the network at the very moment of pairing can try all codes and get in between. A guess from outside has a chance of 3 in 256 while a code is shown.

## Session

| Message | From | Values | Signed with |
|---|---|---|---|
| `/hub/hello` | computer | id `s`, 16 random bytes `b` | `key`, count 0 |
| `/hub/welcome` | hub | 16 random bytes `b`, those of the hello `b` | `key`, count 0 |
| `/hub/stranger` | hub | the id is not paired (any more) | – |
| `/hub/again` | hub | there is no session, say hello again | – |

    session     = HMAC(key, "session", computer's bytes, hub's bytes)
    to the hub  = HMAC(session, "to hub")
    to computer = HMAC(session, "to computer")

The session counts from the computer's first signed message on. The computer forgets it after 8 s of silence, the hub after 16 s.

| Message | From | Values |
|---|---|---|
| `/hub/alive` | computer | every 2 s; the hub answers with the same |
| `/hub/song` | computer | title `s`, artist `s`, album `s`, length `i`, cover id `i` (0: none), buttons `s` (of `seek,next,previous`) |
| `/hub/place` | computer | `playing` or `paused` `s`, speed `f`, place in the song `i`, volume of the computer `i` (0 to 100, -1: it can't be changed; older computers leave it out); on every change and every 2 s |
| `/hub/quiet` | computer | nothing plays |
| `/hub/lyrics` | computer | show the lyrics over the whole screen |
| `/hub/usage` | computer | how much of an AI subscription is used: its name `s`, requests in the last day `i`, how many limits `i` (at most 6), then for each `session` or `week` `s`, model `s` (empty: all), percent `i`, end in seconds since 1970 `i` |
| `/hub/usage/share` | computer | after `/hub/usage`, for the last day and the last week, what it was used for (approximate, the shares overlap): `day` or `week` `s`, requests `i`, sessions `i`, how many habits `i` (at most 6), then for each percent `i`, name `s` and note `s` (both as Claude Code words them), how many users `i` (at most 6), then for each percent `i`, name `s` and kind `s` (such as `MCP servers`) |
| `/hub/computer` | computer | every 2 s, how busy it is: its name `s`, CPU in percent `i`, GPU in percent `i` (-1: unknown), memory in use and in all in MB `i` `i`, disk in use and in all in GB `i` `i`, received and sent in KB a second `i` `i`, fast and efficient cores `i` `i` (0 efficient ones: all alike), GPU cores `i` (0: unknown), read from and written to the drives in KB a second `i` `i` (older computers leave them out) |
| `/hub/apps` | computer | the apps and controls that were chosen there for the home screen of the hub, on every change and every 10 s: how many `i` (at most 18), then for each its key `i`, name `s` and icon id `i` (0: none). Controls have the keys 1 mute, 2 mute the microphone, 3 lock the screen, 4 sleep, 5 show the desktop, 6 choose where the sound comes out |
| `/hub/controls` | computer | with a control among them, every 2 s and after each use: muted `i`, microphone muted `i` (1, 0, or -1: it can't be), key of the output that is used `i`, how many outputs `i` (at most 10), then for each its key `i` and name `s` |
| `/hub/app/need` | hub | icon id `i`, first missing piece `i` |
| `/hub/app/icon` | computer | icon id `i`, piece `i`, number of pieces `i`, up to 1200 bytes of the PNG `b` (at most 50 pieces, 96 px) |
| `/hub/app/open` | hub | open the app or use the control with this key `i`; the number of this press `i`; for control 6 the key of the output, otherwise 0 `i`. The hub sends it three times, the computer does it once, and only what it told of |
| `/hub/sound/need` | hub | every 2 s while it shows the sound |
| `/hub/sound` | computer | about 20 times a second until 6 s after the last need: strength of the deepest pitches (40 to 190 Hz) `f` (0 to 128), loudness of 24 bands from deep to high `b` (a byte each, 0 to 100) |
| `/hub/backup` | hub | a locked backup to keep, every 2 s until it is kept (at most 15 times): its name `s`, and where the computer gets it with HTTP from the address of the hub: port `i`, path `s` (hex digits, for this file only); size in bytes `i` (at most 64 MB), its SHA-256 `b` |
| `/hub/backup/kept` | computer | the backup with this name `s` is kept; the computer has the last 7 of each hub |
| `/hub/backup/list` | hub | ask for the backups that are kept |
| `/hub/backup/all` | computer | how many `i` (at most 14), then the name of each `s`, the newest first |
| `/hub/backup/give` | hub | bring back the backup with this name `s`: the computer sends it with HTTP POST to the hub, port `i`, path `s` |
| `/hub/bye` | computer | |
| `/hub/song/need` | hub | send song and place again |
| `/hub/cover/need` | hub | cover id `i`, first missing piece `i` |
| `/hub/cover` | computer | cover id `i`, piece `i`, number of pieces `i`, up to 1200 bytes of the JPEG `b` (at most 500 pieces, 1280 px) |
| `/hub/do` | hub | `play`, `pause`, `next`, `previous`, `seek` or `volume` `s`, where to `i` (only for `seek`) or how loud (only for `volume`, 0 to 100) |
