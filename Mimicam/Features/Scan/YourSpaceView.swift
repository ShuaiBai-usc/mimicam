// Your space (indoors) and Your light (outdoors): the summary after the scan.
// Owner: P4. Task cards: Docs/tasks/P4-01.md, P4-06.md, P4-07.md
// Figma: Your space (193:2966). Your light reuses its layout (DESIGN-GAP: no frame).
//
// Deviations from Figma:
// - The fourth tile is Light (P4-06, PRD SC-7) instead of Walls: RoomPlan has no wall color.
// - The share button in the nav bar is left out: no share sheet is designed for it.
// DESIGN-GAP: "Save this space" / "Saved as …" row under the banner (saved spaces).

import SwiftUI

struct YourSpaceView: View {
    let room: RoomScan
    let plan: ShotPlan?
    let light: LightReading?
    let isOutdoor: Bool
    let sun: SunPosition.Reading?
    let goldenHour: String?
    let planChanged: Bool
    /// The saved space this room is, if any.
    var savedName: String? = nil
    /// Offered when the room can be saved as a named space.
    var onSave: (() -> Void)? = nil
    var onBack: () -> Void
    var onContinue: () -> Void

    private let tileColumns = [GridItem(.flexible(), spacing: DS.Spacing.s), GridItem(.flexible(), spacing: DS.Spacing.s)]

    var body: some View {
        VStack(spacing: 0) {
            navBar
            ScrollView {
                VStack(spacing: DS.Spacing.sm) {
                    card
                    LazyVGrid(columns: tileColumns, spacing: DS.Spacing.s) {
                        ForEach(tiles, id: \.label) { tile in
                            statTile(value: tile.value, label: tile.label)
                        }
                    }
                    banner
                    saveRow
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.s)
            }
            Button("Continue", action: onContinue)
                .buttonStyle(MimicamButtonStyle(kind: .primary))
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.s)
        }
        .background(DS.Palette.paper)
    }

    // MARK: Parts

    private var navBar: some View {
        ZStack {
            Text(isOutdoor ? "Your light" : "Your space")
                .font(DS.Typography.navTitle)
                .foregroundStyle(DS.Palette.ink)
            HStack {
                IconButton(icon: "icon-back", label: "Back", size: .nav, action: onBack)
                Spacer()
            }
        }
        .frame(height: DS.Size.navBarHeight)
        .padding(.horizontal, DS.Spacing.m)
    }

    private var card: some View {
        ZStack {
            if isOutdoor {
                SunDial(sun: sun)
            } else {
                RoomPreview(room: room, plan: plan)
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1.2, contentMode: .fit)
        .background(DS.Palette.night, in: RoundedRectangle(cornerRadius: DS.Radius.panel))
        .overlay(alignment: .topLeading) {
            if !isOutdoor {
                InstructionPill(text: "Fits your room", systemImage: "checkmark")
                    .padding(DS.Spacing.sm)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if isOutdoor ? sun != nil : !room.windows.isEmpty {
                HStack(spacing: DS.Spacing.xsPlus) {
                    Circle().fill(DS.Palette.signal).frame(width: 7, height: 7)
                    Text(isOutdoor ? "Sun" : "Window").font(DS.Typography.label)
                }
                .foregroundStyle(DS.Palette.paper)
                .padding(.horizontal, DS.Spacing.sm)
                .frame(height: CaptureLayout.pillHeight)
                .background(DS.Palette.scrim, in: Capsule())
                .padding(DS.Spacing.sm)
            }
        }
    }

    private func statTile(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(DS.Typography.section)
                .foregroundStyle(DS.Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(DS.Typography.detail)
                .foregroundStyle(DS.Palette.mute)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.m)
        .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.field))
    }

    private var banner: some View {
        HStack(spacing: DS.Spacing.s) {
            Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                .foregroundStyle(DS.Palette.signal)
            Text(bannerText)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.ink)
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.sm)
        .background(DS.Palette.signalSoft, in: RoundedRectangle(cornerRadius: DS.Radius.suggestion))
    }

    @ViewBuilder
    private var saveRow: some View {
        if let savedName {
            HStack(spacing: DS.Spacing.s) {
                Image(systemName: "bookmark.fill").foregroundStyle(DS.Palette.ink)
                Text("Saved as \(savedName)")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.ink)
                Spacer(minLength: 0)
            }
            .padding(DS.Spacing.sm)
            .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.suggestion))
        } else if let onSave {
            Button("Save this space", action: onSave)
                .buttonStyle(MimicamButtonStyle(kind: .secondary))
        }
    }

    // MARK: Words

    private struct Tile {
        var value: String
        var label: String
    }

    private var tiles: [Tile] {
        let lightTile = Tile(value: light.map(LightAdvisor.summary) ?? "Not measured", label: "Light")
        if isOutdoor {
            guard let sun else {
                return [Tile(value: "Unknown", label: "Sun"), lightTile]
            }
            let quality = SunPosition.quality(elevation: sun.elevation)
            return [
                Tile(value: "\(SunPosition.compassName(sun.azimuth)) · \(Int(sun.elevation.rounded()))°", label: "Sun"),
                Tile(value: quality.title, label: "Light quality"),
                Tile(value: goldenHour ?? "—", label: "Golden hour"),
                lightTile,
            ]
        }
        let roomValue = String(format: "%.1f × %.1f m", room.size.x, room.size.z)
        let tableValue = room.table.map { String(format: "%.1f m", max($0.size.x, $0.size.z)) } ?? "Not found"
        return [
            Tile(value: roomValue, label: "Room"),
            Tile(value: windowSide, label: "Window light"),
            Tile(value: tableValue, label: "Table"),
            lightTile,
        ]
    }

    /// Where the window is for someone at the plan's camera, looking at the subject.
    private var windowSide: String {
        guard let window = room.windows.first else { return "None" }
        let camera = plan?.camera.position ?? Vec3(x: 0, y: 0, z: 1)
        // Angle of the window around the subject, from the subject-to-camera direction.
        let angle = GuidanceEngine.normalize(GuidanceEngine.planBearing(x: window.center.x, z: window.center.z)
                                             - GuidanceEngine.planBearing(x: camera.x, z: camera.z))
        if abs(angle) < 45 { return "Behind you" }
        if abs(angle) > 135 { return "Facing you" }
        return angle > 0 ? "Right" : "Left"
    }

    private var bannerText: String {
        if isOutdoor {
            if sun == nil { return "Location is off: guidance works without the sun" }
            return SunPosition.quality(elevation: sun?.elevation ?? 0).advice
        }
        return planChanged ? "Lights and camera repositioned for your room" : "Your room fits this shot as it is"
    }
}

