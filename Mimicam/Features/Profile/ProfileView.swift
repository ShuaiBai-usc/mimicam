// Owner: P1. Task card: Docs/tasks/P1-07.md
// Figma: Profile (74:1664), My gear sheet (177:3090).
// Keep the type name: the router uses it.

import SwiftUI

struct ProfileView: View {
    @Environment(\.services) private var services
    @Environment(\.openURL) private var openURL
    @State private var projects: [Project] = []
    @State private var gear: [GearKind] = MyGear.load()
    @State private var isEditingGear = false
    @State private var isDemoMode = AppConfig.isDemoMode

    /// Owned gear in the order of the My gear sheet.
    private var ownedGear: [GearKind] { GearDisplay.ownable.filter(gear.contains) }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.sPlus, alignment: .top), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.profile) {
                Text("Profile")
                    .font(DS.Typography.display)
                    .tracking(DS.Tracking.sora * 34)
                    .foregroundStyle(DS.Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                me
                stats
                gearSection
                VStack(spacing: 0) {
                    notificationsRow
                    demoModeRow
                }
            }
            .padding(.top, DS.Spacing.s)
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.l)
        }
        .scrollIndicators(.hidden)
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .task { projects = await services.store.loadAll() }
        .mimicamSheet(isPresented: $isEditingGear, height: DS.Size.gearSheetHeight) {
            MyGearSheet(initial: gear) { edited in
                gear = edited
                MyGear.save(edited)
            }
        }
    }

    // MARK: Me

    /// DESIGN-GAP: the app has no accounts yet, so this shows the person from the Figma frame.
    private var me: some View {
        HStack(spacing: DS.Spacing.row) {
            Text("AR")
                .font(DS.Typography.title)
                .tracking(DS.Tracking.sora * 22)
                .foregroundStyle(DS.Palette.paper)
                .frame(width: DS.Size.avatar, height: DS.Size.avatar)
                .background(DS.Palette.ink, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DS.Spacing.xs / 2) {
                Text("Alex Rivera")
                    .font(DS.Typography.name)
                    .foregroundStyle(DS.Palette.ink)
                Text("@alexmakes")
                    .font(DS.Typography.subtitle)
                    .foregroundStyle(DS.Palette.mute)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Stats

    private var stats: some View {
        HStack(spacing: DS.Spacing.sPlus) {
            StatCard(value: projects.count, label: "Projects")
            StatCard(value: projects.reduce(0) { $0 + $1.analysis.shots.count }, label: "Shots")
            StatCard(value: projects.reduce(0) { $0 + $1.takes.count }, label: "Takes")
        }
    }

    // MARK: My gear

    private var gearSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.profile) {
            HStack {
                Text("My gear")
                    .font(DS.Typography.section)
                    .tracking(DS.Tracking.section)
                    .foregroundStyle(DS.Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Edit") { isEditingGear = true }
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.signal)
                    .accessibilityLabel("Edit my gear")
            }
            // DESIGN-GAP: no empty state in Figma. With no gear the grid is just empty.
            LazyVGrid(columns: columns, alignment: .leading, spacing: DS.Spacing.sPlus) {
                ForEach(ownedGear, id: \.self) { item in
                    ProfileGearTile(gear: item)
                }
            }
        }
    }

    // MARK: Rows

    /// DESIGN-GAP: no notifications screen in Figma. The row opens the app's page in Settings.
    private var notificationsRow: some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } label: {
            ProfileRow(icon: "icon-bell", title: "Notifications") {
                Image("icon-chevron")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconLink, height: DS.Size.iconLink)
                    .foregroundStyle(DS.Palette.graphite)
            }
        }
        .buttonStyle(.plain)
    }

    /// Not in the Figma frame: added below Notifications for the task card's DemoMode switch
    /// (P1 decision, 7 Dec). Same row style, with the Mimicam toggle.
    private var demoModeRow: some View {
        ProfileRow(icon: "icon-sparkle", title: "Demo mode") {
            // The row already shows the title, so the toggle has no visible label of its own.
            Toggle(isOn: $isDemoMode) { EmptyView() }
                .toggleStyle(.mimicam)
                .fixedSize()
                .accessibilityLabel("Demo mode")
        }
        .onChange(of: isDemoMode) { _, on in AppConfig.isDemoMode = on }
    }
}

