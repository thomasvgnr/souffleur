"""Dossier de contenu, profil, langues, consignes et textes de l'interface.

Même format que la version Mac (voir docs/FORMATS.md) : un même dossier sert aux deux.
"""
from __future__ import annotations

import os
import shutil
import unicodedata
from functools import lru_cache
from pathlib import Path

RACINE_DEPOT = Path(__file__).resolve().parents[2]
MODELE = RACINE_DEPOT / "modele"


# MARK: Dossier de contenu

def dossier() -> Path:
    """SOUFFLEUR_DOSSIER, sinon ~/Documents/Souffleur."""
    d = os.environ.get("SOUFFLEUR_DOSSIER")
    if d:
        return Path(d).expanduser()
    return Path.home() / "Documents" / "Souffleur"


def initialiser(cible: Path | None = None) -> list[str]:
    """Copie le modèle livré avec Souffleur dans le dossier de contenu, sans rien écraser."""
    cible = cible or dossier()
    copies = []
    for src in sorted(MODELE.rglob("*")):
        rel = src.relative_to(MODELE)
        dest = cible / rel
        if src.is_dir():
            dest.mkdir(parents=True, exist_ok=True)
        elif not dest.exists():
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dest)
            copies.append(str(rel))
    return copies


def lire(chemin: Path) -> str | None:
    try:
        return chemin.read_text(encoding="utf-8")
    except OSError:
        return None


# MARK: Profil

class Profil:
    """profil.txt : une ligne « clé: valeur », « # » pour un commentaire."""

    def __init__(self, texte: str = ""):
        self.valeurs: dict[str, str] = {}
        for brut in texte.splitlines():
            l = brut.strip()
            if not l or l.startswith("#") or ":" not in l:
                continue
            cle, val = l.split(":", 1)
            if val.strip():
                self.valeurs[cle.strip().lower()] = val.strip()

    def get(self, cle: str, defaut: str | None = None) -> str | None:
        return self.valeurs.get(cle, defaut)

    @property
    def nom(self) -> str:
        return self.get("nom", "")

    @property
    def prenom(self) -> str:
        return self.get("prenom") or (self.nom.split(" ")[0] if self.nom else "")

    @property
    def appel(self) -> str:
        return self.prenom or "the user"

    def variables(self, participants: str | None = None) -> dict[str, str]:
        v = dict(self.valeurs)
        v["prenom"] = self.appel
        v["nom"] = self.nom or self.appel
        v["langue"] = nom_langue(code("maison"))
        v["langue_call"] = nom_langue(code("etrangere"))
        v["metier"] = self.get("metier", "professional")
        v["je_porte"] = self.get("je_porte", "their own field of expertise")
        v["equipe"] = self.get("equipe", "nobody")
        v["equipe_porte"] = self.get("equipe_porte", "nothing in particular")
        v["proactif"] = self.get("proactif", v["je_porte"])
        v["participants"] = participants or f"{self.appel} and other people whose names you do not know"
        v["code"] = code("maison")
        v["code_call"] = code("etrangere")
        return v


@lru_cache(maxsize=1)
def profil() -> Profil:
    return Profil(lire(dossier() / "profil.txt") or "")


def remplir(modele: str, v: dict[str, str]) -> str:
    for k, val in v.items():
        modele = modele.replace("{{" + k + "}}", val)
    return modele


# MARK: Langues

MAISON, ETRANGERE = "maison", "etrangere"
LANGS = (MAISON, ETRANGERE)

NOMS = {"fr": "French", "en": "English", "de": "German", "es": "Spanish", "it": "Italian", "pt": "Portuguese",
        "nl": "Dutch", "sv": "Swedish", "da": "Danish", "pl": "Polish", "no": "Norwegian", "fi": "Finnish"}


def code(lang: str) -> str:
    p = profil()
    if lang == MAISON:
        return (p.get("langue") or "fr").lower()
    return (p.get("langue_call") or "en").lower()


def lang_de_code(c: str) -> str | None:
    c = c.lower()
    if c == code(MAISON):
        return MAISON
    if c == code(ETRANGERE):
        return ETRANGERE
    return None


def bilingue() -> bool:
    return code(MAISON) != code(ETRANGERE)


def autre(lang: str) -> str:
    return ETRANGERE if lang == MAISON else MAISON


def nom_langue(c: str) -> str:
    return NOMS.get(c, c)


def plier(s: str) -> str:
    s = unicodedata.normalize("NFKD", s.lower().replace("œ", "oe"))
    return "".join(ch for ch in s if not unicodedata.combining(ch))


def _liste(s: str) -> set[str]:
    return set(s.split())