// MARK: - Room preview

/// Isometric sketch of the scanned room: floor, walls, window, table, the plan's
/// lights and the phone. Drawn like the 3D card in 193:2966.
private struct RoomPreview: View {
    let room: RoomScan
    let plan: ShotPlan?

    var body: some View {
        Canvas { context, size in
            let halfX = room.size.x / 2, halfZ = room.size.z / 2
            let floorY = -0.75
            let span = max(room.size.x, room.size.z, 1)
            let scale = min(size.width, size.height) / (span * 1.25)
            let center = CGPoint(x: size.width / 2, y: size.height * 0.56)
            func point(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
                CGPoint(x: center.x + (x - z) * scale * 0.866,
                        y: center.y + (x + z) * scale * 0.5 - y * scale)
            }
            let line = DS.Palette.paper.opacity(0.35)

            // Floor and two back walls.
            var floor = Path()
            floor.move(to: point(-halfX, floorY, -halfZ))
            floor.addLine(to: point(halfX, floorY, -halfZ))
            floor.addLine(to: point(halfX, floorY, halfZ))
            floor.addLine(to: point(-halfX, floorY, halfZ))
            floor.closeSubpath()
            context.fill(floor, with: .color(DS.Palette.paper.opacity(0.05)))
            context.stroke(floor, with: .color(line), lineWidth: 1)
            let top = floorY + room.size.y * 0.6
            var walls = Path()
            for corner in [(-halfX, -halfZ), (halfX, -halfZ), (-halfX, halfZ)] {
                walls.move(to: point(corner.0, floorY, corner.1))
                walls.addLine(to: point(corner.0, top, corner.1))
            }
            walls.move(to: point(-halfX, top, halfZ))
            walls.addLine(to: point(-halfX, top, -halfZ))
            walls.addLine(to: point(halfX, top, -halfZ))
            context.stroke(walls, with: .color(line), lineWidth: 1)

            // Windows: a Signal outline on their wall.
            for window in room.windows {
                let along = (x: -window.facing.z, z: window.facing.x)
                let w = window.width / 2, h = window.height / 2
                let c = window.center
                var outline = Path()
                outline.move(to: point(c.x - along.x * w, c.y - h, c.z - along.z * w))
                outline.addLine(to: point(c.x + along.x * w, c.y - h, c.z + along.z * w))
                outline.addLine(to: point(c.x + along.x * w, c.y + h, c.z + along.z * w))
                outline.addLine(to: point(c.x - along.x * w, c.y + h, c.z - along.z * w))
                outline.closeSubpath()
                context.stroke(outline, with: .color(DS.Palette.signal), lineWidth: 2)
            }

            // Table top and legs.
            if let table = room.table {
                let tx = table.size.x / 2, tz = table.size.z / 2
                var top = Path()
                top.move(to: point(-tx, 0, -tz))
                top.addLine(to: point(tx, 0, -tz))
                top.addLine(to: point(tx, 0, tz))
                top.addLine(to: point(-tx, 0, tz))
                top.closeSubpath()
                context.fill(top, with: .color(DS.Palette.paper.opacity(0.12)))
                context.stroke(top, with: .color(DS.Palette.paper.opacity(0.6)), lineWidth: 1)
                var legs = Path()
                for corner in [(-tx, -tz), (tx, -tz), (tx, tz), (-tx, tz)] {
                    legs.move(to: point(corner.0, 0, corner.1))
                    legs.addLine(to: point(corner.0, floorY, corner.1))
                }
                context.stroke(legs, with: .color(line), lineWidth: 1)
            }

            guard let plan else { return }
            // Lights.
            for light in plan.lights {
                let p = point(light.position.x, light.position.y, light.position.z)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)),
                             with: .color(DS.Palette.paper))
            }
            // Phone and its view cone toward the subject.
            let camera = point(plan.camera.position.x, plan.camera.position.y, plan.camera.position.z)
            let subject = point(0, 0, 0)
            var cone = Path()
            cone.move(to: camera)
            cone.addLine(to: subject)
            context.stroke(cone, with: .color(DS.Palette.signal), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            var phone = Path()
            phone.move(to: CGPoint(x: camera.x, y: camera.y - 7))
            phone.addLine(to: CGPoint(x: camera.x - 7, y: camera.y + 6))
            phone.addLine(to: CGPoint(x: camera.x + 7, y: camera.y + 6))
            phone.closeSubpath()
            context.fill(phone, with: .color(DS.Palette.paper))
        }
    }
}

