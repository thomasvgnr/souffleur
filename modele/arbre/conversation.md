# Conduire le call | Running the call
ordre: 1

## cv-debut
q fr: Le call commence
q en: The call starts
r fr: Bonjour à tous, merci de nous recevoir.
r en: Hello everyone, thanks for having us.
m: début, start, bonjour, hello, hi, accueil, ouverture, welcome
s: cv-entendre, cv-tour-table, cv-temps, cv-objectif, cv-annoncer-transcription

## cv-entendre
q fr: Vous m'entendez ?
q en: Can you hear me?
r fr: Oui, je vous entends très bien. Et vous, vous m'entendez ?
r en: Yes, I can hear you well. Can you hear me too?
m: entendre, hear, son, audio, micro, mic
s: cv-son, cv-tour-table

## cv-son
q fr: On vous entend mal
q en: You're breaking up
r fr: Désolé, je change de réseau. Dites-moi si c'est mieux.
r en: Sorry about that, let me fix my connection. Tell me if it's better.
m: mal entendre, breaking up, coupe, connexion, connection, réseau, internet, wifi, freeze, lag
s: cv-tour-table

## cv-muet
q fr: Vous êtes en sourdine
q en: You're on mute
r fr: Pardon, je reprends. Est-ce que vous m'entendez maintenant ?
r en: Sorry, let me start again. Can you hear me now?
m: muet, sourdine, mute, muted, micro coupé
s: cv-tour-table

## cv-camera
q fr: Pouvez-vous allumer votre caméra ?
q en: Can you turn your camera on?
r fr: Bien sûr, voilà.
r en: Of course, there you go.
m: caméra, camera, vidéo, video, webcam
s: cv-tour-table

## cv-enregistrer
q fr: Ça vous dérange si on enregistre ?
q en: Do you mind if we record this?
r fr: Pas du tout. Vous pourrez partager les notes ensuite ?
r en: Not at all. Could you share the notes afterwards?
m: enregistrer, record, recording, transcription, Copilot, notes
s: cv-tour-table

## cv-annoncer-transcription
q fr: Tu annonces que tu utilises une transcription
q en: I tell them I'm using transcription
r fr: Pour votre information, j'utilise une transcription en direct pour bien suivre l'échange. Rien n'est enregistré. Si ça vous pose problème, je la coupe.
r en: Just so you know, I use live transcription to follow the conversation properly. Nothing is recorded. If you'd rather I didn't, I'll switch it off.
n: À dire dès le début si l'écoute est activée, et si l'IA l'est aussi, dis qu'un assistant IA suit l'échange.
m: annoncer, transcription, consentement, consent, prévenir, inform, écoute, assistant
s: cv-annoncer-ia, cv-tour-table

## cv-annoncer-ia
q fr: Tu annonces qu'une IA suit le call
q en: I tell them an AI assistant is following the call
r fr: J'utilise aussi un assistant IA qui suit l'échange pour m'aider à répondre avec précision. Je peux le couper si vous préférez.
r en: I also use an AI assistant that follows the conversation. It helps me answer accurately. I can switch it off if you prefer.
m: assistant IA, AI assistant, IA, consentement, consent, prévenir, inform
s: cv-tour-table

## cv-tour-table
q fr: On fait un tour de table ?
q en: Shall we do a quick round of introductions?
r fr: Avec plaisir. Je suis {prenom}, je m'occupe de la partie technique.
n: Adapte ton rôle dans le profil ou ici.
r en: Sure. I'm {prenom}, I look after the technical side.
m: tour de table, introductions, round, présentations, introduce, who's who
s: cv-temps

## cv-temps
q fr: Tu veux vérifier le temps disponible
q en: I want to check how much time we have
r fr: Pour être sûr, combien de temps avons-nous aujourd'hui ?
r en: Just to check, how much time do we have today?
m: temps, time, durée, combien de temps, how long, hard stop, timing
s: cv-objectif

## cv-objectif
q fr: Tu veux cadrer le call
q en: I want to frame the call
r fr: Qu'est-ce qui rendrait ce call vraiment utile pour vous ?
r en: What would make this call really useful for you?
m: objectif, goal, cadrer, attentes, expectations, utile, useful, agenda
s: cv-agenda

