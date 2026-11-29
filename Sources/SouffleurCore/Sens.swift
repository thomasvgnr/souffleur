import Accelerate
import Foundation
import NaturalLanguage

/// Modèle de sens d'Apple, sur le Mac. Il sert à reconnaître une question reformulée.
final class Sens: @unchecked Sendable {
    struct Matrice: Sendable {
        let dimension: Int
        let docs: Int
        var lignes: [Float]
        var doc: [Int32]
        var poids: [Float]

        func similarites(_ v: [Float]) -> [Double] {
            var res = [Double](repeating: 0, count: docs)
            guard !doc.isEmpty else { return res }
            var produit = [Float](repeating: 0, count: doc.count)
            vDSP_mmul(lignes, 1, v, 1, &produit, 1, vDSP_Length(doc.count), 1, vDSP_Length(dimension))
            for i in 0..<doc.count {
                let d = Int(doc[i])
                res[d] = max(res[d], Double(produit[i] * poids[i]))
            }
            return res
        }
    }

    private let modele: NLContextualEmbedding
    private let verrou = NSLock()

    init?() {
        guard let m = NLContextualEmbedding(script: .latin), m.hasAvailableAssets, (try? m.load()) != nil else { return nil }
        modele = m
    }

    func vecteur(_ s: String, _ l: Lang) -> [Float]? {
        verrou.lock()
        defer { verrou.unlock() }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let r = try? modele.embeddingResult(for: t, language: Langues.nl(l)) else { return nil }
        var somme = [Double](repeating: 0, count: modele.dimension)
        var n = 0
        r.enumerateTokenVectors(in: t.startIndex..<t.endIndex) { v, _ in
            for i in 0..<v.count { somme[i] += v[i] }
            n += 1
            return true
        }
        guard n > 0 else { return nil }
        let norme = sqrt(somme.reduce(0) { $0 + $1 * $1 })
        return somme.map { Float($0 / max(norme, 1e-9)) }
    }

    /// Chaque phrase n'est calculée qu'une fois : le cache garde les vecteurs déjà connus.
    func matrices(_ noeuds: [Node]) -> [Lang: Matrice] {
        let dim = modele.dimension
        let dossier = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Souffleur")
        let fichier = dossier.appendingPathComponent("vecteurs-\(Sens.empreinte(modele.modelIdentifier)).bin")
        var cache: [UInt64: [Float]] = [:]
        if let d = try? Data(contentsOf: fichier) {
            let pas = 8 + dim * 4
            d.withUnsafeBytes { b in
                var o = 0
                while o + pas <= d.count {
                    let cle = b.loadUnaligned(fromByteOffset: o, as: UInt64.self)
                    let v = (0..<dim).map { b.loadUnaligned(fromByteOffset: o + 8 + $0 * 4, as: Float.self) }
                    cache[cle] = v
                    o += pas
                }
            }
        }
        let avant = cache.count
        var res: [Lang: Matrice] = [:]
        for l in Lang.allCases {
            var m = Matrice(dimension: dim, docs: noeuds.count, lignes: [], doc: [], poids: [])
            for (i, n) in noeuds.enumerated() {
                var phrases: [(String, Float)] = [(n.q[l], 1)]
                phrases += (n.variantes[l] ?? []).map { ($0, 1) }
                phrases.append((n.r.map { $0[l] }.joined(separator: " "), 0.86))
                for (texte, poids) in phrases where !texte.isEmpty {
                    let cle = Sens.cle(l.code + texte)
                    var v = cache[cle]
                    if v == nil {
                        v = vecteur(texte, l)
                        cache[cle] = v
                    }
                    guard let v else { continue }
                    m.lignes += v
                    m.doc.append(Int32(i))
                    m.poids.append(poids)
                }
            }
            res[l] = m
        }
        if cache.count != avant {
            var brut = Data(capacity: cache.count * (8 + dim * 4))
            for (c, v) in cache {
                withUnsafeBytes(of: c) { brut.append(contentsOf: $0) }
                v.withUnsafeBufferPointer { brut.append(Data(buffer: $0)) }
            }
            try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
            try? brut.write(to: fichier, options: .atomic)
        }
        return res
    }

    static func cle(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for o in s.utf8 {
            h ^= UInt64(o)
            h = h &* 0x100000001b3
        }
        return h
    }

    static func empreinte(_ s: String) -> String { String(cle(s), radix: 16) }
}
