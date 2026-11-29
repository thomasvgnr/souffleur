# Souffleur

A live prompter for video calls, on Mac and Windows (beta). Souffleur listens to the call on your machine, finds the right answer in your own notes, and shows it in a black island around the notch, right under the camera. With an AI switched on, it also drafts answers live, suggests questions to ask, stops you when you say something wrong, and writes the meeting summary at the end.

It was built for one person who does client calls in a second language. This repository is the generic version: your context, your languages and your answers live in a folder of plain text files, and the idea is that your own AI assistant fills that folder with you.

*Version française plus bas.*

## What it does

- Transcribes the call locally with Apple's speech engines (the Mac's audio for the others, your microphone for you). Nothing is recorded.
- Searches your answer packs as people speak and offers up to three answers. One click opens one on the prompter.
- With the AI: answers each question addressed to you in two or three short spoken sentences, built only from your base. Keeps hints for later, suggests questions, flags weak points, and shows a red STOP if you invent a fact or make a promise.
- Reads Microsoft Teams through macOS accessibility to know who is speaking (optional, needs Teams live captions).
- Shows technical terms the others use with a one-line definition, and a live translation into your language.
- Writes a meeting summary at the end of the call (decisions, actions, your commitments, a follow-up email) into your content folder.

## Requirements

This section is for the Mac. For Windows, see [`windows/README.md`](windows/README.md): same content folder, same packs, Whisper for transcription, not yet tested on a real PC.


- macOS 26 or later, Apple Silicon. A MacBook with a notch looks best; other screens get a small island at the top.
- Swift 6 (Xcode or the Command Line Tools: `xcode-select --install`).
- For the AI features: an AI command-line tool, installed and logged in, that accepts `-p` with stream-json input and output. Put its command in `commande_ia:` in `profil.txt`. Souffleur runs it in the background with your own subscription, so there is no API key to set. Without it, local listening and search still work.

## Install

```sh
git clone https://github.com/thomasvgnr/souffleur.git
cd souffleur
./build.sh
open ~/Applications/Souffleur.app
```

On first launch Souffleur creates `~/Documents/Souffleur` from the `modele/` folder. macOS will ask for microphone, speech recognition and screen audio access. For "who is speaking", allow Souffleur in System Settings, Privacy, Accessibility, and turn on live captions in Teams.

The check tool is built next to the app:

```sh
.build/release/souffleur-check --aide       # list of commands
.build/release/souffleur-check --profil     # what Souffleur read from your profile
.build/release/souffleur-check              # check your answer packs
```

## Set it up with your AI

Open this folder in your coding assistant and say:

> Read SETUP-WITH-AI.md and set up Souffleur for me.

The assistant will interview you (name, languages, job, what you answer and what your teammates answer, the client of your next call), then write your profile, your answer packs in both your languages, your base of facts, the word lists for your language if it is not French or English, and a translation of the interface. It checks everything with `souffleur-check` before handing over. `SETUP-WITH-AI.md` holds the full procedure, `docs/FORMATS.md` the file formats.

You can also do it by hand: everything is plain text in `~/Documents/Souffleur`.

## Your content folder

```
~/Documents/Souffleur/
├── profil.txt            who you are, your two languages, what you own in a call
├── consignes/            the AI's instructions (live and summary), with {{variables}}
├── arbre/                your answer packs, one .md file per topic, plus definitions and pronunciation
├── missions/             one pack per client or project, chosen in the app before the call
├── verbatims/            the base the AI reads: facts about you, and one file per mission
├── langues/              word lists for languages other than French and English
├── interface/            translations of the interface
└── comptes-rendus/       meeting summaries, written at the end of each call
```

Another location: `SOUFFLEUR_DOSSIER=/path` for the check tool, or `defaults write local.souffleur dossier /path` for the app.

## Languages

Two languages: yours (`langue:`) and your interlocutors' (`langue_call:`), as ISO codes. Packs carry both (`q fr:` / `q en:`, or `q de:` / `q en:`). If both are the same, packs need only one. French and English word lists are built in. Any other language needs a `langues/<code>.txt` file (see `modele/langues/es.txt`) and, for the interface, `interface/<code>.txt`. Speech recognition, translation and the meaning-based search depend on what Apple supports for that language. Numbers are spelled out on the prompter in French and English only.

## Privacy and consent

- Listening never starts on its own. The app offers to listen when another app takes the microphone.
- The raw transcript stays in memory and is dropped after the summary. Only the summary is written to disk.
- "Without the AI" keeps everything on the Mac. "With the AI" sends what is said to your AI provider. Tell the participants, check what your contract with the client allows, and turn off model training on your account.
- A mission pack is `ia: non` by default, so its answers are not sent to the AI unless you say so.
- Recording or transcribing people without telling them is illegal in many places. The `conversation` pack has a sentence for announcing it.

## Limits

- AI usage counts against your subscription's 5-hour window, shared with your other uses. A long call with a large base can use a good part of it; the island shows a gauge.
- "Who is speaking" reads Teams only. With Zoom or Meet, everyone else is just "the call".
- The answers are only as good as your base. The AI is told never to invent a figure, a client or an experience, and any number it writes that is not in your base is flagged in yellow. Read before you speak.
- The code and its comments are in French.

## License

MIT, see `LICENSE`.

---

## En français

Souffleur est un prompteur de call pour Mac, et pour Windows en bêta (dossier `windows/`, transcription par Whisper, pas encore essayé sur un vrai PC). Il écoute la réunion sur ta machine, retrouve la réponse dans tes propres fiches et l'affiche dans une île noire autour de l'encoche, sous la caméra. Avec une IA, il rédige les réponses en direct, propose des questions à poser, t'arrête si tu dis une erreur et écrit le compte rendu à la fin.

Installation : `./build.sh` puis `open ~/Applications/Souffleur.app`. Pour le régler, ouvre le dossier dans ton assistant de code et demande : « Lis SETUP-WITH-AI.md et configure Souffleur pour moi. » Ton contenu vit dans `~/Documents/Souffleur`, en fichiers texte. Le code est commenté en français.
