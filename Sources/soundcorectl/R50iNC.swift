import Foundation

// Soundcore A3959 (R50i NC / P30i). Wire layout and reference vectors:
// https://github.com/Oppzippy/OpenSCQ30/tree/master/lib/src/devices/soundcore/a3959
enum R50iNC {
    static func matches(_ bytes: [UInt8]) -> Bool {
        guard bytes.count >= 71, bytes[16...19].elementsEqual("3959".utf8),
              bytes[8] == 46, bytes[13] == 46, bytes[64] <= 2,
              bytes[67] <= 2 else { return false }
        return [6,7,9,10,11,12,14,15].allSatisfy { (48...57).contains(bytes[$0]) }
    }

    static func soundPacket(_ mode: ANCMode, level: UInt8?, adaptive: Bool, state: DeviceState?) throws -> [UInt8] {
        guard var settings = state?.soundSettings, settings.count == 7 else {
            throw ProbeError("Read the R50i NC sound settings before changing modes")
        }
        // Preserve adaptive strength, wind reduction, sensitivity and scene.
        settings[0] = mode.rawValue
        settings[2] = mode.rawValue
        if adaptive {
            guard mode == .noiseCancelling, level == nil else { throw ProbeError("Adaptive ANC requires nc without a manual level") }
            settings[3] = 1
        } else if mode == .noiseCancelling, let level {
            guard (1...5).contains(level) else { throw ProbeError("ANC level must be 1–5") }
            settings[1] = (level << 4) | (settings[1] & 15)
            settings[3] = 0
        }
        return Frame.encode(Command(6, 0x81), payload: settings)
    }

    static func presetID(_ id: [UInt8]) -> [UInt8] {
        id == [0x7e, 0x7e] ? [2, 0] : id
    }

    static func eqPacket(id: [UInt8], bands: [UInt8]) throws -> [UInt8] {
        guard id.count == 2, bands.count == 8 else { throw ProbeError("Invalid A3959 EQ") }
        let preset = presetID(id)
        let body = preset + bands + [120, 120] + compensation(bands) + [120, 0]
        return Frame.encode(Command(2, 0x83), payload: body)
    }

    // Eight-band DRC response. Store just the upper triangle of the
    // symmetric filter, in units of 1/1000000 per input step.
    static func compensation(_ bands: [UInt8]) -> [UInt8] {
        let coefficients = [
            [126000,-60350,17700,-4940,3450,-1970,750,-217],
            [164350,-68850,20400,-6800,4500,-2350,750],
            [164350,-68850,20800,-7000,4500,-1970],
            [164350,-69700,20800,-6800,3450],
            [164350,-68850,20400,-4940],
            [164350,-68850,17700],
            [173850,-60350],
            [150000]
        ]
        return bands.indices.map { row in
            var total = 0
            for column in bands.indices {
                let gain = coefficients[min(row, column)][abs(row - column)]
                total += (Int(bands[column]) - 120) * gain
            }
            return UInt8(clamping: 120 + Int((Double(total) / 1_000_000).rounded()))
        }
    }
}
