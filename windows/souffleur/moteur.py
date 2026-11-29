"""Recherche locale dans les packs (BM25 et tolérance aux fautes). Rien ne quitte la machine.

La version Mac ajoute un modèle de sens d'Apple ; ici, les variantes (variantes.tsv) comptent davantage.
"""
from __future__ import annotations

import math
from dataclasses import dataclass

from .arbre import Arbre
from .texte import distance, mots, racine, termes


@dataclass
class Resultat:
    id: str
    score: float
    couverture: float


class Moteur:
    def __init__(self, arbre: Arbre):
        self.arbre = arbre
        self.vocab: dict[str, int] = {}
        self.docs: list[tuple[str, dict[int, float], float]] = []
        self._indexer()

    def _ajouter(self, texte: str, poids: float, tf: dict[int, float]) -> float:
        n = 0.0
        for t in termes(texte):
            i = self.vocab.setdefault(t, len(self.vocab))
            tf[i] = tf.get(i, 0) + poids
            n += poids
        return n

    def _indexer(self):
        a = self.arbre
        for b in a.branches:
            for nid in b.ids:
                n = a.noeuds.get(nid)
                if not n:
                    continue
                tf: dict[int, float] = {}
                lg = self._ajouter(" ".join(n.mots), 3, tf)
                lg += self._ajouter(" ".join(n.q.values()), 2.5, tf)
                for r in n.r:
                    lg += self._ajouter(" ".join(r.values()), 1, tf)
                if n.p:
                    lg += self._ajouter(" ".join(n.p.values()), 0.6, tf)
                for vs in n.variantes.values():
                    for v in vs:
                        lg += self._ajouter(v, 1.0, tf)
                lg += self._ajouter(" ".join(b.titre.values()), 0.3, tf)
                self.docs.append((nid, tf, lg))
        self.postings: list[list[tuple[int, float]]] = [[] for _ in self.vocab]
        total = 0.0
        for d, (_, tf, lg) in enumerate(self.docs):
            total += lg
            for t, f in tf.items():
                self.postings[t].append((d, f))
        self.moyenne = max(1.0, total / max(1, len(self.docs)))
        N = len(self.docs)
        self.idf = [math.log(1 + (N - len(p) + 0.5) / (len(p) + 0.5)) for p in self.postings]

    def _correspondances(self, t: str, saisie: bool) -> list[tuple[int, float]]:
        if t in self.vocab:
            i = self.vocab[t]
            res = [(i, 1.0)]
            if saisie and len(t) >= 2:
                res += [(j, 0.6) for terme, j in self.vocab.items() if j != i and terme.startswith(t)]
            return res
        if saisie and len(t) >= 2:
            p = [(j, 0.8) for terme, j in self.vocab.items() if terme.startswith(t)]
            if p:
                return p
        if len(t) < 5:
            return []
        limite = 2 if len(t) >= 8 else 1
        return [(j, 0.6) for terme, j in self.vocab.items() if abs(len(terme) - len(t)) <= limite and distance(t, terme, limite) <= limite]

    def chercher(self, requete: str, courant: str | None = None, saisie: bool = False, limite: int = 8) -> list[Resultat]:
        toks = termes(requete) or [racine(m) for m in mots(requete)]
        toks = list(dict.fromkeys(toks))
        if not toks or not self.docs:
            return []
        k1, b = 1.2, 0.35
        scores = [0.0] * len(self.docs)
        touche = [0.0] * len(self.docs)
        total_idf = 0.0
        for t in toks:
            cors = self._correspondances(t, saisie)
            if not cors:
                total_idf += 2
                continue
            poids_terme = max(self.idf[i] for i, _ in cors)
            total_idf += poids_terme
            vus: set[int] = set()
            for i, w in cors:
                for d, f in self.postings[i]:
                    denom = f + k1 * (1 - b + b * self.docs[d][2] / self.moyenne)
                    scores[d] += self.idf[i] * w * f * (k1 + 1) / denom
                    if d not in vus:
                        vus.add(d)
                        touche[d] += poids_terme
        mx = max(scores) or 0.0001
        cands = []
        for i, s in enumerate(scores):
            if s > 0:
                c = touche[i] / total_idf if total_idf else 0
                cands.append([i, s / mx * (0.45 + 0.55 * c), c])
        a = self.arbre
        if courant and courant in a.noeuds:
            n = a.noeuds[courant]
            suites = set(n.suites)
            freres = {s for p in a.parents.get(courant, []) for s in (a.noeuds[p].suites if p in a.noeuds else [])}
            for c in cands:
                nid = self.docs[c[0]][0]
                if nid in suites:
                    c[1] *= 1.3
                elif nid in freres:
                    c[1] *= 1.12
                elif a.noeuds[nid].branche == n.branche:
                    c[1] *= 1.05
        for c in cands:
            br = a.branche(a.noeuds[self.docs[c[0]][0]].branche)
            if br and br.mission:
                c[1] *= 1.12
        cands.sort(key=lambda c: -c[1])
        return [Resultat(self.docs[i][0], s, c) for i, s, c in cands[:limite]]
