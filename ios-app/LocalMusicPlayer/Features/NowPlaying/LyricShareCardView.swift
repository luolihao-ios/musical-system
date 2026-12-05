import SwiftUI
import UIKit

enum LyricCardStyle: String, CaseIterable, Identifiable {
    case darkGlow
    case paper
    case vinyl

    var id: String { rawValue }

    var title: String {
        switch self {
        case .darkGlow: String(localized: "暗夜流光")
        case .paper: String(localized: "素纸留白")
        case .vinyl: String(localized: "黑胶微粒")
        }
    }
}

@MainActor
struct LyricShareCardView: View {
    let track: TrackSnapshot?
    let lines: [LyricLine]
    let initialIndex: Int?
    @Environment(\.dismiss) private var dismiss

    @State private var selectedOffsets: Set<Int> = []
    @State private var cardStyle: LyricCardStyle = .darkGlow
    @State private var includeTranslation = true
    @State private var coverImage: UIImage?
    @State private var renderedURL: URL?

    private var nonEmptyEntries: [(offset: Int, line: LyricLine)] {
        lines.enumerated().compactMap { offset, line in
            line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : (offset, line)
        }
    }

    private var chosenLines: [LyricLine] {
        selectedOffsets.sorted().compactMap { offset in
            lines.indices.contains(offset) ? lines[offset] : nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    cardPoster
                        .frame(maxWidth: .infinity)
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)

                    Picker("卡片风格", selection: $cardStyle) {
                        ForEach(LyricCardStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)

                    if lines.contains(where: { $0.translation != nil }) {
                        Toggle("附带译文", isOn: $includeTranslation)
                            .tint(PlayerTheme.accent)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("选择歌词（最多 4 句）").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(selectedOffsets.count)/4")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ForEach(nonEmptyEntries, id: \.offset) { entry in
                            let selected = selectedOffsets.contains(entry.offset)
                            Button {
                                if selected {
                                    if selectedOffsets.count > 1 {
                                        selectedOffsets.remove(entry.offset)
                                    }
                                } else if selectedOffsets.count < 4 {
                                    selectedOffsets.insert(entry.offset)
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected ? PlayerTheme.accent : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.line.text)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                        if includeTranslation, let trans = entry.line.translation {
                                            Text(trans)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(10)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(20)
            }
            .background(RefreshBackdrop())
            .navigationTitle("歌词分享卡片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let renderedURL {
                        ShareLink(item: renderedURL) {
                            Label("分享", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .onAppear {
                if selectedOffsets.isEmpty, !nonEmptyEntries.isEmpty {
                    let seed = initialIndex ?? nonEmptyEntries.first!.offset
                    let candidates = nonEmptyEntries.filter { $0.offset >= seed }.prefix(2)
                    selectedOffsets = Set((candidates.isEmpty ? nonEmptyEntries.prefix(2) : Array(candidates)).map(\.offset))
                }
                Task { await loadArtworkAndRender() }
            }
            .onChange(of: selectedOffsets) { _, _ in renderPoster() }
            .onChange(of: cardStyle) { _, _ in renderPoster() }
            .onChange(of: includeTranslation) { _, _ in renderPoster() }
        }
    }

    private var cardPoster: some View {
        posterBody
            .frame(width: 320)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var posterBody: some View {
        let isLight = cardStyle == .paper
        let fg: Color = isLight ? Color(red: 0.14, green: 0.15, blue: 0.18) : .white
        let bg: LinearGradient = {
            switch cardStyle {
            case .darkGlow:
                return LinearGradient(colors: [Color(red: 0.10, green: 0.14, blue: 0.22), PlayerTheme.accent.opacity(0.65), Color(red: 0.08, green: 0.09, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .paper:
                return LinearGradient(colors: [Color(red: 0.98, green: 0.97, blue: 0.94), Color(red: 0.94, green: 0.93, blue: 0.89)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .vinyl:
                return LinearGradient(colors: [Color(red: 0.07, green: 0.07, blue: 0.08), Color(red: 0.16, green: 0.14, blue: 0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }()

        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Group {
                    if let coverImage {
                        Image(uiImage: coverImage).resizable().scaledToFill()
                    } else {
                        ZStack {
                            PlayerTheme.accent.opacity(0.3)
                            Image(systemName: "music.note").foregroundStyle(fg)
                        }
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(track?.title ?? String(localized: "爱乐之城"))
                        .font(.headline.bold())
                        .lineLimit(1)
                    Text(track?.artist.isEmpty == false ? (track?.artist ?? "") : String(localized: "未知歌手"))
                        .font(.caption)
                        .opacity(0.75)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Divider().overlay(fg.opacity(0.18))

            VStack(alignment: .leading, spacing: 12) {
                ForEach(chosenLines) { line in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(line.text)
                            .font(.title3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        if includeTranslation, let trans = line.translation {
                            Text(trans)
                                .font(.footnote)
                                .opacity(0.72)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            HStack {
                Text("爱乐之城 · AiYue City")
                    .font(.caption2.weight(.medium))
                    .opacity(0.55)
                Spacer()
                Image(systemName: "quote.closing")
                    .font(.caption)
                    .opacity(0.45)
            }
            .padding(.top, 6)
        }
        .foregroundStyle(fg)
        .padding(24)
        .background(bg)
    }

    private func loadArtworkAndRender() async {
        if let path = track?.artworkReference {
            if (path.hasPrefix("https://") || path.hasPrefix("http://")), let url = URL(string: path) {
                coverImage = await RemoteImageCache.shared.load(url: url, maxPixelSize: 400)
            } else {
                coverImage = ArtworkImageLoader.image(atPath: path)
            }
        }
        renderPoster()
    }

    private func renderPoster() {
        let renderer = ImageRenderer(content: posterBody.frame(width: 360))
        renderer.scale = 3.0
        guard let image = renderer.uiImage, let data = image.pngData() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aiyue-lyric-card.png")
        try? data.write(to: url, options: .atomic)
        renderedURL = url
    }
}
