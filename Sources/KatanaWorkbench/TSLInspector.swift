import Foundation

enum TSLInspectionError: LocalizedError {
    case invalidFormat
    case missingTones
    case unsupportedDevice(String)

    var errorDescription: String? {
        switch self {
        case .invalidFormat: "This is not a readable BOSS .tsl liveset."
        case .missingTones: "This liveset contains no named tones."
        case .unsupportedDevice(let device): "This liveset targets \(device). Import a KATANA MkII liveset for your amp."
        }
    }
}

struct TSLInspection {
    let device: String
    let toneNames: [String]
}

enum TSLInspector {
    static func inspect(_ bytes: Data) throws -> TSLInspection {
        guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let device = root["device"] as? String else {
            throw TSLInspectionError.invalidFormat
        }
        guard device == "KATANA MkII" else { throw TSLInspectionError.unsupportedDevice(device) }
        guard let data = root["data"] as? [Any], !data.isEmpty else { throw TSLInspectionError.invalidFormat }
        var names: [String] = []
        collectNames(in: data, into: &names)
        guard !names.isEmpty else { throw TSLInspectionError.missingTones }
        return .init(device: root["device"] as? String ?? "Unknown device", toneNames: names)
    }

    private static func collectNames(in value: Any, into names: inout [String]) {
        if let dictionary = value as? [String: Any] {
            if let parameters = dictionary["paramSet"] as? [String: Any] {
                let encodedName = parameters.first { $0.key.hasSuffix("PatchName") }?.value as? [String]
                let decodedName = encodedName.flatMap(decodePatchName)
                let namedField = dictionary["name"] as? String
                let name = decodedName ?? namedField ?? "Tone \(names.count + 1)"
                names.append(name)
                return
            }
            for child in dictionary.values where !(child is String) {
                collectNames(in: child, into: &names)
            }
        } else if let array = value as? [Any] {
            for child in array { collectNames(in: child, into: &names) }
        }
    }

    private static func decodePatchName(_ hexBytes: [String]) -> String? {
        let bytes = hexBytes.compactMap { UInt8($0, radix: 16) }
        guard bytes.count == hexBytes.count else { return nil }
        let name = String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
}
