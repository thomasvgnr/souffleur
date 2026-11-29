#!/usr/bin/env python3
"""Mesure si les réponses des packs se disent bien à l'oral.
Checks that pack answers are easy to say aloud.

Usage : python3 outils/oral.py [--liste] fichier.md ...
Seuils : phrase de 14 mots au plus, mots de quatre syllabes ou plus signalés en anglais.
Les clés r xx: et p xx: sont lues quelle que soit la langue (fr, en, de…).
"""
import re, sys, glob, os

MAX_MOTS = 14
CLE = re.compile(r"^([rp]) ([a-z]{2,3}):\s?(.*)$")

def phrases(t):
    return [p.strip() for p in re.split(r"(?<=[.?!])\s+", t.strip()) if p.strip()]

def mots(p):
    return re.findall(r"[\w'’\-]+", p)

def syllabes(m):
    m = m.lower()
    g = re.findall(r"[aeiouy]+", m)
    n = len(g)
    if m.endswith("e") and not m.endswith("le") and n > 1:
        n -= 1
    if m.endswith("ed") and n > 1 and not m.endswith(("ted", "ded")):
        n -= 1
    return max(n, 1)

def lire(f):
    res, cur = [], None
    for num, l in enumerate(open(f, encoding="utf-8"), 1):
        if l.startswith("## "):
            cur = l[3:].strip()
        elif cur and CLE.match(l):
            m = CLE.match(l)
            res.append((cur, f"{m.group(1)} {m.group(2)}", m.group(3).strip(), num))
    return res

def main():
    a = sys.argv[1:]
    liste = "--liste" in a
    a = [x for x in a if x != "--liste"]
    total = {}
    pire = []
    durs = {}
    for f in a:
        for nid, cle, t, num in lire(f):
            lg = cle[2:]
            d = total.setdefault(cle, [0, 0, 0, 0])
            d[0] += 1
            ps = phrases(t)
            lg_max = max((len(mots(p)) for p in ps), default=0)
            d[1] += sum(len(mots(p)) for p in ps)
            d[2] += len(ps)
            if lg_max > MAX_MOTS:
                d[3] += 1
                pire.append((lg_max, os.path.basename(f), nid, cle, t))
            if lg == "en":
                for m in mots(t):
                    if syllabes(m) >= 4 and m[0].islower():
                        durs[m.lower()] = durs.get(m.lower(), 0) + 1
    for c, (n, m, p, h) in sorted(total.items()):
        print(f"{c}  {n:4d} textes, {m / max(p, 1):4.1f} mots par phrase, {h:4d} avec une phrase de plus de {MAX_MOTS} mots")
    print("mots longs en anglais :", ", ".join(f"{m} {n}" for m, n in sorted(durs.items(), key=lambda x: -x[1])[:40]))
    if liste:
        for lg, f, nid, cle, t in sorted(pire, key=lambda x: -x[0]):
            print(f"{lg:3d} {f} {nid} {cle} {t}")
    return 0

main()
