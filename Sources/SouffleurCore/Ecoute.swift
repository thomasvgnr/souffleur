import AVFAudio
import AVFoundation
import CoreAudio
import CoreMedia
import Foundation
import ScreenCaptureKit
import Speech

public enum Canal: Sendable { case eux, moi }

/// Deux moteurs d'Apple. Le premier suit mieux la parole courante, le second tient compte du vocabulaire.
public enum MoteurVocal: Sendable { case parole, dictee }

public struct Segment: Sendable {
    public let canal: Canal
    public let texte: String
    public let final: Bool
}

public enum Niveau {
    public static func rms(_ b: AVAudioPCMBuffer) -> Float? {
        guard let c = b.floatChannelData?[0], b.frameLength > 0 else { return nil }
        var somme: Float = 0
        let n = Int(b.frameLength)
        for i in 0..<n { somme += c[i] * c[i] }
        return (somme / Float(n)).squareRoot()
    }
}

public enum ErreurEcoute: Error, CustomStringConvertible {
    case langueIndisponible(String)
    case pasDeFormat
    case pasDEcran
    public var description: String {
        switch self {
        case .langueIndisponible(let l): return T("Langue %@ non installée", l)
        case .pasDeFormat: return T("Format audio indisponible")
        case .pasDEcran: return T("Aucun écran trouvé")
        }
    }
}

/// Transcription sur le Mac avec le moteur d'Apple. L'audio n'est jamais écrit sur le disque.
public final class Transcripteur: @unchecked Sendable {
    public let canal: Canal
    public var surSegment: (@Sendable (Segment) -> Void)?
    public private(set) var dernierResultat = Date()

    private var analyseur: SpeechAnalyzer?
    private var entree: AsyncStream<AnalyzerInput>.Continuation?
    private var format: AVAudioFormat?
    private var convertisseur: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?
    private var tache: Task<Void, Never>?
    private let verrou = NSLock()

    public let moteur: MoteurVocal

    public init(canal: Canal, moteur: MoteurVocal = .parole) {
        self.canal = canal
        self.moteur = moteur
    }

    public static func langueInstallee(_ locale: Locale) async -> Bool {
        let voulu = locale.identifier(.bcp47)
        return await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == voulu }
    }

    /// Le téléchargement du modèle de langue se fait seulement à ta demande.
    public static func installerLangue(_ locale: Locale) async throws {
        let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        if let demande = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await demande.downloadAndInstall()
        }
    }

    public func demarrer(locale: Locale, vocabulaire: [String]) async throws {
        if moteur == .parole {
            guard await Transcripteur.langueInstallee(locale) else {
                throw ErreurEcoute.langueIndisponible(locale.identifier(.bcp47))
            }
        }
        _ = try? await AssetInventory.reserve(locale: locale)
        let contexte = AnalysisContext()
        contexte.contextualStrings[.general] = Array(vocabulaire.prefix(100))
        let (flux, suite) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let canal = self.canal
        func signaler(_ t: String, _ final: Bool) {
            dernierResultat = Date()
            let n = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty { surSegment?(Segment(canal: canal, texte: n, final: final)) }
        }
        let a: SpeechAnalyzer
        let fmt: AVAudioFormat?
        switch moteur {
        case .parole:
            let m = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
            fmt = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [m])
            a = SpeechAnalyzer(inputSequence: flux, modules: [m], options: nil, analysisContext: contexte)
            tache = Task { do { for try await r in m.results { signaler(String(r.text.characters), r.isFinal) } } catch {} }
        case .dictee:
            let m = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
            fmt = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [m])
            a = SpeechAnalyzer(inputSequence: flux, modules: [m], options: nil, analysisContext: contexte)
            tache = Task { do { for try await r in m.results { signaler(String(r.text.characters), r.isFinal) } } catch {} }
        }
        guard let fmt else { throw ErreurEcoute.pasDeFormat }
        verrou.lock()
        analyseur = a
        entree = suite
        format = fmt
        convertisseur = nil
        sourceFormat = nil
        verrou.unlock()
        dernierResultat = Date()
    }

    public func recevoir(_ buffer: AVAudioPCMBuffer) {
        verrou.lock()
        defer { verrou.unlock() }
        guard let suite = entree, let cible = format else { return }
        if buffer.format == cible {
            suite.yield(AnalyzerInput(buffer: buffer))
            return
        }
        if convertisseur == nil || sourceFormat != buffer.format {
            convertisseur = AVAudioConverter(from: buffer.format, to: cible)
            sourceFormat = buffer.format
        }
        guard let conv = convertisseur else { return }
        let rapport = cible.sampleRate / buffer.format.sampleRate
        let capacite = AVAudioFrameCount(Double(buffer.frameLength) * rapport + 32)
        guard let sortie = AVAudioPCMBuffer(pcmFormat: cible, frameCapacity: capacite) else { return }
        var fourni = false
        var erreur: NSError?
        conv.convert(to: sortie, error: &erreur) { _, statut in
            if fourni { statut.pointee = .noDataNow; return nil }
            fourni = true
            statut.pointee = .haveData
            return buffer
        }
        if erreur == nil, sortie.frameLength > 0 { suite.yield(AnalyzerInput(buffer: sortie)) }
    }

    public func arreter() async {
        verrou.lock()
        let suite = entree
        let a = analyseur
        entree = nil
        analyseur = nil
        verrou.unlock()
        suite?.finish()
        try? await a?.finalizeAndFinishThroughEndOfInput()
        tache?.cancel()
        tache = nil
    }
}

