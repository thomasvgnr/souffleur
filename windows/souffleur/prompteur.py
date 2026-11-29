"""Mise en lignes pour la lecture à voix haute, et nombres dits en lettres (français et anglais)."""
from __future__ import annotations

import re

from . import profil as P


def phrases(texte: str) -> list[str]:
    res, cur, prof = [], "", 0
    for i, c in enumerate(texte):
        cur += c
        if c == "(":
            prof += 1
        elif c == ")":
            prof = max(0, prof - 1)
        suivant = texte[i + 1] if i + 1 < len(texte) else " "
        if c in ".?!" and prof == 0 and suivant == " ":
            if cur.strip():
                res.append(cur.strip())
            cur = ""
    if cur.strip():
        res.append(cur.strip())
    return res


def _couper(s: str, ch: set[str], maxi: int) -> list[str]:
    m = s.split(" ")
    if len(m) <= maxi:
        return [s]
    milieu = len(m) // 2
    meilleur, prof = None, 0
    valides = []
    for i, w in enumerate(m):
        if 2 <= i <= len(m) - 2 and prof == 0 and not w.startswith("("):
            valides.append(i)
            if P.plier(w) in ch and (meilleur is None or abs(i - milieu) < abs(meilleur - milieu)):
                meilleur = i
        prof += w.count("(") - w.count(")")
    if meilleur is None:
        if not valides:
            return [s]
        meilleur = min(valides, key=lambda k: abs(k - milieu))
    return _couper(" ".join(m[:meilleur]), ch, maxi) + _couper(" ".join(m[meilleur:]), ch, maxi)


def lignes(texte: str, lang: str, maxi: int = 7) -> list[str]:
    """Une ligne par groupe de souffle. Coupes aux seules conjonctions, jamais dans une parenthèse."""
    ch = set(P.mots(lang)["charnieres"])
    morceaux, cur = [], ""
    for c in texte:
        cur += c
        if c in ".?!;," and cur.count("(") == cur.count(")"):
            if cur.strip():
                morceaux.append(cur.strip())
            cur = ""
    if cur.strip():
        morceaux.append(cur.strip())
    recolles: list[str] = []
    for m in morceaux:
        if recolles and recolles[-1][-1:] in ".," and len(recolles[-1]) > 1 and recolles[-1][-2].isdigit() and m[:1].isdigit():
            recolles[-1] += m
        else:
            recolles.append(m)
    res: list[str] = []
    for m in recolles:
        for l in _couper(m, ch, maxi):
            n = len(l.split(" "))
            if n <= 2 and res and len(res[-1].split(" ")) + n <= maxi + 1 and not res[-1].endswith((".", "?")):
                res[-1] += " " + l
            else:
                res.append(l)
    return res


# MARK: Nombres

_MOIS_EN = "January|February|March|April|May|June|July|August|September|October|November|December"
_ORD = ["", "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth",
        "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth",
        "twenty-first", "twenty-second", "twenty-third", "twenty-fourth", "twenty-fifth", "twenty-sixth", "twenty-seventh",
        "twenty-eighth", "twenty-ninth", "thirtieth", "thirty-first"]

try:
    from num2words import num2words as _n2w
except ImportError:  # sans num2words, les nombres restent en chiffres
    _n2w = None


def _motif(l: str) -> re.Pattern:
    avant = r"(?<![\w\-/:.,])(?<![A-Z]{2} )"
    entier = r"\d{1,3}(?:,\d{3})+|\d+" if l == "en" else r"\d{1,3}(?:[   ]\d{3})+|\d+"
    dec = r"\.\d+" if l == "en" else r",\d+"
    date = rf"(?P<jour>\d{{1,2}}) (?P<mois>{_MOIS_EN})\b|" if l == "en" else ""
    return re.compile(avant + "(?:" + date + r"(?P<de>\d+)\s?[-–]\s?(?P<a>\d+)(?![\w])|"
                      + rf"(?P<dev>[£€$])?(?P<ent>{entier})(?P<dec>{dec})?(?P<suf>\s?%|\s?€|\s?£| ?k\b)?(?![\w])" + ")")


_MOTIFS = {"en": _motif("en"), "fr": _motif("fr")}


def _mots(n: int, l: str) -> str:
    return _n2w(n, lang=l) if _n2w else str(n)


def _annee(n: int) -> str | None:
    if not (1900 <= n <= 2099) or 2000 <= n <= 2009:
        return None
    h, b = divmod(n, 100)
    if b == 0:
        return _mots(h, "en") + " hundred"
    return _mots(h, "en") + " " + ("oh " + _mots(b, "en") if b < 10 else _mots(b, "en"))


def en_lettres(texte: str, lang: str) -> str:
    """« 11% » devient « eleven percent (11%) ». Français et anglais seulement, et seulement avec num2words."""
    l = P.code(lang)
    if l not in _MOTIFS or _n2w is None:
        return texte

    def rempl(m: re.Match) -> str:
        brut = m.group(0)
        g = m.groupdict()
        if g.get("jour") and g.get("mois") and 1 <= int(g["jour"]) <= 31:
            return f"the {_ORD[int(g['jour'])]} of {g['mois']} ({brut})"
        if g.get("de") and g.get("a"):
            return _mots(int(g["de"]), l) + (" to " if l == "en" else " à ") + _mots(int(g["a"]), l) + f" ({brut})"
        e = g.get("ent")
        if not e:
            return brut
        chiffres = "".join(c for c in e if c.isdigit())
        n = int(chiffres)
        suf = (g.get("suf") or "").strip()
        if l == "en" and not g.get("dev") and not suf and not g.get("dec") and len(chiffres) == 4 and _annee(n):
            dit = _annee(n)
        else:
            dit = _mots(n, l)
        if g.get("dec"):
            dit += (" point " if l == "en" else " virgule ") + " ".join(_mots(int(c), l) for c in g["dec"][1:])
        if suf == "%":
            dit += " percent" if l == "en" else " pour cent"
        elif suf == "k":
            dit += " thousand" if l == "en" else " mille"
        dev = g.get("dev") or (suf if suf in ("€", "£") else None)
        pluriel = n != 1 or bool(g.get("dec"))
        if dev == "£":
            dit += (" pounds" if pluriel else " pound") if l == "en" else (" livres" if pluriel else " livre")
        elif dev == "€":
            dit += " euros" if pluriel else " euro"
        elif dev == "$":
            dit += " dollars" if pluriel else " dollar"
        return dit + f" ({brut.strip()})"

    return _MOTIFS[l].sub(rempl, texte)


_RE_NOMBRE = re.compile(r"\d[\d\s.,]*\d(?:\s?%)?|\d(?:\s?%)?")


def nombres(s: str) -> set[str]:
    return {re.sub(r"[\s,]", "", m) for m in _RE_NOMBRE.findall(s)}


def chiffres_inconnus(texte: str, connus: set[str]) -> list[str]:
    """Les nombres d'une réponse rédigée qui ne sont ni dans la base ni dans ce qui vient d'être dit."""
    return sorted(nombres(texte) - connus)
