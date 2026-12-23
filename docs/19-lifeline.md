# Live lifeline

The lifeline (R4) helps in a real conversation. With it on and earbuds in, the learner whispers "how do I say receipt?" in their own language and hears the answer in the language they're learning, quietly, a moment later.

## How it works

1. **Listen.** Say, then the earbuds icon, then Start listening (or "Start the lifeline in Intuye" with Siri, Shortcuts or the Action Button). Speech becomes text on the phone, as everywhere else in Intuye. It borrows the microphone from ambient capture and gives it back when it stops.
2. **Spot the request.** `LifelineTrigger` in IntuyeKit looks for a sentence that opens with "how do I say", "how do you say", "how to say", "what's the word for" or "what's … in <language>", perhaps after a filler like "hmm", and takes the phrase that follows (ten words at most). "I don't know how to say no" doesn't count, because the request has to open the sentence.
3. **Answer fast.** A phrase saved in the phrasebook is spoken at once. Otherwise Apple's on-device model (when Apple Intelligence is on and the language is supported) and the coach are asked together, and the first answer is spoken. The coach is always asked when online, with `source: "lifeline"`, so the phrase is stored as a sentence and its words come back in reviews.
4. **Speak.** The answer plays through the current route, so with earbuds connected only the learner hears it. The audio session allows Bluetooth hands-free for the earbud microphone and A2DP for playback.

The screen lists what was asked, the answer, how long it took and where it came from.

## The latency budget

The target is under 1.5 seconds from the end of the request to the answer starting. Gaps between turns in conversation are usually about 200 milliseconds across languages (Stivers and colleagues, PNAS, June 2009), so a lifeline answer will always be a noticeable pause. A short filler ("um, wait") covers about a second and a half without breaking the conversation, which is why the phone's own model and the phrasebook come first and the coach races them.

## Limits

* Whispered speech is harder to recognise than normal speech. A low voice close to the earbuds works better than a true whisper.
* The trigger phrases are English, because the lifeline listens in the learner's own language, which is English for now.
* Leaving the lifeline screen stops listening. Locking the phone doesn't.
* Only the analytics event `lifeline_used` is sent, with which source answered first. The phrase itself goes to the coach like any Say request.
