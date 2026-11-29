# Souffleur for Windows (beta)

The Windows version of Souffleur. It reads the same content folder as the Mac version (profile, packs, base, instructions, interface texts), so everything in `docs/FORMATS.md` and `SETUP-WITH-AI.md` applies.

**Beta: not yet tested on a Windows PC.** The packs, search, prompter, AI link and summary were tested on a Mac. Audio capture, live transcription and the Teams reader are written for Windows but have not run on one yet. If you try it, please open an issue with what worked and what did not.

## Requirements

- Windows 10 or 11.
- Python 3.10 or later from python.org (tick "Add python.exe to PATH" and keep the "tcl/tk" option).
- About 1 GB of disk for the transcription model, downloaded on first use.
- Optional: an AI command-line tool, logged in, that accepts `-p` with stream-json input and output. Put its command in `commande_ia:` in `profil.txt`. Without it, listening, search and the prompter still work.

## Install

```bat
git clone https://github.com/thomasvgnr/souffleur.git
cd souffleur\windows
installer.bat
souffleur.bat
```

`installer.bat` creates a Python environment in `windows\.venv`, installs the dependencies and creates `Documents\Souffleur` from `modele\`. Then set it up with your AI as described in `SETUP-WITH-AI.md`, using `verifier.bat` instead of `souffleur-check`:

```bat
verifier.bat --profil
verifier.bat %USERPROFILE%\Documents\Souffleur\missions\client.md --eval tests.tsv
```

## How it differs from the Mac version

| | Mac | Windows |
| --- | --- | --- |
| Window | Island around the notch | Black band at the top of the screen, drag it by its top bar |
| Transcription | Apple speech engines | Whisper (faster-whisper), on the PC |
| Second language | A second engine listens to it | Whisper detects it per sentence |
| Who is speaking | Teams via macOS accessibility | Teams via UI Automation (optional, live captions on) |
| Search | Words plus an Apple meaning model | Words only, so variants (`variantes.tsv`) matter more |
| Live translation | Apple translation | Not available; packs still show your language under the answer |
| Call detection | Offers to listen when the mic is taken | You start the call yourself |

Profile settings specific to Windows: `whisper:` (model size: `tiny`, `base`, `small` by default, `medium`, `large-v3`) and `whisper_appareil:` (`auto`, `cpu`, `cuda`). On a laptop without a graphics card, `small` gives about one to three seconds of delay; `base` is faster and less accurate.

## Privacy

Same rules as on the Mac. Audio and transcription stay on the PC; nothing is written to disk except the summary. Starting a call "with the AI" asks you to confirm that participants were told, every time.
