import SwiftUI

@MainActor
struct EqualizerSheetView: View {
    var applySettings: ((EqualizerSettings) -> Void)? = nil
    @Bindable var eqStore: EqualizerStore = .shared
    @Bindable var proStore: ProEntitlementStore = .shared
    @Environment(\.dismiss) private var dismiss
    @State private var showPaywall = false

    private var hasPro: Bool { proStore.isPro }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !hasPro {
                        lockedBanner
                    }
                    masterToggleCard
                    presetChipsSection
                    slidersSection
                    speedSection
                }
                .padding(20)
            }
            .background(RefreshBackdrop())
            .navigationTitle("均衡器与音效")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("重置") {
                        eqStore.reset()
                        applySettings?(eqStore.settings)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showPaywall) {
                ProPaywallView(highlightedFeature: .equalizer, store: proStore)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var lockedBanner: some View {
        Button {
            showPaywall = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "crown.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(PlayerTheme.accent, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("升级 Pro 解锁 10 段均衡器与倍速")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    Text("点击订阅 Pro 会员 · 可先预览参数界面")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var masterToggleCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("10 段均衡器").font(.headline)
                    if !hasPro {
                        Text("PRO")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(PlayerTheme.accent, in: Capsule())
                    }
                }
                Text(eqStore.settings.isEnabled
                     ? "\(eqStore.settings.preset.title) · \(eqStore.settings.preset.styleDescription)"
                     : String(localized: "未开启（原声直出）"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(
                "",
                isOn: Binding(
                    get: { hasPro && eqStore.settings.isEnabled },
                    set: { next in
                        guard hasPro else {
                            showPaywall = true
                            return
                        }
                        eqStore.setEnabled(next)
                        applySettings?(eqStore.settings)
                    }
                )
            )
            .labelsHidden()
            .tint(PlayerTheme.accent)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var presetChipsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("音效预设").font(.subheadline.weight(.semibold))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(EqualizerPreset.allCases.filter { $0 != .custom }) { preset in
                        let active = eqStore.settings.preset == preset && (preset == .flat || hasPro)
                        Button {
                            if !hasPro && preset != .flat {
                                showPaywall = true
                                return
                            }
                            eqStore.selectPreset(preset)
                            applySettings?(eqStore.settings)
                        } label: {
                            Text(preset.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(active ? .white : .primary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    active ? AnyShapeStyle(PlayerTheme.accent) : AnyShapeStyle(.regularMaterial),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var slidersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("频段调节 (-12 ~ +12 dB)").font(.subheadline.weight(.semibold))
                Spacer()
                if eqStore.settings.preset == .custom {
                    Text("自定义").font(.caption).foregroundStyle(PlayerTheme.accent)
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(EqualizerSettings.frequencies.indices, id: \.self) { index in
                        let gain = eqStore.settings.gains[index]
                        VStack(spacing: 8) {
                            Text(String(format: "%+.0f", gain))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(abs(gain) > 0.2 ? PlayerTheme.accent : .secondary)
                            Slider(
                                value: Binding(
                                    get: { eqStore.settings.gains[index] },
                                    set: { newValue in
                                        guard hasPro else {
                                            showPaywall = true
                                            return
                                        }
                                        eqStore.setBandGain(at: index, value: newValue)
                                        applySettings?(eqStore.settings)
                                    }
                                ),
                                in: -12...12,
                                step: 0.5
                            )
                            .tint(PlayerTheme.accent)
                            .rotationEffect(.degrees(-90))
                            .frame(width: 110, height: 28)
                            .frame(width: 30, height: 112)

                            Text(EqualizerSettings.bandLabels[index])
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var speedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("播放倍速").font(.subheadline.weight(.semibold))
                if !hasPro {
                    Text("PRO")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(PlayerTheme.accent, in: Capsule())
                }
            }
            HStack(spacing: 8) {
                ForEach(EqualizerStore.supportedRates, id: \.self) { rate in
                    let active = abs(eqStore.settings.playbackRate - rate) < 0.01
                    Button {
                        if !hasPro && abs(rate - 1.0) > 0.01 {
                            showPaywall = true
                            return
                        }
                        eqStore.setPlaybackRate(rate)
                        applySettings?(eqStore.settings)
                    } label: {
                        Text(String(format: "%.2gx", rate))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(active ? .white : .primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                active ? AnyShapeStyle(PlayerTheme.accent) : AnyShapeStyle(.regularMaterial),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
