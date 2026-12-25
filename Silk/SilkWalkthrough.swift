import SwiftUI

struct SilkEmblem: View {
    enum Symbol: String, CaseIterable {
        case photo = "photo.fill"
        case key = "key.fill"
        case share = "square.and.arrow.up"
        case lock = "lock.fill"
    }

    let symbol: Symbol

    var body: some View {
        Image(systemName: symbol.rawValue)
            .font(.system(size: 46, weight: .medium))
            .foregroundStyle(.white)
            .overlay(alignment: .bottomTrailing) {
                if symbol == .photo {
                    Image(systemName: Symbol.lock.rawValue)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.blue)
                        .frame(width: 32, height: 32)
                        .background(.white, in: Circle())
                        .overlay(Circle().stroke(.blue, lineWidth: 2))
                        .offset(x: 7, y: 8)
                }
            }
            .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            .frame(width: 104, height: 104)
            .background {
                RoundedRectangle(cornerRadius: 24)
                    .fill(LinearGradient(
                        colors: [.cyan, .blue, .indigo],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24)
                            .strokeBorder(.white.opacity(0.5), lineWidth: 1)
                    }
                    .shadow(color: .blue.opacity(0.24), radius: 8, y: 5)
            }
            .accessibilityHidden(true)
    }
}

struct SilkWalkthrough: View {
    let finish: () -> Void
    @State private var index = 0

    private struct Page {
        let symbol: SilkEmblem.Symbol
        let title: LocalizedStringResource
        let description: LocalizedStringResource
        let tip: LocalizedStringResource
    }

    private let pages = [
        Page(
            symbol: .photo,
            title: "A message inside a photo",
            description: "Silk encrypts your text on this device, then hides it in tiny color changes in a new PNG. Your original photo stays untouched.",
            tip: "Someone may detect a hidden message. Encryption protects what it says."
        ),
        Page(
            symbol: .key,
            title: "Share a secret first",
            description: "Agree on at least five random words and 16 or more characters. Share the passphrase through a separate trusted channel.",
            tip: "Anyone who knows it can read the message. Silk can’t recover it or verify who sent the photo."
        ),
        Page(
            symbol: .share,
            title: "Send the original PNG",
            description: "Share the exported file at its original size. Resizing, cropping or converting it to JPEG can destroy the message.",
            tip: "Silk can’t recall copies you share. A person viewing a message can still take a screenshot."
        )
    ]

    var body: some View {
        let page = pages[index]
        VStack(spacing: 16) {
            HStack {
                Text("Silk · \(index + 1) of \(pages.count)")
                    .font(.headline)
                Spacer()
                Button("Skip", action: finish)
            }
            ProgressView(value: Double(index + 1), total: Double(pages.count))
                .accessibilityHidden(true)

            ScrollView {
                VStack(spacing: 24) {
                    SilkEmblem(symbol: page.symbol)
                    Text(page.title)
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(page.description)
                        .font(.title3)
                    Text(page.tip)
                        .foregroundStyle(.primary.opacity(0.78))
                        .padding()
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
                .multilineTextAlignment(.center)
                .padding(.vertical)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .id(index)

            HStack {
                if index > 0 {
                    Button("Back") { index -= 1 }
                        .buttonStyle(.bordered)
                }
                Button {
                    if index == pages.count - 1 {
                        finish()
                    } else {
                        index += 1
                    }
                } label: {
                    Text(index == pages.count - 1 ? "Get Started" : "Continue")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(
            colors: [.blue.opacity(0.15), .clear, .indigo.opacity(0.08)],
            startPoint: .top, endPoint: .bottom
        ).ignoresSafeArea())
    }
}
