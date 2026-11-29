# Setting up Souffleur for someone: instructions for an AI assistant

You are helping a person set up Souffleur, a live call prompter for macOS. Everything personal lives in their content folder as plain text; you never need to change the Swift code. File formats are in `docs/FORMATS.md`. Read it before writing anything.

Work in this order and keep the person in the loop. Ask your questions in their language.

## 1. Build and create the content folder

On Windows, follow `windows/README.md` instead: run `windows\installer.bat`, and use `windows\verifier.bat` wherever this guide says `.build/release/souffleur-check` (same options, `--ia` included). Windows-only profile keys: `whisper:` and `whisper_appareil:`.


```sh
./build.sh
.build/release/souffleur-check --init
.build/release/souffleur-check --profil
```

`--init` copies `modele/` to `~/Documents/Souffleur` without overwriting anything. If the person wants another location, set `SOUFFLEUR_DOSSIER` for the check tool and `defaults write local.souffleur dossier <path>` for the app.

Before installing anything else (Xcode tools, an AI command-line tool), ask. If the person wants the live AI, find which command-line tool their subscription offers that accepts `-p` with stream-json, and put its command in `commande_ia:`.

## 2. Interview

Ask, one topic at a time:

1. Full name as it appears in Teams or Zoom, and first name.
2. Their own language, and the language of their calls. Region if it matters for speech (British or American English, Brazilian or European Portuguese).
3. Their job in one line, and what people ask them about in calls.
4. Who is usually on their side of the call, and what those people answer (price, contract, planning, sales).
5. The topics where they would like to be prompted to step in.
6. Their real background: degrees with dates, years of experience, projects they can talk about, what they never claim. Only facts they confirm.
7. The next call: client, participants and roles, the goal, what has been sent or signed, the questions they expect, the questions they want to ask, and the weak points they must not reveal.
8. Whether they will use the AI live, and whether their client contract allows sending call content to a third party.

## 3. Write the files

- `profil.txt`: fill every key from the interview.
- If their language is not French or English: write `langues/<code>.txt` with all sections (start from `modele/langues/es.txt`), and `interface/<code>.txt` by translating every line of `interface/en.txt`, keeping `%@` and `%%`. Do the same for the call language if it is neither French nor English.
- Translate `arbre/conversation.md` and `arbre/secours.md` into their two languages: change the `q`/`r` keys to their codes and rewrite the sentences naturally, do not translate word for word. If both languages are the same, keep one key per line.
- Rewrite `arbre/moi.md` and `verbatims/moi.md` from their real background. Replace every bracket. Delete what they could not confirm.
- Create one pack per field they talk about (`arbre/<topic>.md`), ten to thirty nodes each, with `m:` search words in both languages and `s:` links.
- For the next call: `missions/<client>.md` (header with `partenaire`, `participants`, `ia: oui` only if allowed) and `verbatims/<client>.md` with `portee: mission`, the facts, direct answers, questions to ask and weak points.
- Add the client's names, products and jargon to `arbre/lexique.txt`, technical terms to `arbre/definitions.txt` (definitions in their language), hard words to `arbre/prononciation.txt`.
- Write `arbre/variantes.tsv`: five to ten other phrasings per important node, in the call language first.
- You may delete `missions/exemple.md` and `verbatims/exemple.md` once a real mission exists.

The instructions in `consignes/` are generic and use the profile. Change them only if the person asks, and keep the reply keywords and turn labels described in `docs/FORMATS.md`.

## 4. Rules for every answer you write

- Never invent an experience, a client, a figure or a date. If you do not know, ask, or leave the node out.
- Answers are spoken: two or three sentences, fourteen words at most each, common words, no colon, no list, no brackets, no long dash. In the call language, write what a non-native speaker can say without stumbling.
- No client or person names in `arbre/`. Those go in `missions/` and `verbatims/`.

## 5. Check before handing over

```sh
.build/release/souffleur-check --profil
.build/release/souffleur-check ~/Documents/Souffleur/missions/<client>.md
python3 outils/oral.py ~/Documents/Souffleur/arbre/*.md ~/Documents/Souffleur/missions/*.md
```

Write a test file of twenty questions the client might ask, phrased differently from the packs, one per line as `question<TAB>expected-node-id`, then:

```sh
.build/release/souffleur-check ~/Documents/Souffleur/missions/<client>.md --eval tests.tsv
```

Aim for the right node in the top three for at least nine questions out of ten, by adding search words and variants, not by copying the test questions into the packs.

If the person agreed to use the AI, run a short live test with a few of those questions. It sends the base to the AI provider, so ask first:

```sh
.build/release/souffleur-check ~/Documents/Souffleur/missions/<client>.md --ia "question one" "question two"
```

## 6. Hand over

Tell them how to start: open the app, pick the mission in the island, choose "With the AI" or "Without the AI", tell the participants that a transcription (and an AI assistant, if used) follows the call, and use "I'm stuck" whenever they freeze. After the call, read the summary in `comptes-rendus/` and review `apprentissage/a-valider.md` together to improve the packs.
