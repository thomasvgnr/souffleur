"""Les packs de réponses (arbre/*.md, missions/*.md), la base que lit l'IA, et les petits lexiques."""
from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

from . import profil as P
from .texte import mots, racine


@dataclass
class Noeud:
    id: str
    branche: str
    ligne: int
    q: dict[str, str] = field(default_factory=dict)
    r: list[dict[str, str]] = field(default_factory=list)
    p: dict[str, str] | None = None
    note: str | None = None
    mots: list[str] = field(default_factory=list)
    suites: list[str] = field(default_factory=list)
    variantes: dict[str, list[str]] = field(default_factory=dict)

    def reponse(self, lang: str, plus: bool = False) -> str:
        if plus and self.p:
            return self.p[lang]
        return " ".join(x[lang] for x in self.r)


@dataclass
class Branche:
    id: str
    titre: dict[str, str]
    ordre: int = 500
    partenaire: str | None = None
    participants: str | None = None
    mission: bool = False
    ia: bool = True
    ids: list[str] = field(default_factory=list)


class Arbre:
    def __init__(self):
        self.branches: list[Branche] = []
        self.noeuds: dict[str, Noeud] = {}
        self.parents: dict[str, list[str]] = {}
        self.problemes: list[str] = []

    def branche(self, bid: str) -> Branche | None:
        return next((b for b in self.branches if b.id == bid), None)

    def entrees(self, b: Branche) -> list[Noeud]:
        entrees = [i for i in b.ids if not any(self.noeuds[p].branche == b.id for p in self.parents.get(i, []) if p in self.noeuds)]
        vus: set[str] = set()

        def parcourir(depart):
            pile = list(depart)
            while pile:
                i = pile.pop()
                if i not in vus:
                    vus.add(i)
                    pile += self.noeuds[i].suites if i in self.noeuds else []
        parcourir(entrees)
        for i in b.ids:
            if i not in vus:
                entrees.append(i)
                parcourir([i])
        return [self.noeuds[i] for i in b.ids if i in entrees]

    @property
    def partenaire(self) -> str | None:
        return next((b.partenaire for b in self.branches if b.mission and b.partenaire), None)

    @property
    def participants(self) -> str | None:
        return next((b.participants for b in self.branches if b.mission and b.participants), None)

    def texte(self, brut: str) -> str:
        s = brut.replace("{prenom}", P.profil().prenom)
        if self.partenaire:
            return s.replace("{partenaire}", self.partenaire)
        equipe = (P.profil().get("equipe") or "").split(",")[0].strip()
        defaut = equipe or "my colleague"
        if s.startswith("{partenaire}"):
            s = (equipe or "My colleague") + s[len("{partenaire}"):]
        for debut in (". ", "? "):
            s = s.replace(debut + "{partenaire}", debut + (equipe or "My colleague"))
        return s.replace("{partenaire}", defaut)


def analyser(texte: str, nom: str, mission: bool) -> tuple[Branche, list[Noeud], list[str]]:
    a, b = P.code(P.MAISON), P.code(P.ETRANGERE)
    br = Branche(id=nom, titre={P.MAISON: nom, P.ETRANGERE: nom}, mission=mission, ia=not mission)
    noeuds: list[Noeud] = []
    pbs: list[str] = []
    cur: Noeud | None = None
    ra: list[str] = []
    rb: list[str] = []
    pa = pb = ""

    def clore():
        nonlocal cur, ra, rb, pa, pb
        if cur is None:
            return
        n = cur
        if not n.q.get(P.MAISON) or not n.q.get(P.ETRANGERE):
            pbs.append(f"{nom}:{n.ligne} {n.id} : q {a} ou q {b} manquant")
        if len(ra) != len(rb):
            pbs.append(f"{nom}:{n.ligne} {n.id} : nombre de r {a} et r {b} différent")
        if not ra and n.note is None:
            pbs.append(f"{nom}:{n.ligne} {n.id} : ni réponse ni note")
        if bool(pa) != bool(pb):
            pbs.append(f"{nom}:{n.ligne} {n.id} : p {a} ou p {b} manquant")
        n.r = [{P.MAISON: x, P.ETRANGERE: y} for x, y in zip(ra, rb)]
        n.p = {P.MAISON: pa, P.ETRANGERE: pb} if pa else None
        noeuds.append(n)
        br.ids.append(n.id)
        cur, ra, rb, pa, pb = None, [], [], "", ""

    for i, brut in enumerate(texte.split("\n")):
        l = brut.strip()
        if not l:
            continue
        if l.startswith("## "):
            clore()
            cur = Noeud(id=l[3:].strip(), branche=nom, ligne=i + 1)
            continue
        if l.startswith("# "):
            t = [x.strip() for x in l[2:].split("|")]
            br.titre = {P.MAISON: t[0], P.ETRANGERE: t[1] if len(t) > 1 else t[0]}
            continue
        if ":" not in l:
            pbs.append(f"{nom}:{i + 1} ligne illisible : {l}")
            continue
        cle, val = (x.strip() for x in l.split(":", 1))
        if cur is None:
            if cle == "ordre":
                br.ordre = int(val) if val.isdigit() else 500
            elif cle == "partenaire":
                br.partenaire = val
            elif cle == "participants":
                br.participants = val
            elif cle == "ia":
                br.ia = val == "oui"
            else:
                pbs.append(f"{nom}:{i + 1} en-tête inconnu : {cle}")
            continue
        champs = cle.split(" ")
        if len(champs) == 2 and champs[0] in ("q", "r", "p") and champs[1] in (a, b):
            cotes = [P.MAISON, P.ETRANGERE] if a == b else [P.MAISON if champs[1] == a else P.ETRANGERE]
            for c in cotes:
                if champs[0] == "q":
                    cur.q[c] = val
                elif champs[0] == "r":
                    (ra if c == P.MAISON else rb).append(val)
                elif c == P.MAISON:
                    pa = val
                else:
                    pb = val
        elif cle == "n":
            cur.note = val
        elif cle == "m":
            cur.mots = [x.strip() for x in val.split(",") if x.strip()]
        elif cle == "s":
            cur.suites = [x.strip() for x in val.split(",") if x.strip()]
        else:
            pbs.append(f"{nom}:{i + 1} clé inconnue : {cle}")
    clore()
    return br, noeuds, pbs


