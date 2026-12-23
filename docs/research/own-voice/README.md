# Own voice research

Can an iPhone tell the learner's own sentences apart from the TV, a podcast or people nearby, on the phone, with no audio leaving it, and with only about 30 seconds of setup? We read the work on speaker verification, far field speech, own voice detection in hearing aids and personal voice activity detection, then picked a method that fits Intuye today and a path to a stronger one.

Checked 23 December 2026. Read it again before changing the filter, and measure it on real recordings (see the end).

## What we asked

| Question | Why it matters for Intuye |
|---|---|
| How do systems recognise who is speaking? | Ambient capture (H4) keeps every sentence it hears, including the TV's |
| What can run on the phone, all day, without a big model? | Capture can listen for hours, and the app has no speaker model yet |
| What gives away a far source like a TV? | It is usually the voice we most need to skip |
| How long does enrolment need to be, and can it improve later? | The feature list promises a 30 second setup |
| What does a mistake cost? | Skipping the learner's own sentence loses practice material, keeping the TV's adds noise and someone else's words |

## Findings

### Neural speaker embeddings are the state of the art, and they are large

Modern systems map a stretch of speech to a fixed length embedding and compare embeddings with a cosine score. The x-vector network made this the standard approach (Snyder and colleagues, ICASSP, April 2018), and ECAPA-TDNN improved it further on VoxCeleb (Desplanques, Thienpondt and Demuynck, Interspeech, October 2020). These networks have millions of parameters and are trained on thousands of speakers. They are the right long term answer, but they need a converted model in the app, and a check of battery cost over hours of listening.

### Classic spectral statistics still work in quiet rooms

Before neural embeddings, speaker verification compared the distribution of mel frequency cepstral coefficients, the short term spectral shape of the voice (Davis and Mermelstein, IEEE Transactions on Acoustics, Speech and Signal Processing, August 1980), against a model of the enrolled speaker, often a Gaussian mixture adapted from a background model (Reynolds, Quatieri and Dunn, Digital Signal Processing, January 2000). This is much weaker than a neural embedding, especially between similar voices, but it is small, fast and needs no training data, so it can ship now.

### Distance and reverberation change a voice

Speaker recognition gets clearly worse when the talker is far from the microphone in a reverberant room, which the VOiCES challenge set out to measure (Nandwana and colleagues, Interspeech, September 2019). For us that weakness is also a clue. A TV across the room reaches the phone quieter and smeared by reflections, while the learner's own voice is close and direct.

### Own voice detectors lean on the mouth being close

Hearing aids need to know when the wearer is talking, and many detectors use the fact that the wearer's mouth is much nearer the microphone than anyone else's, so their voice arrives louder and with a different spectral path. Recent work does this with a single microphone by modelling those acoustic paths (Mayuravaani, Kleijn, Lensen and Sørensen, arXiv, March 2026). A phone on a desk or in a hand is further away than a hearing aid, so loudness is a softer clue for us, but it still separates a nearby talker from a TV.

### Small personal models can gate speech recognition

Personal VAD conditions a tiny network on the enrolled speaker's embedding and labels each frame as silence, the target speaker or someone else, so speech recognition only runs for the target (Ding, Wang, Chang, Wan and Lopez Moreno, arXiv, August 2019, published at Odyssey 2020). Speaker conditioned filtering can go further and remove other voices from the audio itself (Wang and colleagues, VoiceFilter, Interspeech, September 2019). Both are good next steps once we have an embedding model, because they save battery as well as storage.

### Enrolment can be short if it keeps learning

Apple's personalised "Hey Siri" starts from a few guided phrases and then improves the speaker profile from later accepted triggers, because real use covers rooms and moods that setup can't (Apple Siri team, Machine Learning Journal, April 2018). A short setup plus learning from confirmed sentences fits our 30 second promise.

## Rules for Intuye

| Rule | Because |
|---|---|
| The voiceprint and all audio stay on the iPhone, out of backups, and are deleted with Delete my voice, sign out or account deletion | A voiceprint is biometric data, and our privacy promise is that audio never leaves the phone |
| Judge each finished sentence, not each moment | Speech recognition already tells us where a sentence starts and ends, and a sentence is long enough to judge |
| Combine who it sounds like with how loud it is | The TV is the commonest wrong voice, and it is both different and far |
| When unsure, keep | A very short sentence gives too little to judge, and losing the learner's own words costs more |
| Never throw a skip away silently | Skipped sentences stay on the phone until midnight with That was me, which keeps the sentence and teaches the filter |
| Three plain settings, Relaxed, Balanced and Strict | Rooms and voices differ, and a learner can see the effect in Skipped today |

