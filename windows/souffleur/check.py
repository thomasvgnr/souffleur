"""Outil de contrôle, comme souffleur-check sur Mac. python -m souffleur.check --aide"""
from __future__ import annotations

import sys
import threading
import time
from pathlib import Path

from . import arbre as A
from . import lien_ia as L
from . import profil as P
from . import rapport as R
from .moteur import Moteur
from .prompteur import chiffres_inconnus, en_lettres, lignes, nombres

AIDE = """python -m souffleur.check [mission.md]   vérifie les packs (et la mission donnée)
  --init                  crée le dossier de contenu depuis modele/, sans rien écraser
  --profil                montre le profil lu, les langues et le dossier
  --match "phrase"        cherche une phrase dans les packs
  --eval tests.tsv        phrase<TAB>identifiant(s) attendu(s), mesure la recherche
  --nombres xx "texte"    montre le texte tel que le prompteur le découpe (xx : code de langue)
  --ia "phrase" …         envoie des phrases à l'IA avec la vraie consigne
  --rapport               rédige le compte rendu d'un call fictif
  --ecoute 20             (Windows) écoute le son du PC 20 s et affiche ce que Whisper reconnaît
"""


def charger(args):
    missions = [Path(a) for a in args if a.endswith(".md")]
    return A.charger([P.dossier() / "arbre"], missions), missions


def verifier(arbre: A.Arbre) -> int:
    alertes = list(arbre.problemes)
    interdits = ["—", "–"] + [x.strip().lower() for x in (P.profil().get("mots_a_eviter") or "").split(",") if x.strip()]
    for n in sorted(arbre.noeuds.values(), key=lambda n: (n.branche, n.ligne)):
        lieu = f"{n.branche}:{n.ligne} {n.id}"
        textes = list(n.q.values())
        for r in n.r:
            textes += list(r.values())
            if max(len(x.split()) for x in r.values()) > 48:
                alertes.append(f"{lieu} : réponse trop longue pour un prompteur")
            if any(": " in x for x in r.values()):
                alertes.append(f"{lieu} : deux-points dans une réponse")
        if n.p:
            textes += list(n.p.values())
        for t in textes:
            for i in interdits:
                if i in t.lower():
                    alertes.append(f"{lieu} : mot ou signe à éviter « {i} »")
    for b in arbre.branches:
        vus, pile = set(), [n.id for n in arbre.entrees(b)]
        while pile:
            i = pile.pop()
            if i not in vus:
                vus.add(i)
                pile += arbre.noeuds[i].suites if i in arbre.noeuds else []
        alertes += [f"{b.id} : {i} inatteignable" for i in b.ids if i not in vus]
        print(f"{b.ordre:3d} {b.id:22s} {len(b.ids):3d} noeuds, {len(arbre.entrees(b)):3d} entrées")
    print(f"TOTAL {len(arbre.noeuds)} noeuds")
    if not alertes:
        print("OK")
        return 0
    print(f"{len(alertes)} alerte(s)")
    for a in alertes[:80]:
        print(" !", a)
    return 1


