import Foundation

/// What a model is able to do. Anything not listed is hidden in the UI and
/// refused by the controller, so an unknown device can never be sent a write
/// that was only ever verified on a different model.
enum DeviceFeature: String, CaseIterable {
    case battery, firmware, soundMode, ancLevel, equaliser, customEQ, multipoint
}

/// A verified family of write commands. Read-only profiles deliberately have
/// no control protocol, even if their state blob can be partially decoded.
enum DeviceControlProtocol {
    case space2, r50iNC
}

/// Everything that varies between Soundcore models.
///
/// Profiles describe only behavior verified on real hardware. The current
/// device family shares the frame codec and RFCOMM transport, but a future
/// model may require a different transport or command codec as well as different
/// state offsets.
struct DeviceProfile {
    /// ASCII model code as reported inside the state blob, e.g. "1402".
    let modelCode: String
    /// Substrings matched against the Bluetooth name for first-guess detection.
    let nameMatches: [String]
    let displayName: String

    /// Fixed RFCOMM channels, in preference order. A3959 uses its SDP UUID instead.
    let rfcommChannels: [UInt8]

    let minStateLength: Int
    let batteryOffset: Int
    /// Battery is reported 0–9 on the Apple accessory scale; percent is
    /// (level + 1) * 10.
    let batteryMax: Int
    let firmwareRange: ClosedRange<Int>
    let modelRange: ClosedRange<Int>

    let eqPresetOffset: Int?
    let eqBandsStart: Int?
    let eqBandCount: Int
    let ancModeOffset: Int?
    /// ANC level lives in the high nibble of this byte.
    let ancLevelOffset: Int?
    let hostCountOffset: Int?

    /// Per-model mapping of sound mode to its wire value.
    let soundModeValues: [UInt8: ANCMode]
    let features: Set<DeviceFeature>
    let controlProtocol: DeviceControlProtocol?

    func supports(_ f: DeviceFeature) -> Bool { features.contains(f) }
    var allowsWrites: Bool { controlProtocol != nil }
}

extension DeviceProfile {
    /// Soundcore Space 2 (D1402). Every offset here was confirmed against real
    /// hardware — see docs/protocol-map.md.
    static let space2 = DeviceProfile(
        modelCode: "1402",
        nameMatches: ["space 2", "space2"],
        displayName: "Soundcore Space 2",
        rfcommChannels: [30],
        minStateLength: 92,
        batteryOffset: 0,
        batteryMax: 9,
        firmwareRange: 2...6,
        modelRange: 7...10,
        eqPresetOffset: 23,
        eqBandsStart: 25,
        eqBandCount: 8,
        ancModeOffset: 71,
        ancLevelOffset: 72,
        hostCountOffset: 91,
        soundModeValues: [0x00: .noiseCancelling, 0x01: .transparency, 0x02: .normal],
        features: [.battery, .firmware, .soundMode, .ancLevel, .equaliser, .customEQ, .multipoint],
        controlProtocol: .space2
    )

    static let r50iNC = DeviceProfile(
        modelCode: "3959", nameMatches: ["r50i nc", "r50i-nc", "p30i"],
        displayName: "Soundcore R50i NC", rfcommChannels: [],
        minStateLength: 71, batteryOffset: 2, batteryMax: 9,
        firmwareRange: 6...10, modelRange: 16...19,
        eqPresetOffset: 32, eqBandsStart: 34, eqBandCount: 8,
        ancModeOffset: 64, ancLevelOffset: 65, hostCountOffset: nil,
        soundModeValues: space2.soundModeValues,
        features: [.battery, .firmware, .soundMode, .ancLevel, .equaliser, .customEQ],
        controlProtocol: .r50iNC
    )

    /// Fallback for a Soundcore device we have never verified.
    ///
    /// Battery and firmware fields are tentative on unverified models.
    static let unknown = DeviceProfile(
        modelCode: "",
        nameMatches: ["soundcore", "anker"],
        displayName: "Soundcore device",
        rfcommChannels: [],
        minStateLength: 12,
        batteryOffset: 0,
        batteryMax: 9,
        firmwareRange: 2...6,
        modelRange: 7...10,
        eqPresetOffset: nil,
        eqBandsStart: nil,
        eqBandCount: 0,
        ancModeOffset: nil,
        ancLevelOffset: nil,
        hostCountOffset: nil,
        soundModeValues: [:],
        features: [.battery, .firmware],
        controlProtocol: nil
    )
}

/// The set of models this build knows how to drive.
enum DeviceRegistry {
    static let all: [DeviceProfile] = [.space2, .r50iNC]

    /// Preferred: the model code the device reports about itself.
    static func profile(modelCode: String) -> DeviceProfile? {
        all.first { $0.modelCode == modelCode }
    }

