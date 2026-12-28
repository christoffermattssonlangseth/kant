import PhotosUI
import SwiftUI

// MARK: - Rating

/// One small porcelain plate: the rim with its break, filled cobalt when it counts towards the rating.
struct RatingMark: View {
    let on: Bool
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            Circle()
                .fill(on ? Color.cobalt : Color.surface)
                .padding(size * 0.2)
            Circle()
                .trim(from: 0.05, to: 0.95)
                .stroke(Color.cobalt.opacity(on ? 1 : 0.35),
                        style: StrokeStyle(lineWidth: max(1.5, size * 0.085), lineCap: .round))
                .rotationEffect(.degrees(-62))
        }
        .frame(width: size, height: size)
    }
}

/// Read-only rating: five plates.
struct RatingMarks: View {
    let rating: Int?
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: size * 0.3) {
            ForEach(BakeEntry.ratingRange, id: \.self) { n in
                RatingMark(on: n <= (rating ?? 0), size: size)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(rating.map { "Rated \($0) of 5" } ?? "Not rated")
    }
}

/// Five tappable plates. Tapping the current rating again clears it.
struct RatingPicker: View {
    @Binding var rating: Int?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(BakeEntry.ratingRange, id: \.self) { n in
                Button {
                    withAnimation(.snappy) { rating = rating == n ? nil : n }
                } label: {
                    RatingMark(on: n <= (rating ?? 0), size: 34)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(n) of 5, \(BakeEntry.ratingWords[n - 1])")
                .accessibilityAddTraits(rating == n ? .isSelected : [])
            }
            Spacer(minLength: 8)
            Text(rating.map { BakeEntry.ratingWords[$0 - 1] } ?? "Not rated")
                .font(.system(size: 15, weight: .semibold, design: .serif))
                .foregroundStyle(rating == nil ? Color.muted : Color.cobalt)
                .contentTransition(.opacity)
        }
        .sensoryFeedback(.selection, trigger: rating)
    }
}

// MARK: - Tags

/// Lays chips out left to right, wrapping to new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for (subview, point) in zip(subviews, rows.points) {
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, widest, y + rowHeight)
    }
}

struct TagChip: View {
    let text: String
    let selected: Bool
    var compact = false

    var body: some View {
        Text(text)
            .font(.system(size: compact ? 12 : 14, weight: .semibold))
            .padding(.horizontal, compact ? 9 : 13).padding(.vertical, compact ? 5 : 8)
            .foregroundStyle(selected ? Color.onCobalt : Color.ink)
            .background {
                if selected {
                    Capsule().fill(Color.cobalt)
                } else {
                    Capsule().fill(Color.surface)
                    Capsule().strokeBorder(Color.cobalt.opacity(0.3), lineWidth: 1)
                }
            }
    }
}

/// The quick tags, plus any tags the entry already carries that are no longer in the list.
struct TagPicker: View {
    @Binding var draft: BakeDraft