def charger(dossiers: list[Path], missions: list[Path] | None = None) -> Arbre:
    missions = missions or []
    arbre = Arbre()
    tous: list[Noeud] = []

    def lire_tout(fichiers, mission):
        for f in sorted(fichiers):
            if f.suffix != ".md":
                continue
            t = P.lire(f)
            if t is None:
                arbre.problemes.append(f"{f.name} : lecture impossible")
                continue
            b, n, p = analyser(t, f.stem, mission)
            arbre.branches.append(b)
            tous.extend(n)
            arbre.problemes.extend(p)

    for d in dossiers:
        lire_tout(list(d.glob("*.md")) if d.exists() else [], False)
    lire_tout(missions, True)
    arbre.branches.sort(key=lambda b: (b.ordre, b.id))
    for n in tous:
        if n.id in arbre.noeuds:
            arbre.problemes.append(f"{n.branche}:{n.ligne} identifiant en double : {n.id}")
        arbre.noeuds[n.id] = n
    for n in tous:
        for s in n.suites:
            if s not in arbre.noeuds:
                arbre.problemes.append(f"{n.branche}:{n.ligne} {n.id} : suite inconnue {s}")
            arbre.parents.setdefault(s, []).append(n.id)
    fichiers = [d / "variantes.tsv" for d in dossiers] + [m.with_suffix(".variantes.tsv") for m in missions]
    for u in fichiers:
        for l in (P.lire(u) or "").splitlines():
            c = l.split("\t", 2)
            if len(c) == 3 and c[0] in arbre.noeuds:
                lg = P.lang_de_code(c[1])
                if lg:
                    arbre.noeuds[c[0]].variantes.setdefault(lg, []).append(c[2])
    appris = P.dossier() / "apprentissage" / "appris.tsv"
    for l in (P.lire(appris) or "").splitlines():
        c = l.split("\t")
        if len(c) == 2 and c[0] in arbre.noeuds:
            arbre.noeuds[c[0]].mots.append(c[1])
    return arbre


def base(dossier: Path, mission: str | None) -> str:
    """Les fichiers « portee: toujours », plus celui de la mission choisie."""
    res = ""
    for f in sorted(dossier.glob("*.md")) if dossier.exists() else []:
        t = P.lire(f) or ""
        if "portee: mission" in t and f.stem != mission:
            continue
        res += t.replace("portee: toujours\n", "").replace("portee: mission\n", "") + "\n\n"
    return res


def lexique(chemin: Path) -> list[str]:
    return [l.strip() for l in (P.lire(chemin) or "").splitlines() if l.strip() and not l.startswith("#")]


class Definitions:
    """« terme | variante = définition » : affichés quand quelqu'un dit le terme."""

    def __init__(self, chemin: Path):
        self.table: list[tuple[str, list[str], str]] = []
        for l in (P.lire(chemin) or "").splitlines():
            if l.startswith("#") or " = " not in l:
                continue
            gauche, sens = l.split(" = ", 1)
            formes = [x.strip() for x in gauche.split("|") if x.strip()]
            for f in formes:
                cle = [racine(m) for m in mots(f)]
                if cle:
                    self.table.append((formes[0], cle, sens.strip()))
        self.table.sort(key=lambda e: -len(e[1]))

    def dans(self, texte: str, limite: int = 2) -> list[tuple[str, str]]:
        m = [racine(x) for x in mots(texte)]
        pris: set[int] = set()
        vus: set[str] = set()
        res = []
        for mot, cle, sens in self.table:
            if mot in vus:
                continue
            for i in range(len(m) - len(cle) + 1):
                if m[i:i + len(cle)] == cle and not (set(range(i, i + len(cle))) & pris):
                    pris |= set(range(i, i + len(cle)))
                    vus.add(mot)
                    res.append((mot, sens, i))
                    break
        res.sort(key=lambda x: -x[2])
        return [(a, b) for a, b, _ in res[:limite]]


class Prononciation:
    def __init__(self, chemin: Path):
        self.table = []
        for l in (P.lire(chemin) or "").splitlines():
            if l.startswith("#") or " = " not in l:
                continue
            a, b = l.split(" = ", 1)
            self.table.append((a.strip(), mots(a), b.strip()))

    def dans(self, texte: str, limite: int = 3) -> list[tuple[str, str]]:
        m = mots(texte)
        res = []
        for mot, cle, son in self.table:
            if len(res) >= limite:
                break
            if cle and any(m[i:i + len(cle)] == cle for i in range(len(m) - len(cle) + 1)):
                res.append((mot, son))
        return res
