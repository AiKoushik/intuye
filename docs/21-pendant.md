# Pendant microphone

Ambient capture (H4) can listen through a Bluetooth pendant instead of the iPhone's microphone (H10), so it hears the learner clearly with the phone in a pocket or on a desk. It works with Omi and other pendants that use the same Bluetooth LE audio service.

## Using it

Settings, Capture and privacy, Pendant, Connect a pendant. Intuye lists pendants nearby, connects to the one you tap, and remembers it, so it reconnects by itself when the pendant comes back in range or the app starts. Disconnect forgets it.

While the pendant streams, capture listens through it and the capture bar says so. If it disconnects, capture switches back to the iPhone's microphone.

## How it works

| Step | Where |
|---|---|
| Scan for the audio service `19B10000-E8F2-537E-4F6C-D104768A1214`, connect, read the codec, subscribe to audio | `Services/PendantMic.swift` (CoreBluetooth) |
| Put notification fragments back into frames: `[packet number, 2 bytes][index, 1 byte][payload]` | `PendantPacketAssembler` in IntuyeKit |
| Decode PCM 16-bit and mu-law in Swift, Opus with the system's decoder | `PendantDecoder` and `PendantStreamDecoder` |
| Feed Float32 buffers to the same on-device transcriber capture uses | `ExternalAudio` in `LiveTranscriber.swift` |

Codec ids: 0 is PCM 16-bit at 16 kHz, 1 is PCM 16-bit at 8 kHz (old firmware), 10 and 11 are mu-law at 16 and 8 kHz, 20 and 21 are Opus at 16 kHz with 10 or 20 ms frames. The protocol is described at docs.omi.me.

The app declares the `bluetooth-central` background mode, so the pendant keeps streaming while the phone is locked.

## Privacy

Pendant audio is handled exactly like the iPhone's microphone: turned into text on the phone, never stored or sent. Never-record places and Forget last 10 minutes apply too.

## Limits

* The own-voice filter (H6) learned your voice through the phone's microphone, so it doesn't check pendant audio yet. A pendant on your chest favours your voice anyway, but it hears people close to you too. Teaching the filter through the pendant is the next step.
* Tested against the protocol, not yet with a pendant in hand.
