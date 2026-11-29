# File formats

Every file lives in the content folder (`~/Documents/Souffleur` by default) and is plain UTF-8 text. In the examples below the two languages are French (`fr`, your language) and English (`en`, the call language). Replace them with the codes from your profile.

## profil.txt

One `key: value` per line, `#` for comments. Empty values are ignored. Restart the app after a change.

| Key | Meaning |
| --- | --- |
| `nom` | Your full name as the meeting app shows it. Used to tell you apart from the others. |
| `prenom` | Your first name. The AI calls you by it; `{prenom}` in packs becomes it. |
| `noms_visio` | Other spellings of your name in meetings, comma-separated. |
| `langue`, `langue_call` | Your language and your interlocutors' language, ISO codes. |
| `locale`, `locale_call` | Speech recognition locales (`en-GB`, `pt-BR`). Optional. |
| `metier` | Who you are, a few words, for the AI. |
| `je_porte` | The topics you answer. A question on these targets you. |
| `equipe` | Your teammates in the call, first names, comma-separated. |
| `equipe_porte` | What your teammates answer. Souffleur stays silent on these. |
| `proactif` | Topics where the AI suggests you step in unprompted. |
| `modele`, `modele_rapport`, `modele_secours` | Models for the live session, the summary and the fallback. Empty: the tool's default. |
| `whisper`, `whisper_appareil` | Windows only: transcription model size and device (`auto`, `cpu`, `cuda`). |
| `commande_ia` | The AI command-line tool, name or full path. Empty: no AI. |
| `mots_a_eviter` | Words `souffleur-check` flags in your packs. |

## Answer packs: arbre/*.md and missions/*.md

One file per topic. Files in `arbre/` are always loaded; a file in `missions/` is loaded when you pick that mission in the app.

```
# Titre dans ta langue | Title in the call language
ordre: 20
partenaire: Paul
participants: Jane Doe (client, CFO), Paul (your partner)
ia: oui

## node-id
q fr: ce qu'ils disent, ou la situation
q en: what they say, or the situation
r fr: ce que tu réponds, à lire à voix haute
r en: what you answer, read aloud
p fr: une version plus technique (facultatif)
p en: a more technical version (optional)
n: a note for you, shown in yellow, never read aloud
m: search, words, in, both, languages
s: next-node-id, other-node-id
```

- Header keys: `ordre` sorts the topics, `partenaire` replaces `{partenaire}` in answers, `participants` is passed to the AI, `ia: oui` lets this pack's answers be sent to the AI as candidates. Mission packs default to `ia: non`.
- A node needs `q` in both languages, and at least one `r` pair or a note. Several `r` lines are read one after the other.
- `s:` links to the nodes that usually come next. Every node must be reachable from an entry of its pack (`souffleur-check` says which are not).
- Node ids are unique across all packs. Use a short prefix per pack (`cv-`, `so-`, `ex-`).
- A pack named `secours.md` feeds the "I'm stuck" screen; its node `so-trou` is shown when a search finds nothing.
- If both languages are the same, write `q en:` and `r en:` only.

Writing answers for a prompter: two or three sentences, fourteen words at most per sentence, one idea each, common words, no colon, no list, no brackets, no long dash. `outils/oral.py arbre/*.md` measures this.

## arbre/variantes.tsv and missions/<name>.variantes.tsv

Other ways people ask the same question, one per line: `node-id<TAB>language-code<TAB>phrase`. They improve the local search a lot.

## arbre/definitions.txt

`term | variant = short definition in your language`. Shown at the bottom of the island when someone says the term.

## arbre/lexique.txt

One name or term per line (client names, products, jargon). Given to the speech engine so it spells them right.

## arbre/prononciation.txt

`word = pronunciation`. Shown under the prompter when the word is in the answer.

## verbatims/*.md: the base the AI reads

Free Markdown. The second line says when the file is loaded:

- `portee: toujours`: at every call (facts about you, your offer).
- `portee: mission`: only when the mission of the same name is chosen (`verbatims/acme.md` goes with `missions/acme.md`).

Useful sections, by name, because the live instructions refer to them: facts you can state, direct answers (things to say plainly), questions to ask, weak points never to reveal. Keep the weak points section for what must really never be said; anything that calls for a plain yes goes into direct answers, otherwise the AI dodges it.

## consignes/souffleur.md and consignes/compte-rendu.md

The AI's instructions, in English by default because they work for any language. Variables in double braces are filled from the profile: `{{prenom}}`, `{{nom}}`, `{{metier}}`, `{{langue}}` and `{{langue_call}}` (language names), `{{je_porte}}`, `{{equipe}}`, `{{equipe_porte}}`, `{{proactif}}`, `{{participants}}`, and in the summary `{{code}}` and `{{code_call}}`. The base is appended after the live instructions.

The reply keywords are fixed and parsed by the app: `RIEN`, `AFFICHER`, `DIRE`, `PRET`, `STOP`, `CONSEIL`, `EVITE`. A hint whose subject starts with the word `Question` is shown as a question to ask. The turn labels (`CALL`, `VARIANT`, `CAPTIONS`, `PRESENT`, `ONGOING`, `ME`, `SCREEN`, `CANDIDATES`, `ACTION`) are written by the app; if you rename one in the instructions, rename it in `LienIA.swift` too.

## langues/<code>.txt

Word lists for one language: `[section]`, then words separated by spaces. Sections: `vides` (ignored by search), `parasites` (filler words), `interrogatifs` (words that open a question), `appels` (asking for clarification), `liaisons`, `charnieres` (where a prompter line may break), `grises` (linking words greyed out), `tournures` (multi-word phrases, one per line), `reperes` (frequent words that identify the language), `et` (the word "and"). French and English are built in; a section in a file replaces the built-in list. See `modele/langues/es.txt`.

## interface/<code>.txt

`French text = translation`, one per line, keeping `%@` and `%%`. The file matching your `langue:` is used; without one, the interface is in English (`en.txt`).

## comptes-rendus/

Summaries are written to `comptes-rendus/<mission>/YYYY-MM-DD_HHhMM_call.md`. Node proposals from the summary wait in `apprentissage/a-valider.md` for you to review and copy into a pack.
