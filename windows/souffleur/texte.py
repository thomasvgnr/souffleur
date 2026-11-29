"""Mots, racines, distances, et ce qui mérite une réaction dans ce qui vient d'être dit."""
from __future__ import annotations

import re
from functools import lru_cache

from . import profil as P


def mots(s: str) -> list[str]:
    return [m for m in re.split(r"[^\w]+", P.plier(s)) if m and m != "_"]


def racine(m: str) -> str:
    s = m
    if len(s) <= 3 or s.isdigit():
        return s
    if s.endswith("eaux"):
        s = s[:-1]
    elif s.endswith("aux") and len(s) > 5:
        s = s[:-2] + "l"
    elif s.endswith("ies") and len(s) > 5:
        s = s[:-3] + "y"
    elif s.endswith("ss"):
        pass
    elif s.endswith("s") or s.endswith("x"):
        s = s[:-1]
    if s.endswith("ing") and len(s) > 6:
        s = s[:-3]
    elif s.endswith("ed") and len(s) > 5:
        s = s[:-2]
    elif s.endswith("er") and len(s) > 5:
        s = s[:-2]
    if s.endswith("e") and len(s) > 4:
        s = s[:-1]
    return s


@lru_cache(maxsize=1)
def vides() -> set[str]:
    return P.tous("vides")


def termes(s: str) -> list[str]:
    v = vides()
    return [racine(m) for m in mots(s) if m not in v]


def distance(a: str, b: str, limite: int) -> int:
    """Damerau-Levenshtein, pour tolérer les fautes de transcription."""
    if abs(len(a) - len(b)) > limite:
        return limite + 1
    if not a or not b:
        return max(len(a), len(b))
    pp: list[int] = []
    p = list(range(len(b) + 1))
    for i in range(1, len(a) + 1):
        c = [i] + [0] * len(b)
        for j in range(1, len(b) + 1):
            c[j] = min(p[j] + 1, c[j - 1] + 1, p[j - 1] + (a[i - 1] != b[j - 1]))
            if i > 1 and j > 1 and a[i - 1] == b[j - 2] and a[i - 2] == b[j - 1]:
                c[j] = min(c[j], pp[j - 2] + 1)
        pp, p = p, c
    return p[len(b)]


# MARK: Tour

@lru_cache(maxsize=1)
def _sets():
    prenom = set(mots(P.profil().prenom))
    return {
        "parasites": P.tous("parasites"),
        "interrogatifs": P.tous("interrogatifs"),
        "appels": P.tous("appels") | prenom,
        "liaisons": P.tous("liaisons") | prenom,
    }


def utile(t: str) -> bool:
    """Faux pour « yeah », « okay, right » : rien à répondre."""
    contenu = [m for m in mots(t) if m not in _sets()["parasites"]]
    return len(contenu) >= 3 or ("?" in t and len(contenu) >= 2)


def appel(t: str) -> bool:
    """Un point d'interrogation, un mot interrogatif en tête, ton prénom ou une demande de précision."""
    if "?" in t:
        return True
    s = _sets()
    m = mots(t)
    if m and m[0] in s["interrogatifs"]:
        return True
    if len(m) > 1 and m[0] in s["liaisons"] and m[1] in s["interrogatifs"]:
        return True
    return any(x in s["appels"] for x in m)


def question(t: str) -> bool:
    if "?" in t:
        return True
    return any(x in _sets()["interrogatifs"] for x in mots(t)[:12])


def echo(moi: str, eux: str) -> bool:
    """Vrai si le micro a seulement repris ce que disent les autres."""
    a, b = set(mots(moi)), set(mots(eux))
    if len(a) < 3 or not b:
        return False
    return len(a & b) / len(a) >= 0.6


def langue_de(t: str, defaut: str) -> str:
    m = mots(t)
    if len(m) < 4:
        return defaut
    a = P.mots(P.MAISON)["reperes"]
    b = P.mots(P.ETRANGERE)["reperes"]
    na = sum(x in a for x in m)
    nb = sum(x in b for x in m)
    if na > nb + 1:
        return P.MAISON
    if nb > na + 1:
        return P.ETRANGERE
    return defaut
