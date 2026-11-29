# Exemple, Acme Filters | Example, Acme Filters
ordre: 10
partenaire: Paul
participants: Jane Doe (client, finance director), Marc Petit (client, IT), Paul (your partner, owns the price and the contract)
ia: oui

## ex-delai
q fr: Combien de temps prend le projet ?
q en: How long does the project take?
r fr: Six semaines en tout. Deux pour les données, trois pour le modèle, une pour les recommandations.
r en: Six weeks in total. Two for the data, three for the model, one for the recommendations.
m: durée, délai, combien de temps, how long, timeline, weeks, semaines, planning
s: ex-donnees

## ex-donnees
q fr: De quelles données avez-vous besoin ?
q en: What data do you need from us?
r fr: Les factures des trois dernières années, ligne par ligne. Et la liste des prix, avec ses dates de changement.
r en: The invoices for the last three years, line by line. And the price list, with the dates it changed.
m: données, data, besoin, need, factures, invoices, prix, price list, extraction
s: ex-acces

## ex-acces
q fr: Vous aurez accès à nos systèmes ?
q en: Will you have access to our systems?
r fr: En lecture seule, et seulement à ce qu'on a listé. Votre équipe informatique garde la main.
r en: Read-only, and only to what we listed. Your IT team stays in control.
m: accès, access, systèmes, systems, sécurité, security, lecture seule, read-only, IT
s: ex-prix

## ex-prix
q fr: Combien ça coûte ?
q en: How much does it cost?
r fr: Je laisse {partenaire} vous répondre sur le prix et le contrat.
r en: I'll let {partenaire} answer on the price and the contract.
n: Ce n'est pas ton sujet : laisse la parole à ton partenaire.
m: prix, price, coût, cost, budget, combien, how much, fee, tarif