    var body: some View {
        let all = BakeEntry.quickTags + draft.tags.filter { !BakeEntry.quickTags.contains($0) }
        FlowLayout(spacing: 8) {
            ForEach(all, id: \.self) { tag in
                let on = draft.tags.contains(tag)
                Button { withAnimation(.snappy) { draft.toggle(tag) } } label: {
                    TagChip(text: tag, selected: on)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: draft.tags)
    }
}

// MARK: - Review form

/// Rating, tags, note and photo: shared by "End batch" and editing a journal entry.
struct BakeReviewForm: View {
    @Binding var draft: BakeDraft
    var photos: PhotoStore = .shared

    @State private var picked: PhotosPickerItem?
    @State private var loading = false
    @FocusState private var noteFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            section("Rating") { RatingPicker(rating: $draft.rating) }
            section("What happened") { TagPicker(draft: $draft) }
            section("Note") {
                TextField("A note for next time (optional)", text: $draft.note, axis: .vertical)
                    .lineLimit(3...8)
                    .font(.system(size: 16))
                    .focused($noteFocused)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.surface))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.cobalt.opacity(noteFocused ? 0.6 : 0.18), lineWidth: noteFocused ? 1.5 : 1))
                    // The whole box opens the keyboard, not only the text inside it.
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onTapGesture { noteFocused = true }
                    .accessibilityIdentifier("bakeNote")
            }
            section("Photo") { photoRow }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { noteFocused = false }.fontWeight(.semibold)
            }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            loading = true
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                if let data, let image = UIImage(data: data) {
                    draft.newImage = PhotoStore.downscaled(image)
                }
                loading = false
                picked = nil
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.muted)
            content()
        }
    }

    private var currentImage: UIImage? {
        draft.newImage ?? draft.photo.flatMap { photos.image($0) }
    }

    @ViewBuilder
    private var photoRow: some View {
        if let image = currentImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .frame(height: 190)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button {
                        withAnimation(.snappy) { draft.newImage = nil; draft.photo = nil }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 24))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.white, Color.black.opacity(0.55))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove photo")
                }
                .accessibilityLabel("Photo of the bake")
            PhotosPicker(selection: $picked, matching: .images) {
                Text("Choose another photo")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.cobalt)
            }
        } else {
            PhotosPicker(selection: $picked, matching: .images) {
                HStack(spacing: 10) {
                    if loading { ProgressView() } else { Image(systemName: "photo.badge.plus") }
                    Text(loading ? "Loading photo" : "Add a photo")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.cobalt)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.cobalt.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            }
            .disabled(loading)
        }
    }
}

// MARK: - Main screen pieces

/// The book button beside the wordmark.
struct JournalButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "book.closed")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.cobalt)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Bake journal")
    }
}

/// Compact row under the recipe: the newest journal entry, with "Make again" and a link to all bakes.
struct LastBakeRow: View {
    let bake: BakeEntry
    /// Number of bakes in the journal.
    let count: Int
    var photos: PhotoStore = .shared
    let makeAgain: () -> Void
    let showAll: () -> Void
    @State private var loaded = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                if let name = bake.photo, let image = photos.thumbnail(name) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Last bake · \(bake.date.formatted(.dateTime.day().month()))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.muted)
                        if bake.rating != nil { RatingMarks(rating: bake.rating, size: 11) }
                    }
                    Text(bake.summary)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.ink)
                    if let line = bake.noteFirstLine {
                        Text("“\(line)”")
                            .font(.system(size: 15, design: .serif))
                            .italic()
                            .foregroundStyle(Color.ink.opacity(0.8))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                Button {
                    loaded += 1
                    withAnimation(.snappy) { makeAgain() }
                } label: {
                    Text("Make again")
                        .font(.system(size: 14, weight: .semibold))
                        .fixedSize()
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .foregroundStyle(Color.cobalt)
                        .background(Capsule().strokeBorder(Color.cobalt, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: loaded)
                .accessibilityHint("Loads these settings into the calculator")
            }

            Divider()

            Button(action: showAll) {
                HStack {
                    Label(count == 1 ? "All bakes" : "All \(count) bakes", systemImage: "book.closed")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(Color.cobalt)
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the bake journal")
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.surface))
    }
}

// MARK: - Journal