// MARK: - Sun dial

/// Outdoors: a compass seen from above with the sun at its bearing; the closer to
/// the center, the higher the sun. DESIGN-GAP: no frame for this card.
private struct SunDial: View {
    let sun: SunPosition.Reading?

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) * 0.38
            let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.stroke(ring, with: .color(DS.Palette.paper.opacity(0.35)), lineWidth: 1)
            let inner = radius * 2 / 3
            context.stroke(Path(ellipseIn: CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2)),
                           with: .color(DS.Palette.paper.opacity(0.15)), lineWidth: 1)
            for (label, angle) in [("N", 0.0), ("E", 90.0), ("S", 180.0), ("W", 270.0)] {
                let r = radius + 14
                let a = angle * .pi / 180
                context.draw(Text(label).font(DS.Typography.micro).foregroundStyle(DS.Palette.paper.opacity(0.6)),
                             at: CGPoint(x: center.x + sin(a) * r, y: center.y - cos(a) * r))
            }
            guard let sun, sun.elevation > -6 else { return }
            let distance = radius * (1 - max(0, min(90, sun.elevation)) / 90)
            let a = sun.azimuth * .pi / 180
            let p = CGPoint(x: center.x + sin(a) * distance, y: center.y - cos(a) * distance)
            var ray = Path()
            ray.move(to: center)
            ray.addLine(to: p)
            context.stroke(ray, with: .color(DS.Palette.signal.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            context.fill(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)), with: .color(DS.Palette.signal))
            context.fill(Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)), with: .color(DS.Palette.paper))
        }
    }
}

#Preview("Your space") {
    YourSpaceView(room: MockData.room, plan: MockData.analysis.shots.first?.plan,
                  light: LightReading(lumens: 900, kelvin: 5800), isOutdoor: false, sun: nil, goldenHour: nil,
                  planChanged: true, onBack: {}, onContinue: {})
}

#Preview("Your light") {
    YourSpaceView(room: OutdoorSession.openAir, plan: MockData.analysis.shots.first?.plan,
                  light: LightReading(lumens: 1400, kelvin: 6200), isOutdoor: true,
                  sun: SunPosition.Reading(azimuth: 236, elevation: 7), goldenHour: "Starts 4:08 PM",
                  planChanged: false, onBack: {}, onContinue: {})
}