// MARK: - Parts

/// Mist card with a Sora number and a label: "3 Projects".
private struct StatCard: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs / 2) {
            Text("\(value)")
                .font(DS.Typography.hero)
                .tracking(DS.Tracking.sora * 24)
                .foregroundStyle(DS.Palette.ink)
            Text(label)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.mute)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.row)
        .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.row))
        .accessibilityElement(children: .combine)
    }
}

/// Owned gear on Profile: Mist, icon and label, not tappable.
private struct ProfileGearTile: View {
    let gear: GearKind

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sPlus) {
            Image(GearDisplay.icon(gear))
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.gearIcon, height: DS.Size.gearIcon)
                .foregroundStyle(DS.Palette.ink)
            Text(GearDisplay.title(gear))
                .font(DS.Typography.chip)
                .foregroundStyle(DS.Palette.graphite)
                .lineLimit(1)
        }
        .padding(DS.Spacing.row)
        .frame(maxWidth: .infinity, minHeight: DS.Size.profileTileHeight, alignment: .topLeading)
        .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.row))
        .accessibilityElement(children: .combine)
    }
}

/// 40 pt Mist icon box, a title, and a trailing control.
private struct ProfileRow<Trailing: View>: View {
    let icon: String
    let title: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: DS.Spacing.row) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconNav, height: DS.Size.iconNav)
                .foregroundStyle(DS.Palette.ink)
                .frame(width: DS.Size.rowIcon, height: DS.Size.rowIcon)
                .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.segment))
            Text(title)
                .font(DS.Typography.rowLabel)
                .foregroundStyle(DS.Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.vertical, DS.Spacing.sm)
        .contentShape(Rectangle())
    }
}

// MARK: - My gear sheet (177:3090)

/// Tap what you own; Done saves, the close button discards the changes.
struct MyGearSheet: View {
    let initial: [GearKind]
    let onDone: ([GearKind]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<GearKind> = []

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.sPlus), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.row) {
            SheetHeader(title: "My gear") { dismiss() }
            Text("Tap what you own. It pre-fills every shoot.")
                .font(DS.Typography.subtitle)
                .foregroundStyle(DS.Palette.hint)
            LazyVGrid(columns: columns, alignment: .leading, spacing: DS.Spacing.sPlus) {
                ForEach(GearDisplay.ownable, id: \.self) { item in
                    GearTile(icon: GearDisplay.icon(item), label: GearDisplay.title(item),
                             isOn: selection.contains(item)) {
                        // Faster than the default 0.35 s: a tap should feel instant (device test, 8 Dec).
                        withAnimation(.smooth(duration: 0.15)) {
                            if selection.contains(item) { selection.remove(item) } else { selection.insert(item) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            Button("Done") {
                // Keep gear that is not in the sheet (Window, Phone only) as it was.
                let hidden = initial.filter { !GearDisplay.ownable.contains($0) }
                onDone(hidden + GearDisplay.ownable.filter(selection.contains))
                dismiss()
            }
            .buttonStyle(MimicamButtonStyle(kind: .primary))
            .padding(.bottom, DS.Spacing.sheetBottom - DS.Spacing.screen)
        }
        .onAppear { selection = Set(initial) }
    }
}

#Preview("Profile") {
    NavigationStack { ProfileView() }
        .environment(AppRouter())
        .environment(\.services, LibraryPreviewData.services)
}

#Preview("My gear sheet") {
    SheetContainer {
        MyGearSheet(initial: MockData.gear) { _ in }
    }
}