## cv-agenda
q fr: Tu proposes un déroulé
q en: I suggest an agenda
r fr: Je vous propose de commencer par votre contexte. Ensuite, je vous montre notre approche. Et on finit par la suite. Ça vous va ?
r en: I suggest we start with your context. Then I'll show you our approach. And we'll finish with next steps. Does that work?
m: déroulé, agenda, plan, ordre du jour, structure, proposal
s: cv-ecran

## cv-ecran
q fr: Tu vas partager ton écran
q en: I'm about to share my screen
r fr: Je partage mon écran. Vous le voyez bien ?
r en: I'll share my screen. Can you see it?
n: Partage une fenêtre, jamais tout l'écran, sinon le prompteur sera visible.
m: partager, share, écran, screen, slides, présentation, demo
s: cv-ecran-non

## cv-ecran-non
q fr: On ne voit pas votre écran
q en: We can't see your screen
r fr: Pardon, je recommence. Une seconde.
r en: Sorry, let me try again. One second.
m: écran, screen, voit pas, can't see, partage, sharing
s: cv-ecran

## cv-reformuler
q fr: Tu reformules pour vérifier
q en: I rephrase to check
r fr: Si je vous comprends bien, vous avez une priorité. C'est d'avoir un chiffre fiable avant votre décision. C'est bien ça ?
r en: If I understand correctly, you have one priority. It's to have a reliable number before your decision. Is that right?
n: Remplace la fin par ce que tu as compris.
m: reformuler, rephrase, comprendre, understand, summarise, correctly
s: cv-exemple-demande, cv-chiffre-demande, cv-priorite

## cv-exemple-demande
q fr: Tu demandes un exemple
q en: I ask for an example
r fr: Pouvez-vous me donner un exemple récent ?
r en: Could you give me a recent example?
m: exemple, example, cas concret, specific
s: cv-chiffre-demande

## cv-chiffre-demande
q fr: Tu demandes un ordre de grandeur
q en: I ask for a rough figure
r fr: Vous avez un ordre de grandeur en tête ?
r en: Do you have a rough figure in mind?
m: ordre de grandeur, rough figure, chiffre, estimate, approximativement
s: cv-priorite

## cv-priorite
q fr: Tu demandes la priorité
q en: I ask for their priority
r fr: Si vous ne pouviez régler qu'une chose, ce serait laquelle ?
r en: If you could fix only one thing, what would it be?
m: priorité, priority, une seule chose, one thing, important

## cv-pourquoi
q fr: Tu veux creuser
q en: I want to dig deeper
r fr: Qu'est-ce qui vous fait dire ça ?
r en: What makes you say that?
m: creuser, dig, pourquoi, why, approfondir
s: cv-exemple-demande

## cv-point
q fr: Tu reconnais un bon point
q en: I acknowledge a good point
r fr: C'est un bon point. Je n'y avais pas pensé sous cet angle.
r en: That's a good point. I hadn't looked at it that way.
m: bon point, good point, intéressant, interesting, reconnaître
s: cv-ajouter

## cv-ajouter
q fr: Tu veux ajouter quelque chose
q en: I want to add something
r fr: Si je peux ajouter un point.
r en: If I can add one thing.
m: ajouter, add, compléter, one thing, point
s: cv-exemple-donne

## cv-interrompre
q fr: Tu veux couper la parole poliment
q en: I want to interrupt politely
r fr: Pardon de vous couper, juste une précision.
r en: Sorry to interrupt, just one quick point.
m: couper, interrompre, interrupt, jump in, parole
s: cv-ajouter

## cv-coupe
q fr: Vous parliez en même temps
q en: We both spoke at once
r fr: Pardon, allez-y.
r en: Sorry, go ahead.
m: en même temps, at the same time, both, allez-y, go ahead, after you
s: cv-reformuler

## cv-revenir
q fr: Tu reviens à la question
q en: I come back to the question
r fr: Pour revenir à votre question.
r en: To come back to your question.
m: revenir, question, come back, réponse
s: cv-exemple-donne

## cv-hors-sujet
q fr: La discussion part trop loin
q en: The discussion is going off track
r fr: C'est un sujet à part entière. On peut le noter et y revenir après ?
r en: That's a topic of its own. Can we note it and come back to it later?
m: hors sujet, off track, off topic, parking, trop loin, tangent
s: cv-revenir

