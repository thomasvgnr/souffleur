# Design notes

The choices behind Souffleur, and why. Measurements were made on the author's MacBook during real and rehearsed calls in late 2026.

**A Mac app, not a web page.** It needs a window above the meeting app even in full screen, clicks that work while the meeting app has focus, and access to the Mac's audio. A web page can do none of the three.

**Listen to the Mac's audio rather than join the meeting.** A note-taking bot shows up as a participant, depends on the client's meeting rules and sends the audio to a third party. A Teams app or a Graph media bot is controlled by the organiser's tenant. Capturing the Mac's audio and transcribing it locally works with Teams, Zoom, Meet or a browser, and adds nothing to the meeting.

**Three independent layers.** The answer packs and their search work alone. Listening adds itself on top. The AI adds itself on top of that. If a layer fails, the ones below keep working.

**Nothing leaves the Mac without an explicit choice.** Transcription and search are local. The AI is chosen per call with "With the AI", and the app reminds you to tell the participants. Mission packs are `ia: non` by default.

**The raw transcript is not kept.** It stays in memory for the summary, then disappears. Only the summary is written.

**Listening never starts on its own.** The app notices when another app takes the microphone and offers to listen. Recording everyone silently is the one automation left out on purpose: it is also the riskiest legally.

**The AI does not replace the packs.** It first picks a verified answer (AFFICHER). When it writes one (DIRE), any number absent from the base is flagged in yellow before you read it.

**A large model at low effort.** In a continuous session with the base loaded, it gave the first word in about half a second and a full answer in about a second, faster and more accurate than smaller models in the same setup. The model is a profile setting.

**Without the AI, nothing opens on its own.** The app offers three numbered answers and you choose. Opening the first one automatically was wrong about one time in fifteen.

**Everything shown is meant to be said.** Sentences of fourteen words at most, one idea each, active voice, common words. The AI follows the rule live; `outils/oral.py` measures it in the packs.

**Numbers are read in words, digits in brackets.** "eleven percent (11%)", "the eighth of January (8 January)". The conversion happens only on screen; the check for invented figures uses the original text. Codes such as ISO 27001 stay as they are. French and English only.

**Prompter layout.** One sentence per block, lines broken only at conjunctions (and, but, so, because…), never before a preposition or inside brackets: a break in the middle of a phrase made the voice stop. Left-aligned column centred under the camera. Nouns and numbers in bold to guide the stress. Linking words greyed out, so you can say or skip them. An optional opener in grey italics. The end of each answer is marked clearly, because the reader always expects one more sentence.

**One colour per meaning.** White for what you say, every other sentence in very pale blue to see where sentences start and end. Grey for what is optional or not read aloud. Yellow for notes to you. Green for the others and listening. Blue for the AI. Red for STOP and "I'm stuck".

**No animated effects during a call.** Blurs, morphing text, shadows and pulsing icons blocked the main thread for up to 35 seconds while listening. Without them, no freeze. In trial mode a watchdog logs any block longer than 0.7 s.

**The island stays open for the whole call,** and hints stay until the end: one per topic, the latest visible, the others behind "See all". They end up in the summary.

**Saving the subscription quota.** Each AI turn re-reads the whole session. Sentences that ask nothing wait in reserve and leave with the next question, or after a minute; only a question mark, a question word at the start, your name or a request for clarification goes out at once. The session is replaced by a fresh one, with a short recap, past 110 k tokens of context.
