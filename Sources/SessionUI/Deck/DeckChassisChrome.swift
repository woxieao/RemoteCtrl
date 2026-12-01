import SwiftUI

/// Full-deck tactile chassis backdrop providing machined aluminum brushing, matte carbon finish,
/// Famicom cream ABS casing, IBM pebble gray, or 1984 Macintosh warm putty with subtle speaker/mold details.
struct DeckChassisBackdrop: View {
    let theme: DeckTheme

    var body: some View {
        ZStack {
            theme.deckBackground.swiftUIColor

            switch theme.chassisOrnament {
            case .cncAnodized:
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.045),
                        Color.clear,
                        Color.black.opacity(0.20)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

            case .thinkPadBezel:
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.03),
                        Color.black.opacity(0.10),
                        Color.black.opacity(0.24)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

            case .suborFamicom:
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.28),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 14)
                    Spacer()
                    Rectangle()
                        .fill(Color(red: 0.62, green: 0.12, blue: 0.14).opacity(0.22))
                        .frame(height: 2)
                }

            case .ibmModelM:
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.18),
                        Color.clear,
                        Color.black.opacity(0.14)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

            case .macBookAluminum:
                ZStack {
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.32),
                            Color.clear,
                            Color.white.opacity(0.12),
                            Color.black.opacity(0.10)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Canvas { ctx, size in
                        // Subtle horizontal CNC brushed aluminum sheen
                        var y: CGFloat = 1
                        while y < size.height {
                            let alpha: Double = (Int(y) % 4 == 0) ? 0.045 : 0.020
                            ctx.fill(
                                Path(CGRect(x: 0, y: y, width: size.width, height: 0.5)),
                                with: .color(Color.white.opacity(alpha))
                            )
                            y += 2.5
                        }
                    }
                    .allowsHitTesting(false)
                }

            case .macintosh1984:
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.16),
                        Color.clear,
                        Color.black.opacity(0.12)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
}

/// Compact iconic hardware faceplate strip docked directly above the keywell.
/// Renders recognizable machine landmarks (Subor red-gold nameplate + cooling vents + red LED,
/// IBM NUM/CAPS/SCRL 3-LED panel + blue stripe badge, ThinkPad glowing red-dot badge,
/// MacBook CNC speaker dot grilles, Macintosh 1984 6-color rainbow emblem).
struct DeckHardwareBezelHeader: View {
    let theme: DeckTheme
    let capsLockOn: Bool

    var body: some View {
        switch theme.chassisOrnament {
        case .cncAnodized:
            cncHeader
        case .thinkPadBezel:
            thinkPadHeader
        case .suborFamicom:
            suborHeader
        case .ibmModelM:
            ibmHeader
        case .macBookAluminum:
            macBookHeader
        case .macintosh1984:
            macintoshHeader
        }
    }

    // MARK: - 1. CNC Obsidian Header