INTEGRES: dict[str, dict[str, object]] = {
    "fr": {
        "vides": _liste("""a à au aux avec ce ces cet cette ca dans de des du elle en est et etre eux il ils je la le les leur lui ma mais me mes moi mon ne nos notre nous on ont ou par pas pour qu que qui sa se ses si son sur ta te tes toi ton tu un une vos votre vous y c d j l m n s t comment quoi quel quelle quels quelles pourquoi quand combien peut peux pouvez faire fait faites avez avons ai as sont sera ete cela ceci alors donc tres plus bien aussi comme
            dire donner dites donnez parlez parler moi savoir veux voulez pensez est-ce peu beaucoup chose choses exactement vraiment"""),
        "parasites": _liste("euh hum ben bah hein oui non ouais merci pardon bon voila donc alors quoi enfin bref ah oh d accord"),
        "interrogatifs": _liste("comment pourquoi quand ou qui quel quelle quels quelles combien est peux pouvez peut avez"),
        "appels": _liste("comprends compris preciser precis concret exemple expliquer detailler repeter simplement encore"),
        "liaisons": _liste("et donc alors mais"),
        "charnieres": _liste("et mais donc car parce qui quand si ou puis ou alors sinon"),
        "grises": _liste("donc puis ensuite et mais aussi alors enfin"),
        "tournures": ["en gros", "en fait", "l'idée c'est", "ce qu'on fait c'est", "parce que", "c'est pour ça"],
        "reperes": _liste("le la les des est et on que pour dans une un du pas c qu avec sur nous vous en"),
        "et": {"et"},
    },
    "en": {
        "vides": _liste("""an the of to in is are was were be been do does did you we our your us how what why when which who whom can could will would should shall may might it its this that these those there their they them i me my mine he she his her for from with on at by as and or but not if so than then have has had about into over out up just really very
            tell give get got say said let know think want need like some any bit lot much many kind sort thing things exactly actually please mind s t d m re ve ll"""),
        "parasites": _liste("um uh uhm er erm hmm hm mm mhm yeah yes yep yup no nope ok okay right so well like you know i mean sorry thanks thank fine good great cool alright sure wait see got it oh ah"),
        "interrogatifs": _liste("how what why when where who which whose can could would do does did is are will should have has"),
        "appels": _liste("follow understand clarify concrete example elaborate explain lost mean detail again repeat plain simple simpler simply easy easier sense unpack walk"),
        "liaisons": _liste("so and but ok okay"),
        "charnieres": _liste("and but so because which when if or then where while since unless"),
        "grises": _liste("so then and but also basically actually first second finally now well because plus"),
        "tournures": ["in short", "the idea is", "what we do is", "in practice", "that's why", "which means", "put simply", "in plain words"],
        "reperes": _liste("the is and we that for in a of to it with on you our your are this"),
        "et": {"and"},
    },
}
SECTIONS = ("vides", "parasites", "interrogatifs", "appels", "liaisons", "charnieres", "grises", "tournures", "reperes", "et")


@lru_cache(maxsize=None)
def mots_langue(c: str) -> dict[str, object]:
    """Listes intégrées pour fr et en ; langues/<code>.txt remplace une section présente."""
    m = {k: (list(v) if isinstance(v, list) else set(v)) for k, v in INTEGRES.get(c, {}).items()}
    for k in SECTIONS:
        m.setdefault(k, [] if k == "tournures" else set())
    t = lire(dossier() / "langues" / f"{c}.txt")
    if not t:
        return m
    section, lu = "", {}
    for brut in t.splitlines():
        l = brut.strip()
        if not l or l.startswith("#"):
            continue
        if l.startswith("[") and l.endswith("]"):
            section = l[1:-1]
            lu.setdefault(section, [])
            continue
        if section == "tournures":
            lu.setdefault(section, []).append(l.lower())
        else:
            lu.setdefault(section, []).extend(plier(w) for w in l.split())
    for k, v in lu.items():
        if k in SECTIONS:
            m[k] = v if k == "tournures" else set(v)
    return m


def mots(lang: str) -> dict[str, object]:
    return mots_langue(code(lang))


def tous(section: str) -> set[str]:
    return set(mots(MAISON)[section]) | set(mots(ETRANGERE)[section])


# MARK: Consignes et interface

def consigne(nom: str) -> str | None:
    return lire(dossier() / "consignes" / f"{nom}.md")


@lru_cache(maxsize=1)
def _table() -> dict[str, str]:
    c = code(MAISON)
    if c == "fr":
        return {}
    d = dossier() / "interface"
    t = lire(d / f"{c}.txt") or lire(d / "en.txt") or lire(MODELE / "interface" / "en.txt") or ""
    res = {}
    for l in t.splitlines():
        if l.startswith("#") or " = " not in l:
            continue
        k, v = l.split(" = ", 1)
        res[k] = v
    return res


def T(fr: str, *args) -> str:
    """Le texte de l'interface dans ta langue. Les clés sont les textes français de la version Mac (%@ pour une valeur)."""
    s = _table().get(fr, fr)
    for a in args:
        s = s.replace("%@", str(a), 1)
    return s.replace("%%", "%")