def main(args=None) -> int:
    args = list(sys.argv[1:] if args is None else args)
    if "--aide" in args or "--help" in args:
        print(AIDE + f"Le dossier de contenu : {P.dossier()}")
        return 0
    if "--init" in args:
        c = P.initialiser()
        print(f"{len(c)} fichier(s) copié(s) dans {P.dossier()}")
        return 0
    if not P.dossier().exists():
        print(f"Pas de dossier de contenu à {P.dossier()}. Lance d'abord : python -m souffleur.check --init")
        return 1
    if "--profil" in args:
        p = P.profil()
        print("dossier :", P.dossier())
        print("nom :", p.nom or "(vide)", "| prénom :", p.appel)
        for l in P.LANGS:
            m = P.mots(l)
            print(f"{l} : {P.code(l)} ({P.nom_langue(P.code(l))}), {len(m['vides'])} mots vides, {len(m['interrogatifs'])} mots interrogatifs")
        for c in ("souffleur", "compte-rendu"):
            print(f"consigne {c} :", "ok" if P.consigne(c) else "MANQUANTE")
        print("commande de l'IA :", L.trouver_commande() or "aucune (Souffleur marche sans IA)")
        print("interface :", P.T("Fin du call"))
        return 0
    arbre, missions = charger(args)
    if "--match" in args:
        q = args[args.index("--match") + 1]
        for r in Moteur(arbre).chercher(q):
            print(f"{r.score:.3f} {r.couverture:.2f} {r.id} | {arbre.noeuds[r.id].q[P.MAISON]}")
        return 0
    if "--eval" in args:
        m = Moteur(arbre)
        n = t1 = t3 = 0
        rates = []
        for l in (P.lire(Path(args[args.index("--eval") + 1])) or "").splitlines():
            c = l.split("\t")
            if len(c) != 2 or c[0].startswith("#"):
                continue
            att = set(c[1].split(","))
            res = [r.id for r in m.chercher(c[0])]
            n += 1
            t1 += bool(res and res[0] in att)
            if any(x in att for x in res[:3]):
                t3 += 1
            else:
                rates.append(f"{c[0]} => attendu {c[1]}, obtenu {' '.join(res[:3])}")
        print(f"Phrases {n}, premier résultat {t1 * 100 // max(n, 1)} %, trois premiers {t3 * 100 // max(n, 1)} %")
        for r in rates[:40]:
            print(" -", r)
        return 0
    if "--nombres" in args:
        i = args.index("--nombres")
        lg = P.lang_de_code(args[i + 1]) or P.ETRANGERE
        for l in lignes(en_lettres(args[i + 2], lg), lg):
            print("  |", l)
        return 0
    if "--ia" in args:
        phrases = [a for a in args[args.index("--ia") + 1:] if not a.startswith("--") and not a.endswith(".md")]
        m = Moteur(arbre)
        b = A.base(P.dossier() / "verbatims", missions[0].stem if missions else None)
        fait = threading.Event()
        etat = {"k": 0, "t": 0.0, "pret": False}

        def suivante():
            if etat["k"] >= len(phrases):
                fait.set()
                return
            p = phrases[etat["k"]]
            etat["k"] += 1
            etat["t"] = time.time()
            c = [arbre.noeuds[r.id] for r in m.chercher(p, limite=4)]
            print(f"\nEUX: {p} | candidats: {' '.join(n.id for n in c)}")
            lien.envoyer(L.tour(eux=p, candidats=c, langue=P.ETRANGERE))

        def ev(t, v=None):
            d = time.time() - etat["t"]
            if t == "rien" and not etat["pret"]:
                etat["pret"] = True
                suivante()
            elif t in ("afficher", "dire", "pret", "rien"):
                print(f"  {t.upper()} {v or ''} en {d:.2f}s")
                if t == "dire":
                    print("  chiffres inconnus :", chiffres_inconnus(v, nombres(b)))
                threading.Thread(target=suivante).start()
            elif t in ("stop", "conseil", "evite"):
                print(f"  {t.upper()} {v}")
            elif t in ("ferme", "indisponible"):
                print(f"  {t.upper()} {v}")
                fait.set()

        lien = L.LienIA(L.systeme(b, arbre.participants), ev)
        try:
            lien.demarrer()
        except (OSError, RuntimeError) as e:
            print(e)
            return 1
        fait.wait(120)
        lien.arreter()
        return 0
    if "--rapport" in args:
        j = R.Journal(debut=time.time() - 26 * 60)
        a = lambda mn: j.debut + mn * 60
        j.participants = ["Jane Doe", "Marc Petit"]
        j.prises = [R.Prise(a(0), "eux", "Thanks for joining. We need a first view of what the data can support before the fifth of December.", "Jane Doe"),
                    R.Prise(a(2), "moi", "Of course. We'd start with the invoices and the rebates, read-only."),
                    R.Prise(a(10), "eux", "And what about freight costs in the net price?", "Jane Doe"),
                    R.Prise(a(11), "moi", "I don't know yet. I'll check and send you the answer in writing by Thursday."),
                    R.Prise(a(18), "eux", "And the fee was thirteen thousand pounds, right?", "Jane Doe"),
                    R.Prise(a(19), "moi", "That's one for Paul. He'll confirm it today.")]
        ctx = "Expected participants: Jane Doe (client, finance director), Marc Petit (client, IT), Paul Martin (your partner)\n\nPrice of the offer: £30,000."
        fait = threading.Event()
        res = {}
        R.rediger(j, ctx, lambda partiel: print(f"\r{len(partiel)} car.", end="", flush=True), lambda t: (res.setdefault("t", t), fait.set()))
        fait.wait(480)
        print("\n" + (res.get("t") or "ECHEC"))
        return 0
    if "--ecoute" in args:
        duree = float(args[args.index("--ecoute") + 1])
        from .ecoute import Capture, Decoupeur, Transcripteur
        tr = Transcripteur(lambda c, t, f, lg: f and print(f"{c} [{lg}] {t}"), A.lexique(P.dossier() / "arbre" / "lexique.txt"))
        cap = Capture(Decoupeur("eux", tr.soumettre), Decoupeur("moi", tr.soumettre))
        cap.demarrer()
        print(f"Écoute {duree:.0f} s")
        time.sleep(duree)
        cap.arreter()
        tr.arreter()
        return 0
    return verifier(arbre)


if __name__ == "__main__":
    sys.exit(main())