    private var cncHeader: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(Color.white.opacity(0.12))
                .frame(height: 1)
            Text("DECKTOP · CNC 65%")
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .tracking(1.6)
                .foregroundStyle(Color.white.opacity(0.32))
            Capsule()
                .fill(Color.white.opacity(0.12))
                .frame(height: 1)
        }
        .padding(.horizontal, 10)
        .frame(height: 13)
    }

    // MARK: - 2. ThinkPad X220 Header

    private var thinkPadHeader: some View {
        HStack(spacing: 8) {
            // Classic ThinkPad LED micro-dots (Power + CapsLock)
            HStack(spacing: 5) {
                Circle()
                    .fill(Color(red: 0.20, green: 0.85, blue: 0.34))
                    .frame(width: 4.5, height: 4.5)
                    .shadow(color: Color(red: 0.20, green: 0.85, blue: 0.34).opacity(0.8), radius: 2)
                Text("PWR")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.38))

                Circle()
                    .fill(capsLockOn ? Color(red: 0.20, green: 0.85, blue: 0.34) : Color.white.opacity(0.14))
                    .frame(width: 4.5, height: 4.5)
                Text("CAPS")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(capsLockOn ? 0.78 : 0.32))
            }

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.88, green: 0.13, blue: 0.10).opacity(0.65), Color.white.opacity(0.08)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 1.2)

            // Signature ThinkPad badge with glowing red dot over "i"
            HStack(spacing: 0) {
                Text("Th")
                    .font(.system(size: 10.5, weight: .heavy))
                ZStack(alignment: .top) {
                    Text("ı")
                        .font(.system(size: 10.5, weight: .heavy))
                    Circle()
                        .fill(Color(red: 0.94, green: 0.14, blue: 0.10))
                        .frame(width: 3.4, height: 3.4)
                        .shadow(color: Color.red.opacity(0.9), radius: 2.5)
                        .offset(y: -0.5)
                }
                Text("nkPad")
                    .font(.system(size: 10.5, weight: .heavy))
            }
            .foregroundStyle(Color.white.opacity(0.86))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 3))
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
            )
        }
        .padding(.horizontal, 8)
        .frame(height: 17)
    }

    // MARK: - 3. Subor SB-2000 Famicom Learning Computer Header

    private var suborHeader: some View {
        HStack(spacing: 8) {
            // Iconic Famicom slanted cooling vents
            HStack(spacing: 2.5) {
                ForEach(0..<7, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.black.opacity(0.45))
                        .frame(width: 2.5, height: 10)
                        .rotationEffect(.degrees(16))
                }
            }
            .padding(.leading, 4)

            Spacer(minLength: 4)

            // Iconic gold-on-burgundy Subor SB-2000 nameplate
            HStack(spacing: 5) {
                Text("小霸王")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(Color(red: 1.0, green: 0.88, blue: 0.45))
                Text("SUBOR · SB-2000")
                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(Color(red: 1.0, green: 0.94, blue: 0.78))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 1.5)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.48, green: 0.07, blue: 0.09), Color(red: 0.64, green: 0.11, blue: 0.13)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Color(red: 0.92, green: 0.74, blue: 0.28).opacity(0.85), lineWidth: 0.8)
            )

            Spacer(minLength: 4)

            // Glowing red Famicom POWER LED
            HStack(spacing: 4) {
                Text("POWER")
                    .font(.system(size: 7, weight: .heavy, design: .monospaced))
                    .foregroundStyle(Color(red: 1.0, green: 0.90, blue: 0.72))
                Circle()
                    .fill(Color(red: 1.0, green: 0.22, blue: 0.16))
                    .frame(width: 5.5, height: 5.5)
                    .overlay(Circle().stroke(Color.white.opacity(0.65), lineWidth: 0.6))
                    .shadow(color: Color.red.opacity(0.95), radius: 3)
            }
            .padding(.trailing, 4)
        }
        .padding(.horizontal, 6)
        .frame(height: 19)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.68, green: 0.12, blue: 0.14),
                    Color(red: 0.54, green: 0.08, blue: 0.10)
                ],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color(red: 0.90, green: 0.72, blue: 0.26).opacity(0.70), lineWidth: 0.8)
        )
        .padding(.horizontal, 4)
    }

    // MARK: - 4. IBM Model M Mechanical Header

    private var ibmHeader: some View {
        HStack(spacing: 8) {
            // Classic IBM silver-recessed blue striped badge
            HStack(spacing: 4) {
                VStack(spacing: 1.2) {
                    ForEach(0..<4, id: \.self) { _ in
                        Rectangle()
                            .fill(Color(red: 0.06, green: 0.34, blue: 0.70))
                            .frame(width: 12, height: 1.4)
                    }
                }
                Text("MODEL M")
                    .font(.system(size: 8.5, weight: .black, design: .monospaced))
                    .foregroundStyle(Color(red: 0.16, green: 0.18, blue: 0.22))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(red: 0.86, green: 0.85, blue: 0.82), in: RoundedRectangle(cornerRadius: 2.5))
            .overlay(
                RoundedRectangle(cornerRadius: 2.5)
                    .strokeBorder(Color.black.opacity(0.28), lineWidth: 0.8)
            )

            // Recessed horizontal chassis ridge
            VStack(spacing: 1) {
                Rectangle().fill(Color.black.opacity(0.24)).frame(height: 0.8)
                Rectangle().fill(Color.white.opacity(0.55)).frame(height: 0.8)
            }

            // Iconic dark recessed NUM / CAPS / SCRL 3-LED indicator window
            HStack(spacing: 7) {
                ibmLED(label: "NUM", lit: true)
                ibmLED(label: "CAPS", lit: capsLockOn)
                ibmLED(label: "SCRL", lit: false)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color(red: 0.15, green: 0.16, blue: 0.15), in: RoundedRectangle(cornerRadius: 3))
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Color.black.opacity(0.55), lineWidth: 0.9)
            )
        }
        .padding(.horizontal, 6)
        .frame(height: 19)
    }

    private func ibmLED(label: String, lit: Bool) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1)
                .fill(lit ? Color(red: 0.30, green: 0.96, blue: 0.36) : Color(red: 0.16, green: 0.26, blue: 0.17))
                .frame(width: 6, height: 3.5)
                .shadow(color: lit ? Color.green.opacity(0.95) : .clear, radius: 2.5)
            Text(label)
                .font(.system(size: 6.5, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.72))
        }
    }

    // MARK: - 5. MacBook Pro Unibody Aluminum Header

    private var macBookHeader: some View {
        HStack(spacing: 8) {
            speakerDotCluster
            Spacer()
            Capsule()
                .fill(Color.black.opacity(0.14))
                .frame(width: 44, height: 2.5)
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.65), lineWidth: 0.5)
                )
            Spacer()
            speakerDotCluster
        }
        .padding(.horizontal, 10)
        .frame(height: 15)
    }

    private var speakerDotCluster: some View {
        VStack(spacing: 2.2) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2.6) {
                    ForEach(0..<10, id: \.self) { _ in
                        Circle()
                            .fill(Color.black.opacity(0.42))
                            .frame(width: 1.6, height: 1.6)
                    }
                }
            }
        }
    }

    // MARK: - 6. Macintosh 1984 Putty Header

    private var macintoshHeader: some View {
        HStack(spacing: 7) {
            // Iconic 6-color retro rainbow stripe emblem
            VStack(spacing: 0) {
                Color(red: 0.38, green: 0.72, blue: 0.26)
                Color(red: 0.96, green: 0.76, blue: 0.14)
                Color(red: 0.94, green: 0.50, blue: 0.14)
                Color(red: 0.86, green: 0.20, blue: 0.22)
                Color(red: 0.58, green: 0.24, blue: 0.58)
                Color(red: 0.16, green: 0.56, blue: 0.84)
            }
            .frame(width: 11, height: 13)
            .clipShape(RoundedRectangle(cornerRadius: 2.5))
            .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(Color.black.opacity(0.24), lineWidth: 0.6))

            Text("Macintosh 128K")
                .font(.system(size: 10, weight: .semibold, design: .serif))
                .italic()
                .foregroundStyle(Color(red: 0.22, green: 0.19, blue: 0.16))

            // Signature 1984 twin horizontal recessed casing grooves
            VStack(spacing: 2.5) {
                HStack(spacing: 0) {
                    Rectangle().fill(Color.black.opacity(0.22)).frame(height: 0.8)
                }
                HStack(spacing: 0) {
                    Rectangle().fill(Color.white.opacity(0.55)).frame(height: 0.8)
                }
                HStack(spacing: 0) {
                    Rectangle().fill(Color.black.opacity(0.20)).frame(height: 0.8)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 18)
    }
}