## cv-accord
q fr: Tu es d'accord
q en: I agree
r fr: Je suis tout à fait d'accord.
r en: I completely agree.
m: accord, agree, oui, exactement, exactly, absolutely
s: cv-ajouter

## cv-desaccord
q fr: Tu n'es pas d'accord
q en: I disagree
r fr: Je comprends votre point de vue. Je le vois un peu différemment, et je vous explique pourquoi.
r en: I understand your point of view. I see it a bit differently, and I'll explain why.
m: désaccord, disagree, pas d'accord, différemment, differently, objection
s: cv-exemple-donne

## cv-nuance
q fr: La réponse dépend du contexte
q en: The answer depends on the context
r fr: Ça dépend de votre situation. Dans la plupart des cas oui, mais il y a une exception importante.
r en: It depends on your situation. In most cases yes, but there's one important exception.
m: ça dépend, it depends, nuance, contexte, context, exception
s: cv-exemple-donne

## cv-exemple-donne
q fr: Tu vas donner un exemple
q en: I'm about to give an example
r fr: Je vous donne un exemple rapide.
r en: Let me give you a quick example.
m: exemple, example, illustrer, for instance

## cv-simplifier
q fr: Vous pouvez dire ça plus simplement ?
q en: Can you put that more simply?
r fr: Bien sûr. En gros, on mesure, on vérifie, et on recommande seulement ce qui tient.
r en: Of course. In one sentence, we measure, we check, and we only recommend what holds up.
n: Remplace par la phrase la plus simple de ton métier.
m: plus simplement, more simply, simple, plain English, je ne comprends pas, lost me

## cv-trop-long
q fr: Vous pouvez aller à l'essentiel ?
q en: Can you get to the point?
r fr: Oui, pardon. La réponse courte, c'est oui, sous réserve de voir vos données.
r en: Yes, sorry. The short answer is yes, subject to seeing your data.
n: Adapte la réponse courte, puis arrête-toi.
m: essentiel, to the point, bottom line, en bref, short answer, summary, résumé
s: cv-resumer

## cv-resumer
q fr: Tu résumes le point
q en: I sum up
r fr: Pour résumer, on est d'accord sur l'objectif, et il reste un point à vérifier.
r en: To sum up, we agree on the goal. There's one point left to check.
m: résumer, sum up, summarise, récap, recap
s: cv-suite

## cv-fin-proche
q fr: Il reste peu de temps
q en: We're nearly out of time
r fr: Je vois que le temps passe. On peut se mettre d'accord sur la suite ?
r en: I can see we're nearly out of time. Shall we agree on next steps?
m: fin, plus de temps, out of time, wrap up, conclure, hard stop, deadline
s: cv-suite

## cv-suite
q fr: Tu demandes la suite
q en: I ask about next steps
r fr: Quelle est la suite de votre côté ?
r en: What are the next steps on your side?
m: suite, next steps, prochaines étapes, décision, follow up, what's next
s: cv-qui-suivre, cv-envoyer

## cv-qui-suivre
q fr: Tu demandes le bon contact
q en: I ask who to follow up with
r fr: Qui est la bonne personne à recontacter ?
r en: Who's the right person to follow up with?
m: contact, follow up, recontacter, personne, who
s: cv-envoyer

## cv-envoyer
q fr: Tu promets un compte rendu
q en: I promise a summary
r fr: Je vous envoie un résumé par mail aujourd'hui.
r en: I'll send you a short summary by email today.
m: mail, email, résumé, summary, envoyer, send, compte rendu, notes
s: cv-merci

## cv-merci
q fr: Le call se termine
q en: The call ends
r fr: Merci pour votre temps. C'était un plaisir d'échanger avec vous.
r en: Thank you for your time. It was nice talking to you.
m: fin, end, merci, thank you, au revoir, goodbye, bye, bonne journée, have a good day
s: cv-bonne-journee

## cv-bonne-journee
q fr: Ils disent au revoir
q en: They say goodbye
r fr: Merci, bonne fin de journée à vous.
r en: Thanks, have a great rest of your day.
m: au revoir, goodbye, bye, cheers, take care, bonne journée, have a good one