/// The bake journal: a sheet over the single screen, newest bake first.
struct JournalSheet: View {
    let store: BatchStore
    /// Loads the settings into the calculator and closes the journal.
    let makeAgain: (DoughSettings) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Bake journal")
                            .font(.system(size: 30, weight: .semibold, design: .serif))
                            .foregroundStyle(Color.ink)
                        Text(subtitle)
                            .font(.system(size: 14))
                            .foregroundStyle(Color.muted)
                    }
                    .padding(.bottom, 4)

                    if store.journal.isEmpty {
                        empty
                    } else {
                        ForEach(store.journal) { entry in
                            NavigationLink(value: entry.id) {
                                JournalRow(entry: entry, photos: store.photos)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Make again", systemImage: "arrow.counterclockwise") { makeAgain(entry.settings) }
                                if entry.status != .baking {
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        withAnimation(.snappy) { store.delete(entry.id) }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Color.bg.ignoresSafeArea())
            .navigationTitle("Bake journal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top) {
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .background(Color.bg)
            }
            .navigationDestination(for: UUID.self) { id in
                BakeDetailView(store: store, id: id, makeAgain: makeAgain)
            }
        }
        .tint(.cobalt)
        .presentationBackground(Color.bg)
    }

    private var subtitle: String {
        let n = store.journal.filter { $0.status == .baked }.count
        let rated = store.journal.compactMap(\.rating)
        guard !store.journal.isEmpty else { return "How each bake went, so the next one is better." }
        var text = n == 1 ? "1 bake" : "\(n) bakes"
        if !rated.isEmpty {
            let average = Double(rated.reduce(0, +)) / Double(rated.count)
            text += " · average \(average.formatted(.number.precision(.fractionLength(1)))) of 5"
        }
        return text
    }

    private var empty: some View {
        VStack(spacing: 12) {
            RatingMark(on: false, size: 54)
            Text("No bakes yet")
                .font(.system(size: 19, weight: .semibold, design: .serif))
                .foregroundStyle(Color.ink)
            Text("Every batch you start shows up here with its recipe. When you end it you can rate it, add a note and a photo.")
                .font(.system(size: 14))
                .foregroundStyle(Color.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 24)
    }
}

private struct JournalRow: View {
    let entry: BakeEntry
    let photos: PhotoStore

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Group {
                if let name = entry.photo, let image = photos.thumbnail(name) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        Color.cobalt.opacity(0.07)
                        RatingMark(on: false, size: 30)
                    }
                }
            }
            .frame(width: 68, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(entry.date.formatted(.dateTime.weekday(.abbreviated).day().month().year()))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.muted)
                    Spacer(minLength: 0)
                    if let label = entry.statusLabel {
                        StatusBadge(text: label, live: entry.status == .baking)
                    } else {
                        RatingMarks(rating: entry.rating, size: 11)
                    }
                }
                Text(entry.summary)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.ink)
                if let line = entry.noteFirstLine {
                    Text(line)
                        .font(.system(size: 14, design: .serif))
                        .italic()
                        .foregroundStyle(Color.ink.opacity(0.8))
                        .lineLimit(1)
                } else if !entry.tags.isEmpty {
                    Text(entry.tags.joined(separator: " · "))
                        .font(.system(size: 13))
                        .foregroundStyle(Color.muted)
                        .lineLimit(1)
                }
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.muted)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.surface))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// One bake in full: photo, rating, tags, note, the recipe numbers, and Make again / Edit / Delete.
struct BakeDetailView: View {
    let store: BatchStore
    let id: UUID
    let makeAgain: (DoughSettings) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        Group {
            if let entry = store.entry(id) {
                content(entry)
            } else {
                Color.bg
            }
        }
        .background(Color.bg.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { editing = true }.font(.system(size: 16, weight: .semibold))
            }
        }
        .sheet(isPresented: $editing) {
            if let entry = store.entry(id) {
                EditBakeSheet(entry: entry, photos: store.photos) { draft in store.update(id, with: draft) }
            }
        }
        .confirmationDialog("Delete this bake from the journal?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete bake", role: .destructive) {
                dismiss()
                store.delete(id)
            }
        }
    }

    private func content(_ entry: BakeEntry) -> some View {
        let result = DoughCalculator.calculate(entry.settings)
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let name = entry.photo, let image = store.photos.image(name) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityLabel("Photo of the bake")
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(entry.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.muted)
                    Text(entry.summary)
                        .font(.system(size: 28, weight: .semibold, design: .serif))
                        .foregroundStyle(Color.ink)
                    if let label = entry.statusLabel {
                        StatusBadge(text: label, live: entry.status == .baking)
                    } else {
                        HStack(spacing: 10) {
                            RatingMarks(rating: entry.rating, size: 20)
                            Text(entry.ratingWord ?? "Not rated")
                                .font(.system(size: 15, weight: .semibold, design: .serif))
                                .foregroundStyle(entry.rating == nil ? Color.muted : Color.cobalt)
                        }
                    }
                }

                if !entry.tags.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(entry.tags, id: \.self) { TagChip(text: $0, selected: true, compact: true) }
                    }
                }

                if !entry.note.isEmpty {
                    Text(entry.note)
                        .font(.system(size: 18, design: .serif))
                        .foregroundStyle(Color.ink)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }

                VStack(spacing: 0) {
                    if let started = entry.startedAt {
                        number("Mixed", started.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute()))
                        Divider()
                    }
                    if let age = entry.doughAge {
                        number("Dough age at bake", age)
                        Divider()
                    }
                    number("Pizzas", "\(entry.settings.count) × \(Int(entry.settings.diameterCm)) cm")
                    Divider()
                    number("Crust", entry.settings.glutenFree ? "Gluten-free" : entry.settings.thickness.rawValue)
                    Divider()
                    number("Dough ball", "\(Int(result.ballWeight)) g")
                    Divider()
                    number("Hydration", DoughCalculator.fmtPct(result.hydration))
                    Divider()
                    number("Oven", "\(entry.settings.oven.rawValue), \(entry.settings.ovenC) °C")
                    Divider()
                    number("Yeast", entry.settings.yeast.rawValue + (entry.settings.yeastScale.map { ", \(Int(($0 * 100).rounded())) % of recipe" } ?? ""))
                    Divider()
                    number("Total dough", "\(Int(result.totalDough)) g")
                }
                .padding(.horizontal, 16)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.surface))

                VStack(alignment: .leading, spacing: 0) {
                    Text("Ingredients")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.muted)
                        .padding(.top, 12)
                    ForEach(Array(result.ingredients.enumerated()), id: \.element.id) { i, item in
                        if i > 0 { Divider() }
                        number(item.name, "\(DoughCalculator.fmtGrams(item.grams)) · \(DoughCalculator.fmtPct(item.bakersPercent))")
                    }
                }
                .padding(.horizontal, 16)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.surface))

                VStack(spacing: 10) {
                    Button { makeAgain(entry.settings) } label: {
                        Label("Make again", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(Color.onCobalt)
                            .background(Capsule().fill(Color.cobalt))
                    }
                    .accessibilityHint("Loads these settings into the calculator")
                    if entry.status != .baking {
                        Button("Delete bake", role: .destructive) { confirmDelete = true }
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private func number(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 15)).foregroundStyle(Color.muted)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

struct EditBakeSheet: View {
    let photos: PhotoStore
    let onSave: (BakeDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: BakeDraft

    init(entry: BakeEntry, photos: PhotoStore = .shared, onSave: @escaping (BakeDraft) -> Void) {
        self.photos = photos
        self.onSave = onSave
        _draft = State(initialValue: BakeDraft(entry))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Edit bake")
                    .font(.system(size: 26, weight: .semibold, design: .serif))
                    .foregroundStyle(Color.ink)

                BakeReviewForm(draft: $draft, photos: photos)

                VStack(spacing: 10) {
                    Button {
                        onSave(draft)
                        dismiss()
                    } label: {
                        Text("Save")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(Color.onCobalt)
                            .background(Capsule().fill(Color.cobalt))
                    }
                    Button("Cancel") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Color.muted)
                }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .tint(.cobalt)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.bg)
    }
}

/// "In progress" (jade) or "Not baked" (muted) on a journal entry.
struct StatusBadge: View {
    let text: String
    let live: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(live ? Color.jade : Color.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill((live ? Color.jade : Color.muted).opacity(0.12)))
    }
}
