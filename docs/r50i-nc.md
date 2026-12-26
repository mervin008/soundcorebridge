# Soundcore R50i NC / P30i (A3959)

The Mac selects the RFCOMM service with UUID
`0CF12D31-FAC3-4553-BD80-D6832E7B395B`. On the tested R50i NC this resolved to
channel 10. Other models can use the same channel for different services.
The Bluetooth name helps discovery. The controller requires the A3959 state
layout and model code before enabling settings. No Space 2 handshake is sent.

## State and controls

Offsets are zero-based within the checksummed `01:01` response payload.

| Bytes | Meaning |
|---|---|
| 0, 1 | Host earbud (0 left, 1 right) and whether the two earbuds are linked |
| 2, 3 | Left and right battery, 0–9 representing 10–100% |
| 6–10, 11–15 | Left and right firmware versions. The panel shows the left version |
| 16–19 | ASCII model code 3959 at the beginning of the serial number |
| 32–33 | EQ preset ID, little endian. Custom is FE FE and Bass Booster is 02 00 |
| 34–41 | Eight visible EQ bands. All FF on a factory preset means use its preset curve |
| 64–70 | Listening mode, packed ANC strengths, second mode byte, ANC type, wind setting, sensitivity and scene |

The seven-byte `06:81` write preserves the current ANC type when changing
listening modes. Choosing a level selects manual ANC. Auto selects adaptive
ANC. The `02:83` EQ write contains a two-byte ID, ten gain bytes and ten
compensation bytes. Only eight gains are user-adjustable.

## Validation

On firmware 01.65 the earbuds returned a 91-byte state payload. Hardware
readback confirmed Normal, adaptive ANC, manual ANC at level 3, Transparency, Signature
EQ and restoration of an eight-band custom curve. Other presets share the
same encoder. This test did not cover a separate P30i unit, single-earbud
operation or the charging case. With a second host connected the RFCOMM
port opened but returned no state until the other host disconnected.

Protocol references include the [OpenSCQ30 A3959 implementation](https://github.com/Oppzippy/OpenSCQ30/tree/b9d2bab0ce94dfd4cfe24ecded80b8c50150f817/lib/src/devices/soundcore/a3959),
[EQ compensation](https://github.com/Oppzippy/OpenSCQ30/blob/b9d2bab0ce94dfd4cfe24ecded80b8c50150f817/lib/src/devices/soundcore/common/structures/volume_adjustments.rs)
and the [R50i NC device report](https://github.com/Oppzippy/OpenSCQ30/issues/149).
