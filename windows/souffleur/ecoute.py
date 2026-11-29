"""Écoute sous Windows : le son du PC (WASAPI en boucle locale) pour les autres, le micro pour toi,
transcrits sur la machine par Whisper (faster-whisper). Rien n'est enregistré sur le disque.

Réglages du profil : `whisper:` (tiny, base, small, medium, large-v3 ; small par défaut),
`whisper_appareil:` (auto, cpu, cuda).
"""
from __future__ import annotations

import queue
import threading
import time

import numpy as np

from . import profil as P

TAUX = 16000


def _mono16k(donnees: bytes, canaux: int, taux: int) -> np.ndarray:
    a = np.frombuffer(donnees, dtype=np.int16).astype(np.float32) / 32768.0
    if canaux > 1:
        a = a.reshape(-1, canaux).mean(axis=1)
    if taux != TAUX and len(a):
        n = int(len(a) * TAUX / taux)
        a = np.interp(np.linspace(0, len(a) - 1, n), np.arange(len(a)), a).astype(np.float32)
    return a


class Decoupeur:
    """Coupe le flux en phrases : une pause de 0,7 s, ou 15 s de parole d'affilée, ferme une phrase."""

    def __init__(self, canal: str, sur_phrase, sur_niveau=None):
        self.canal = canal
        self.sur_phrase = sur_phrase
        self.sur_niveau = sur_niveau
        self.tampon: list[np.ndarray] = []
        self.parle = False
        self.silence = 0.0
        self.bruit = 0.003
        self.dernier_partiel = 0.0

    def recevoir(self, a: np.ndarray):
        if not len(a):
            return
        rms = float(np.sqrt(np.mean(a * a)))
        if self.sur_niveau:
            self.sur_niveau(rms)
        seuil = max(0.008, self.bruit * 3)
        duree = len(a) / TAUX
        if rms > seuil:
            self.parle = True
            self.silence = 0.0
        else:
            self.bruit = 0.98 * self.bruit + 0.02 * rms
            self.silence += duree
        if self.parle:
            self.tampon.append(a)
        total = sum(len(x) for x in self.tampon) / TAUX
        if self.parle and (self.silence >= 0.7 or total >= 15):
            audio = np.concatenate(self.tampon)
            self.tampon, self.parle = [], False
            if total > 0.6:
                self.sur_phrase(self.canal, audio, True)
        elif self.parle and total >= 1.5 and time.time() - self.dernier_partiel > 1.2:
            self.dernier_partiel = time.time()
            self.sur_phrase(self.canal, np.concatenate(self.tampon), False)


class Transcripteur:
    """Un seul modèle Whisper pour les deux canaux. Les phrases finies passent toujours ; un résultat
    partiel n'est calculé que si le modèle est libre, pour ne jamais prendre de retard."""

    def __init__(self, sur_segment, vocabulaire: list[str] | None = None):
        from faster_whisper import WhisperModel
        p = P.profil()
        appareil = p.get("whisper_appareil", "auto")
        calcul = "int8" if appareil == "cpu" else "default"
        self.modele = WhisperModel(p.get("whisper", "small"), device=appareil, compute_type=calcul)
        self.sur_segment = sur_segment
        self.invite = ", ".join(vocabulaire or [])[:400] or None
        self.langue_call = P.code(P.ETRANGERE)
        self.file: queue.Queue = queue.Queue()
        self.partiel: tuple | None = None
        self.verrou = threading.Lock()
        self.actif = True
        threading.Thread(target=self._travail, daemon=True).start()

    def soumettre(self, canal: str, audio: np.ndarray, final: bool):
        if final:
            self.file.put((canal, audio, True))
        elif canal == "eux":
            with self.verrou:
                self.partiel = (canal, audio, False)
            self.file.put(None)

    def arreter(self):
        self.actif = False
        self.file.put(None)

    def _texte(self, audio: np.ndarray, langue: str | None, final: bool) -> tuple[str, str]:
        segs, info = self.modele.transcribe(audio, language=langue, initial_prompt=self.invite, beam_size=1 if not final else 3,
                                            vad_filter=final, condition_on_previous_text=False)
        return " ".join(s.text.strip() for s in segs).strip(), info.language

    def _travail(self):
        codes = {P.code(P.MAISON), P.code(P.ETRANGERE)}
        while self.actif:
            job = self.file.get()
            if job is None:
                with self.verrou:
                    job, self.partiel = self.partiel, None
                if job is None:
                    continue
            canal, audio, final = job
            try:
                if final and P.bilingue():
                    # Un collègue peut te parler dans ta langue : la langue est reconnue, limitée à tes deux langues.
                    texte, lg = self._texte(audio, None, True)
                    if lg not in codes:
                        texte, lg = self._texte(audio, self.langue_call, True)
                else:
                    texte, lg = self._texte(audio, self.langue_call, final)
            except Exception:
                continue
            if texte:
                self.sur_segment(canal, texte, final, lg)


class Capture:
    """Le son du PC et le micro, par PyAudioWPatch (WASAPI). Windows seulement."""

    def __init__(self, decoupeur_eux: Decoupeur, decoupeur_moi: Decoupeur):
        self.eux, self.moi = decoupeur_eux, decoupeur_moi
        self.flux = []
        self.pa = None

    def demarrer(self):
        import pyaudiowpatch as pyaudio
        self.pa = pa = pyaudio.PyAudio()
        boucle = pa.get_default_wasapi_loopback()
        self._ouvrir(pyaudio, boucle, self.eux)
        try:
            micro = pa.get_default_input_device_info()
            self._ouvrir(pyaudio, micro, self.moi)
        except (OSError, IOError):
            pass  # pas de micro : seul le côté des autres est écouté

    def _ouvrir(self, pyaudio, info, dec: Decoupeur):
        canaux = int(info["maxInputChannels"]) or 2
        taux = int(info["defaultSampleRate"])

        def rappel(donnees, n, t, statut):
            dec.recevoir(_mono16k(donnees, canaux, taux))
            return (None, pyaudio.paContinue)

        f = self.pa.open(format=pyaudio.paInt16, channels=canaux, rate=taux, input=True, input_device_index=info["index"],
                         frames_per_buffer=int(taux * 0.1), stream_callback=rappel)
        f.start_stream()
        self.flux.append(f)

    def arreter(self):
        for f in self.flux:
            try:
                f.stop_stream()
                f.close()
            except Exception:
                pass
        self.flux = []
        if self.pa:
            self.pa.terminate()
            self.pa = None
