import SwiftUI

struct BatchLabel: Identifiable {
    let settings: DoughSettings
    let mixedAt: Date

    var id: Date { mixedAt }

    var bakeBy: Date? {
        guard let timer = DoughCalculator.instructions(settings).first(where: \.isFermentation)?.timer else {
            return nil
        }
        return mixedAt.addingTimeInterval(timer.max ?? timer.min)
    }

    @MainActor
    func render() -> UIImage? {
        let artwork = BatchLabelArtwork(label: self)
            .environment(\.colorScheme, .light)
            .dynamicTypeSize(.large)
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 3
        return renderer.uiImage
    }
}

struct BatchLabelSheet: View {
    let label: BatchLabel

    @Environment(\.dismiss) private var dismiss
    @State private var rendering = true
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let image {
                        let artwork = Image(uiImage: image)
                        artwork
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 360)
                            .accessibilityHidden(true)
                        ShareLink(item: artwork, preview: SharePreview("Dough batch label", image: artwork)) {
                            Label("Share label", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 22)
                                .frame(minHeight: 44)
                                .foregroundStyle(Color.onCobalt)
                                .background(Color.cobalt, in: Capsule())
                        }
                    } else if rendering {
                        ProgressView("Preparing label")
                    } else {
                        Text("The batch label couldn’t be rendered.")
                            .foregroundStyle(Color.ink)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            .background(Color.bg)
            .navigationTitle("Batch label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            image = label.render()
            rendering = false
        }
    }
}

private struct BatchLabelArtwork: View {
    let label: BatchLabel

    var body: some View {
        let settings = label.settings
        let ballWeight = Int(DoughCalculator.calculate(settings).ballWeight)

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .trim(from: 0.04, to: 0.96)
                        .stroke(Color.cobalt, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-62))
                    Circle()
                        .strokeBorder(Color.cobalt.opacity(0.45), lineWidth: 1)
                        .padding(5)
                }
                .frame(width: 32, height: 32)
                Text("Dough")
                    .font(.system(size: 30, weight: .semibold, design: .serif))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("\(settings.count) × \(ballWeight) g")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("\(settings.thickness.rawValue) · \(settings.oven.rawValue)")
                    .font(.subheadline.weight(.medium))
            }

            Rectangle()
                .fill(Color.cobalt.opacity(0.3))
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 6) {
                dateRow("Mixed", date: label.mixedAt)
                if let bakeBy = label.bakeBy {
                    dateRow("Bake by", date: bakeBy)
                }
            }
            .font(.subheadline)
        }
        .padding(22)
        .frame(width: 340, alignment: .leading)
        .foregroundStyle(Color.ink)
        .background(.white)
        .overlay {
            Rectangle()
                .strokeBorder(Color.cobalt.opacity(0.35), lineWidth: 1)
        }
    }

    private func dateRow(_ title: String, date: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .fontWeight(.semibold)
            Spacer(minLength: 0)
            Text(date.formatted(date: .abbreviated, time: .shortened))
                .monospacedDigit()
        }
    }
}