## What we built

| Part | What it does |
|---|---|
| `IntuyeKit/VoicePrint.swift` | Turns 16 kHz audio into 10 ms frames (loudness, 12 mel cepstral coefficients, pitch), a stretch of frames into a print (cepstrum mean and spread, median pitch, loudness), and enrolment into a profile with a threshold set from leave one out scores |
| Scoring | Distance from the profile, widened for short sentences, plus a penalty when a sentence is more than 12 dB quieter than the learner was during setup |
| `LiveTranscriber` | Sends a 16 kHz copy of the microphone audio to the filter and passes each sentence's time range on |
| `OwnVoice` and `AmbientCapture` | Keep or skip each sentence, remember skips until midnight, and keep a rescued sentence with its original time |
| Capture settings | Teach Intuye your voice (read eight lines aloud), Only keep my voice, How strict, Skipped today, Teach it again, Delete my voice |

## How we checked it

Unit tests in `VoicePrintTests` run on every iPhone build with synthetic voices, a pulse train through formant filters with a different pitch, vocal tract length and spectral tilt per speaker, cut into 1.5 second sentences. In the Python prototype of the same method, the enrolled voice was kept in every sentence, including 12 dB quieter, a different synthetic voice was skipped in every sentence, and the enrolled voice played through a simulated TV across the room (20 dB quieter with reflections over 0.4 seconds) was skipped in every sentence. The tests require at least 70% kept for the enrolled voice and at most 40% and 25% kept for the other cases, leaving room for real variation.

## Limits

* Synthetic voices are far simpler than real speech. Real keep and skip rates will be lower until we measure and tune on recordings.
* Spectral statistics confuse similar voices. A housemate of the same age and sex speaking nearby will often pass.
* A phone in a pocket muffles the learner's voice and can look like a far source. Relaxed helps, and That was me teaches the filter.
* Setup is in English because capture listens in the learner's own language. A learner who mostly speaks another language around the house may need to teach it again in that language once capture supports it.

## Next steps

1. Record ten people reading and chatting with a TV and a second talker in real rooms, with the phone in hand, on a desk and in a pocket. Measure keep and skip rates for each strictness and tune the threshold and loudness allowance.
2. Convert a small speaker embedding network to Core ML and put it behind the same `VoicePrint` interface, then compare it with the classic print on those recordings.
3. Try a personal VAD on top of the embedding, so speech recognition only runs when the learner speaks and capture uses less battery.

## Sources

* Snyder, Garcia Romero, Sell, Povey and Khudanpur, [X-vectors: robust DNN embeddings for speaker recognition](https://doi.org/10.1109/ICASSP.2018.8461375), ICASSP, April 2018
* Desplanques, Thienpondt and Demuynck, [ECAPA-TDNN: emphasized channel attention, propagation and aggregation in TDNN based speaker verification](https://www.isca-archive.org/interspeech_2020/desplanques20_interspeech.html), Interspeech, October 2020 ([arXiv, May 2020](https://arxiv.org/abs/2005.07143))
* Davis and Mermelstein, [Comparison of parametric representations for monosyllabic word recognition in continuously spoken sentences](https://doi.org/10.1109/TASSP.1980.1163420), IEEE Transactions on Acoustics, Speech and Signal Processing, August 1980
* Reynolds, Quatieri and Dunn, [Speaker verification using adapted Gaussian mixture models](https://doi.org/10.1006/dspr.1999.0361), Digital Signal Processing, January 2000
* Nandwana, van Hout, Richey, McLaren, Barrios and Lawson, [The VOiCES from a Distance Challenge 2019](https://www.isca-archive.org/interspeech_2019/nandwana19_interspeech.html), Interspeech, September 2019
* Mayuravaani, Kleijn, Lensen and Sørensen, [Single microphone own voice detection based on simulated transfer functions for hearing aids](https://arxiv.org/abs/2603.02724), arXiv, March 2026
* Ding, Wang, Chang, Wan and Lopez Moreno, [Personal VAD: speaker conditioned voice activity detection](https://arxiv.org/abs/1908.04284), arXiv, August 2019, published at Odyssey 2020
* Wang, Muckenhirn, Wilson, Sridhar, Wu, Hershey, Saurous, Weiss, Jia and Lopez Moreno, [VoiceFilter: targeted voice separation by speaker conditioned spectrogram masking](https://www.isca-archive.org/interspeech_2019/wang19h_interspeech.html), Interspeech, September 2019
* Apple Siri team, [Personalized Hey Siri](https://machinelearning.apple.com/research/personalized-hey-siri), Apple Machine Learning Journal, April 2018