/// Le son qui sort du Mac, donc la voix des autres, quelle que soit l'application du call.
public final class CaptureSysteme: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    public var surBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?
    public var surArret: (@Sendable (String) -> Void)?
    private var flux: SCStream?
    private let file = DispatchQueue(label: "souffleur.audio.systeme")

    public func demarrer() async throws {
        let contenu = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let ecran = contenu.displays.first else { throw ErreurEcoute.pasDEcran }
        let filtre = SCContentFilter(display: ecran, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 16000
        config.channelCount = 1
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 2, timescale: 1)
        let s = SCStream(filter: filtre, configuration: config, delegate: self)
        try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: file)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: file)
        try await s.startCapture()
        flux = s
    }

    public func arreter() async {
        try? await flux?.stopCapture()
        flux = nil
    }

    public func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sb.isValid, sb.numSamples > 0, let b = CaptureSysteme.pcm(sb) else { return }
        surBuffer?(b)
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        surArret?(error.localizedDescription)
    }

    static func pcm(_ sb: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let desc = sb.formatDescription?.audioStreamBasicDescription else { return nil }
        var asbd = desc
        guard let fmt = AVAudioFormat(streamDescription: &asbd) else { return nil }
        let n = AVAudioFrameCount(sb.numSamples)
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n) else { return nil }
        buf.frameLength = n
        let st = CMSampleBufferCopyPCMDataIntoAudioBufferList(sb, at: 0, frameCount: Int32(n), into: buf.mutableAudioBufferList)
        return st == noErr ? buf : nil
    }
}

/// Ton micro, pour suivre ta lecture et donner ton côté de la conversation à l'IA.
/// Il écoute le micro du call, ou celui du Mac. Jamais un micro Bluetooth d'office :
/// l'ouvrir ferait passer le casque en basse qualité, et on entendrait moins bien les autres.
public final class CaptureMicro: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    public var surBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?
    public private(set) var micro = ""
    private let session = AVCaptureSession()
    private let sortie = AVCaptureAudioDataOutput()
    private let file = DispatchQueue(label: "souffleur.audio.micro")

    private static func choisir() -> AVCaptureDevice? {
        let tous = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
        let bluetooth = [Int32(bitPattern: kAudioDeviceTransportTypeBluetooth), Int32(bitPattern: kAudioDeviceTransportTypeBluetoothLE)]
        let filaires = tous.filter { !bluetooth.contains($0.transportType) && !$0.localizedName.lowercased().contains("iphone") }
        return filaires.first { $0.isInUseByAnotherApplication }
            ?? filaires.first { $0.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn) }
            ?? filaires.first
    }

    public func demarrer() throws {
        guard let appareil = CaptureMicro.choisir() else { throw ErreurEcoute.pasDeFormat }
        let entree = try AVCaptureDeviceInput(device: appareil)
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        guard session.canAddInput(entree), session.canAddOutput(sortie) else {
            session.commitConfiguration()
            throw ErreurEcoute.pasDeFormat
        }
        session.addInput(entree)
        session.addOutput(sortie)
        sortie.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: true,
        ]
        sortie.setSampleBufferDelegate(self, queue: file)
        session.commitConfiguration()
        session.startRunning()
        micro = appareil.localizedName
    }

    public func arreter() {
        session.stopRunning()
    }

    public func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard sb.isValid, sb.numSamples > 0, let b = CaptureSysteme.pcm(sb) else { return }
        surBuffer?(b)
    }
}