    /// Names that suggest a Soundcore product, used to pick a device out of the
    /// paired list before anything has been read from it.
    static func isLikelySoundcore(_ name: String) -> Bool {
        let n = name.lowercased()
        let hints = ["soundcore", "anker", "space", "liberty", "life ", "q30", "q45",
                     "q20", "a40", "p40", "p30i", "p20", "r50", "sport", "motion", "aerofit"]
        return hints.contains { n.contains($0) }
    }

    /// First guess before any state has been read.
    static func profile(bluetoothName: String) -> DeviceProfile? {
        let n = bluetoothName.lowercased()
        return all.first { p in p.nameMatches.contains { n.contains($0) } }
    }

    /// Resolve against a state blob, falling back to the read-only profile.
    static func resolve(state: [UInt8], bluetoothName _: String) -> DeviceProfile {
        // A Bluetooth name is useful for discovery, but it is not sufficient
        // proof for enabling writes. Only the model code reported by the device
        // may resolve a write-capable profile.
        if R50iNC.matches(state) { return .r50iNC }
        let range = DeviceProfile.space2.modelRange
        if state.count > range.upperBound,
           state[range].elementsEqual(DeviceProfile.space2.modelCode.utf8) {
            return .space2
        }
        return .unknown
    }
}

enum EarbudConnection {
    case leftOnly, rightOnly, both

    init?(host: UInt8, linked: UInt8) {
        switch (host, linked) {
        case (0, 0): self = .leftOnly
        case (1, 0): self = .rightOnly
        case (0, 1), (1, 1): self = .both
        default: return nil
        }
    }
}

/// A state blob decoded through a profile. Optional fields are nil when the
/// model does not expose them.
struct DeviceState: Equatable {
    var battery: Int
    var batteryMax: Int
    var firmware: String
    var model: String
    var eqPreset: UInt8?
    var eqBands: [UInt8]
    var ancMode: UInt8?
    var ancLevel: Int?
    var hostCount: Int
    var rightBattery: Int?
    var soundSettings: [UInt8]?
    var earbudConnection: EarbudConnection?

    var adaptiveANC: Bool { soundSettings?[3] == 1 }

    var lowestBatteryPercent: Int {
        let level: Int
        switch earbudConnection {
        case .leftOnly: level = battery
        case .rightOnly: level = rightBattery ?? battery
        default: level = min(battery, rightBattery ?? battery)
        }
        return batteryPercent(level, max: batteryMax)
    }

    var batteryLabel: String {
        let left = batteryPercent(battery, max: batteryMax)
        guard let rightBattery else { return "\(left)%" }
        let right = batteryPercent(rightBattery, max: batteryMax)
        switch earbudConnection {
        case .leftOnly: return "L \(left)%"
        case .rightOnly: return "R \(right)%"
        default: return "L \(left)%  R \(right)%"
        }
    }
}

func parseState(_ p: [UInt8], profile: DeviceProfile) -> DeviceState? {
    guard p.count >= profile.minStateLength else { return nil }

    func byte(_ i: Int?) -> UInt8? {
        guard let i, i < p.count else { return nil }
        return p[i]
    }
    func ascii(_ r: ClosedRange<Int>) -> String {
        guard r.upperBound < p.count else { return "?" }
        return String(bytes: p[r], encoding: .ascii) ?? "?"
    }

    var bands: [UInt8] = []
    if let start = profile.eqBandsStart, profile.eqBandCount > 0,
       start + profile.eqBandCount <= p.count {
        bands = Array(p[start..<(start + profile.eqBandCount)])
    }

    let buds = profile.controlProtocol == .r50iNC
    if buds && !R50iNC.matches(p) { return nil }
    // On firmware 01.65 factory presets report FF instead of band values.
    if buds, bands.allSatisfy({ $0 == 255 }) {
        bands = eqPresets.values.first { R50iNC.presetID($0.id).first == p[32] }?.bands ?? []
    }
    return DeviceState(
        battery: Int(byte(profile.batteryOffset) ?? 0),
        batteryMax: profile.batteryMax,
        firmware: ascii(profile.firmwareRange),
        model: ascii(profile.modelRange),
        eqPreset: byte(profile.eqPresetOffset),
        eqBands: bands,
        ancMode: byte(profile.ancModeOffset),
        ancLevel: byte(profile.ancLevelOffset).map { Int($0 >> 4) },
        hostCount: Int(byte(profile.hostCountOffset) ?? 1),
        rightBattery: buds ? Int(p[3]) : nil,
        soundSettings: buds ? Array(p[64...70]) : nil,
        earbudConnection: buds ? EarbudConnection(host: p[0], linked: p[1]) : nil
    )
}

/// Battery is reported on the Apple accessory scale (0–9), shown as
/// (level + 1) * 10 percent.
func batteryPercent(_ level: Int, max: Int = 9) -> Int {
    (Swift.max(0, Swift.min(max, level)) + 1) * (100 / (max + 1))
}
