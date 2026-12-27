// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

// The times in these drawings are those of the mockups, see `docs/mockups/iphone-app/notes.md`.

/// A clip on a timeline falls into its Shots, all at once, and they go to their Groups.
struct ClipDrawing: View {
    let moment: Moment

    private struct Piece: Identifiable {
        let id: Int
        /// The second one is seen as long as the clip is whole, because the piece is so long.
        let pictures: [(image: ImageResource, position: Double)]
        /// In hundredths of the clip.
        let start: Double, length: Double
        let group: Int
        /// Of its Group, in front of it: how many, and how long they are together.
        let before: (count: Int, length: Double)
    }

    private static let pieces: [Piece] = {
        let all: [([(ImageResource, Double)], length: Double, group: Int)] = [
            ([(.tutorialBridge1, 0.24), (.tutorialBridge3, 0.28)], 18, 0), ([(.tutorialWoman1, 0.64)], 10, 1), ([(.tutorialMan1, 0.5)], 11, 2),
            ([(.tutorialBridge6, 0.24), (.tutorialBridge7, 0.26)], 17, 0), ([(.tutorialWoman2, 0.6)], 10, 1), ([(.tutorialMan2, 0.5)], 11, 2),
            ([(.tutorialWoman3, 0.64)], 10, 1), ([(.tutorialBridge2, 0.26)], 13, 0),
        ]
        return all.indices.map { index in
            let (piece, before) = (all[index], all[..<index]), own = before.filter { $0.group == piece.group }
            return Piece(
                id: index, pictures: piece.0.map { (image: $0.0, position: $0.1) }, start: before.reduce(0) { $0 + $1.length }, length: piece.length,
                group: piece.group, before: (own.count, own.reduce(0) { $0 + $1.length })
            )
        }
    }()

    /// Everything that follows from the size of the drawing.
    private struct Plan {
        static let margin: CGFloat = 18, name: CGFloat = 18
        /// A hundredth of the clip, the height of a picture in the clip and in its Group, and from one Group to the next.
        let unit, bar, tile, row: CGFloat
        /// Of the clip and of the first Group.
        let clipTop, groupsTop: CGFloat

        init(_ size: CGSize) {
            unit = (size.width - 2 * Self.margin) / 100
            tile = min(98, (size.height - 104) / 3)
            row = tile + 36
            groupsTop = (size.height - 3 * row + 10) / 2
            bar = min(max(48, 0.14 * size.height), 70)
            clipTop = (size.height - bar - Self.name + 26) / 2
        }
    }

    var body: some View {
        GeometryReader { space in
            let plan = Plan(space.size)
            ZStack(alignment: .topLeading) {
                Color.stage
                timeline(plan).opacity(moment.value([0: 0, 0.25: 1, 1.6: 1, 1.8: 0]))
                ForEach(Self.pieces) { piece($0, plan) }
                name(plan).opacity(moment.value([0: 0, 0.25: 1, 1.1: 1, 1.2: 0]))
                ForEach(0 ..< 3, id: \.self) { group in
                    heading(group).offset(x: Plan.margin, y: plan.groupsTop + CGFloat(group) * plan.row)
                }
                .opacity(moment.value([2.2: 0, 2.5: 1, 4.7: 1, 5: 0]))
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func piece(_ piece: Piece, _ plan: Plan) -> some View {
        let (apart, sorted) = (moment.value([1.2: 0, 1.38: 1], .finger), moment.value([1.65: 0, 2.4: 1], .finger))
        let start = CGPoint(x: Plan.margin + piece.start * plan.unit + (CGFloat(piece.id) * 4 - 14) * apart, y: plan.clipTop)
        let goal = CGPoint(
            x: Plan.margin + piece.before.length * plan.unit + CGFloat(piece.before.count) * 6, y: plan.groupsTop + CGFloat(piece.group) * plan.row + 26
        )
        let (width, height) = (piece.length * plan.unit, plan.bar + (plan.tile - plan.bar) * sorted)
        // Only the ends of the whole clip are round.
        let (first, last) = (piece.id == 0 ? 5 - 2 * apart : 3 * apart, piece.id == Self.pieces.count - 1 ? 5 - 2 * apart : 3 * apart)
        return ZStack(alignment: .topLeading) {
            FilmStill(piece.pictures[0].image, position: piece.pictures[0].position)
            if piece.pictures.count > 1 {
                HStack(spacing: 0) {
                    ForEach(piece.pictures.indices, id: \.self) { index in
                        FilmStill(piece.pictures[index].image, position: piece.pictures[index].position)
                            .overlay(alignment: .leading) { if index > 0 { Color.stage.opacity(0.5).frame(width: 1) } }
                    }
                }
                .opacity(moment.value([1.7: 1, 2: 0]))
            }
        }
        .frame(width: width, height: height)
        .clipShape(.rect(
            topLeadingRadius: first + sorted, bottomLeadingRadius: 4 * sorted, bottomTrailingRadius: 4 * sorted, topTrailingRadius: last + sorted
        ))
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(bottomLeadingRadius: first, bottomTrailingRadius: last).fill(.clip)
                .frame(height: Plan.name)
                .offset(y: plan.bar)
                .opacity(moment.value([1.6: 1, 1.8: 0]))
        }
        .opacity(moment.value([0: 0, 0.25: 1, 4.7: 1, 5: 0]))
        .offset(x: start.x + (goal.x - start.x) * sorted, y: start.y + (goal.y - start.y) * sorted)
    }

    /// The track below the clip, and the ruler above it.
    private func timeline(_ plan: Plan) -> some View {
        ZStack(alignment: .topLeading) {
            Color.panel.frame(height: plan.bar + Plan.name + 10).offset(y: plan.clipTop - 5)
            Canvas { context, size in
                // Eight seconds from one long mark to the next.
                for mark in 0 ... Int(size.width / plan.unit / 100 * 24) {
                    let isLong = mark % 8 == 0, height: CGFloat = isLong ? 11 : 5
                    let line = CGRect(x: CGFloat(mark) * plan.unit * 100 / 24, y: size.height - height, width: 1, height: height)
                    context.fill(Path(line), with: .style(.muted.opacity(isLong ? 0.75 : 0.42)))
                }
            }
            .frame(height: 11)
            .padding(.leading, Plan.margin)
            .offset(y: plan.clipTop - 16)
            ForEach(0 ..< 3, id: \.self) { third in
                Text(verbatim: "01:00:\(["00", "08", "16"][third]):00").lettering(.timecode).foregroundStyle(.muted)
                    .offset(x: Plan.margin + CGFloat(third) * plan.unit * 100 / 3, y: plan.clipTop - 32)
            }
        }
    }

    private func name(_ plan: Plan) -> some View {
        RoundedRectangle(cornerRadius: 5).stroke(.overPicture.opacity(0.34))
            .overlay(alignment: .bottomLeading) {
                Text(verbatim: "Tears_of_Steel_final.mp4").lettering(.clipName).foregroundStyle(.overPicture).padding(.leading, 5).frame(height: Plan.name)
            }
            .frame(width: 100 * plan.unit, height: plan.bar + Plan.name)
            .offset(x: Plan.margin, y: plan.clipTop)
    }

    private func heading(_ number: Int) -> some View {
        let group = ShotGroup(number: number, shots: Self.pieces.filter { $0.group == number }.map(\.id))
        return HStack(spacing: 7) {
            Text(verbatim: group.letter).lettering(.pictureTag).frame(minWidth: 20, minHeight: 20).background(.overPicture.opacity(0.2), in: .rect(cornerRadius: 5))
            Text("Gruppe \(group.letter)").lettering(.overPicture)
            Text(verbatim: Texts.shots(group.shots.count)).lettering(.fieldName).opacity(0.65)
        }
        .foregroundStyle(.overPicture)
        .frame(height: 22)
    }
}

/// One finger moves the Crop, two zoom, and a button puts it back.
struct EditorDrawing: View {
    let moment: Moment

    var body: some View {
        GeometryReader { space in
            let (height, width) = (space.size.height, space.size.height * 9 / 16)
            // How far the picture is from where the finger puts it.
            let away = moment.value([1: 1, 2.4: 0, 6.5: 0, 7.1: 1], .finger)
            let zoom = moment.value([3.8: 1, 5.2: 1.35, 6.5: 1.35, 7.1: 1], .finger)
            ZStack(alignment: .topLeading) {
                Color.stage
                FilmStill(.tutorialPortrait, left: 0.4068 - 0.065 * away, zoom: zoom, anchor: UnitPoint(x: 0.565, y: 0.33))
                    .frame(width: width)
                    .padding(.leading, 14)
                if moment.isStill {
                    SwipeSign().position(x: space.size.width * 0.33, y: height * 0.25)
                } else {
                    let (one, two) = (one, two)
                    one.finger.position(x: 14 + one.x * width, y: one.y * height)
                    two.finger.position(x: 14 + two.x * width, y: two.y * height)
                }
            }
            // On a high card the picture is wider than the card.
            .frame(width: space.size.width, alignment: .leading)
            .overlay(alignment: .bottom) { bar }
            .overlay(alignment: .bottomTrailing) { buttons.padding(EdgeInsets(top: 0, leading: 8, bottom: 60, trailing: 8)) }
        }
        .environment(\.colorScheme, .dark)
    }

    private var one: (x: Double, y: Double, finger: Finger) {
        let isAlone = moment.time < 3
        return (
            isAlone ? moment.value([1: 0.64, 2.4: 0.435], .finger) : moment.value([3.8: 0.44, 5.2: 0.26], .finger),
            isAlone ? 0.26 : moment.value([3.8: 0.38, 5.2: 0.5], .finger),
            Finger(
                opacity: moment.value([0.6: 0, 0.9: 1, 2.4: 1, 2.7: 0, 3.3: 0, 3.6: 1, 5.2: 1, 5.5: 0]),
                scale: moment.value([0.6: 1.3, 0.9: 1, 2.4: 1, 2.7: 1.3, 3.3: 1.3, 3.6: 1, 5.2: 1, 5.5: 1.3])
            )
        )
    }

    private var two: (x: Double, y: Double, finger: Finger) {
        (
            moment.value([3.8: 0.58, 5.2: 0.76], .finger), moment.value([3.8: 0.28, 5.2: 0.16], .finger),
            Finger(opacity: moment.value([3.3: 0, 3.6: 1, 5.2: 1, 5.5: 0]), scale: moment.value([3.3: 1.3, 3.6: 1, 5.2: 1, 5.5: 1.3]))
        )
    }

    /// It runs through a Shot of ten seconds once in a round.
    private var share: Double { moment.time / TutorialCard.editor.duration }

    private var buttons: some View {
        VStack(alignment: .trailing, spacing: 2) {
            NamedButton(name: "Zurücksetzen") {
                PictureButton(shown: .iconReset)
                    .scaleEffect(moment.value([6.2: 1, 6.4: 0.86, 6.7: 1]))
                    .brightness(moment.value([6.2: 0, 6.4: 0.25, 6.7: 0]))
            }
            NamedButton(name: "Ganzes Bild") { PictureButton(shown: .iconWhole) }
            NamedButton(name: "Abspielleiste umschalten") { BarButtonFace(time: Texts.length(share * 10), ground: .raised) }
        }
    }

    private var bar: some View {
        HStack(spacing: 6) {
            Icon(.iconPause).frame(width: 44, height: 44)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    PlayBar.Line()
                    PlayBar.Line(strength: 1).frame(width: share * space.size.width)
                    PlayBar.Knob(x: share * space.size.width)
                }
                .frame(maxHeight: .infinity)
            }
            .padding(.leading, 2)
        }
        .padding(EdgeInsets(top: 4, leading: 4, bottom: 8, trailing: 22))
        .frame(height: 58)
        .foregroundStyle(.overPicture)
        .background(LinearGradient(colors: [.clear, .stage.opacity(0.72)], startPoint: .top, endPoint: .bottom))
    }

    /// A finger that moves to both sides.
    private struct SwipeSign: View {
        var body: some View {
            ZStack {
                Circle().fill(.overPicture.opacity(0.35)).frame(width: 40, height: 40)
                Path { path in
                    path.addEllipse(in: CGRect(x: 55, y: 6, width: 40, height: 40))
                    for (tip, side) in [(8.0, 1.0), (142, -1)] {
                        path.move(to: CGPoint(x: tip + 37 * side, y: 26))
                        path.addLine(to: CGPoint(x: tip, y: 26))
                        path.addLines([CGPoint(x: tip + 9 * side, y: 16), CGPoint(x: tip, y: 26), CGPoint(x: tip + 9 * side, y: 36)])
                    }
                }
                .stroke(.overPicture, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 150, height: 52)
            .shadow(color: .stage.opacity(0.6), radius: 1.5)
        }
    }
}

/// Autoframe puts the Crop on what moves. It jumps there and never glides, because it stands still in every Shot.
struct AutoframeDrawing: View {
    let moment: Moment

    /// Of the Crop, as a share of the whole picture: in the centre, on the arm that moves, on the face.
    private var left: Double {
        switch moment.time {
        case 2.2 ..< 5.8: 0.1118
        case 5.8 ..< 8.8: 0.5418
        default: 0.3418
        }
    }

    private var people: Double { moment.value([4.6: 0, 4.75: 1, 8.4: 1, 8.6: 0]) }

    var body: some View {
        GeometryReader { space in
            let height = min(space.size.width / FilmStill.ratio, space.size.height / 2)
            ZStack {
                Color.stage
                VStack(spacing: 14) {
                    whole.frame(width: height * FilmStill.ratio, height: height)
                    HStack(spacing: 16) {
                        FilmStill(.tutorialArm, left: left).aspectRatio(9 / 16, contentMode: .fit).clipShape(.rect(cornerRadius: 8))
                        choice.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 16)
                    .frame(height: min(216, space.size.height / 2 - 26))
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var whole: some View {
        GeometryReader { space in
            let all = CGRect(origin: .zero, size: space.size)
            let hole = CGRect(x: left * all.width, y: 0, width: FilmStill.crop * all.width, height: all.height)
            ZStack(alignment: .topLeading) {
                Image(.tutorialArm).resizable()
                Path { path in
                    path.addRect(all)
                    path.addRect(hole)
                }
                .fill(.stage.opacity(0.62), style: FillStyle(eoFill: true))
                Rectangle().strokeBorder(.frame, lineWidth: 2).frame(width: hole.width).offset(x: hole.minX)
                Waves().stroke(.overPicture, style: StrokeStyle(lineWidth: 0.0095 * all.width, lineCap: .round))
                    .frame(width: 0.19 * all.width, height: 0.19 * all.width)
                    .shadow(color: .stage.opacity(0.7), radius: 1.5)
                    .scaleEffect(moment.value([0.5: 0.9, 0.8: 1.05, 1.1: 0.95, 1.4: 1.05, 1.7: 0.95, 2: 1.05, 2.5: 1]))
                    .opacity(moment.value([0.5: 0, 0.8: 1, 1.1: 0.35, 1.4: 1, 1.7: 0.35, 2: 1, 2.5: 0]))
                    .position(x: 0.359 * all.width, y: 0.42 * all.height)
            }
        }
    }

    private var choice: some View {
        HStack(spacing: 10) {
            ZStack {
                PictureButton(shown: Attention.movement.icon).opacity(1 - people)
                PictureButton(shown: Attention.people.icon).opacity(people)
                Finger.tap(4.5, at: moment)
            }
            ZStack(alignment: .leading) {
                Text("Was sich bewegt").opacity(1 - people)
                Text("Personen zuerst").opacity(people)
            }
            .lettering(.pill)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.overPicture)
    }

    /// Two bows on each side: here something moves.
    private struct Waves: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                for (x, top, bow) in [(14.0, 18.0, 5.0), (6, 12, 8)] {
                    for (start, side) in [(x, -1.0), (60 - x, 1)] {
                        let height = 60 - 2 * top
                        path.move(to: CGPoint(x: start, y: top))
                        path.addCurve(
                            to: CGPoint(x: start, y: top + height), control1: CGPoint(x: start + bow * side, y: top + 0.3 * height),
                            control2: CGPoint(x: start + bow * side, y: top + 0.7 * height)
                        )
                    }
                }
            }
            .applying(CGAffineTransform(scaleX: rect.width / 60, y: rect.height / 60))
        }
    }
}

/// A tap picks a Group in the overview, and a finger moves all of its Shots.
struct OverviewDrawing: View {
    let moment: Moment

    private typealias Tile = (image: ImageResource, number: Int, seconds: Double)
    private static let picked: [Tile] = [
        (.tutorialBridge1, 1, 2.1), (.tutorialBridge2, 3, 3.4), (.tutorialBridge3, 4, 1.8), (.tutorialBridge4, 6, 2.6),
        (.tutorialBridge5, 8, 4.2), (.tutorialBridge6, 9, 2.2), (.tutorialBridge7, 11, 3.1), (.tutorialBridge8, 13, 1.9),
    ]
    private static let others: [Tile] = [(.tutorialWoman1, 2, 2.3), (.tutorialWoman2, 5, 2), (.tutorialWoman3, 7, 2.4)]
    private static let margin: CGFloat = 14, gap: CGFloat = 10

    private var isPicked: Double { moment.value([1.2: 0, 1.5: 1, 7.2: 1, 7.5: 0]) }

    var body: some View {
        GeometryReader { space in
            let tile = (space.size.width - 2 * Self.margin - 3 * Self.gap) / 4
            // From the centre to where the finger pushes the picture.
            let left = 0.3418 - 0.1773 * moment.value([2.6: 0, 4.2: 1, 7.3: 1, 7.9: 0], .finger)
            VStack(alignment: .leading, spacing: ShotsScreen.groupSpacing) {
                KindChoice(kind: .similar) { _ in }.padding(.bottom, 8 - ShotsScreen.groupSpacing)
                group(0, Self.picked, left: left, picked: isPicked, tile: tile)
                group(1, Self.others, left: 0.3418, picked: 0, tile: tile)
            }
            .padding(EdgeInsets(top: 10, leading: Self.margin, bottom: 0, trailing: Self.margin))
            .frame(width: space.size.width, height: space.size.height, alignment: .top)
            .overlay(alignment: .topLeading) {
                Finger(
                    opacity: moment.value([0.6: 0, 1: 1, 4.2: 1, 4.6: 0]), scale: moment.value([0.6: 1.4, 1: 1.05, 1.15: 0.82, 1.35: 1, 4.2: 1, 4.6: 1.4])
                )
                .position(x: Self.margin + 1.5 * tile + Self.gap + moment.value([2.6: 0, 4.2: 44], .finger), y: 176)
            }
        }
        .background(.ground)
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.line) }
    }

    private func group(_ number: Int, _ tiles: [Tile], left: Double, picked: Double, tile width: CGFloat) -> some View {
        let group = ShotGroup(number: number, shots: tiles.map(\.number))
        return VStack(alignment: .leading, spacing: 0) {
            ZStack {
                GroupHeading(group: group, picked: 0) {}.opacity(1 - picked)
                GroupHeading(group: group, picked: tiles.count) {}.opacity(picked)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: Self.gap), count: 4), alignment: .leading, spacing: ShotsScreen.groupSpacing) {
                ForEach(tiles, id: \.number) { tile in
                    VStack(spacing: 5) {
                        FilmStill(tile.image, left: left)
                            .frame(width: width, height: width * 16 / 9)
                            .clipShape(.rect(cornerRadius: 4))
                            .overlay {
                                Color.clear.overlay(alignment: .topTrailing) { PenMark(kind: .chosen).padding(2) }
                                    .modifier(PickedPicture(isPicked: true))
                                    .opacity(picked)
                            }
                        HStack(spacing: 4) {
                            Text(verbatim: "\(tile.number)").lettering(.shotNumber)
                            Spacer(minLength: 0)
                            Text(verbatim: Texts.length(tile.seconds)).lettering(.shotLength).foregroundStyle(.muted)
                        }
                        .lineLimit(1)
                    }
                }
            }
        }
    }
}

/// "[" and "]" set the two ends of a Movement where the video stands. Then the Crop goes from one to the other.
struct MovementDrawing: View {
    let moment: Moment

    private static let start = Crop(cx: 0.33, cy: 0.5, w: FilmStill.crop, h: 1)
    private static let end = Crop(cx: 0.79, cy: 0.47, w: 0.66 * FilmStill.crop, h: 0.66)
    /// Where the two are on the bar.
    private static let marks = (start: 0.152, end: 0.709)

    private var hasStart: Double { moment.value([1.8: 0, 2.1: 1, 9.6: 1, 9.9: 0]) }
    private var hasEnd: Double { moment.value([4.5: 0, 4.8: 1, 9.6: 1, 9.9: 0]) }

    /// Of the video on the bar.
    private var share: Double {
        let (start, end) = Self.marks
        return moment.time < 6
            ? moment.value([0.4: 0.03, 1.4: start, 2.6: start, 4: end, 5.4: end, 5.9: start], .finger)
            : moment.value([6.2: start, 9: end, 9.9: end, 10: 0.03])
    }

    var body: some View {
        GeometryReader { space in
            let height = space.size.width / FilmStill.ratio
            ZStack(alignment: .topLeading) {
                Color.stage
                picture.frame(height: height).offset(y: min(max(0, (space.size.height - height - 170) / 2), 60))
            }
            .overlay(alignment: .bottomTrailing) {
                NamedButton(name: "Weich oder linear") { PictureButton(shown: .iconTempoSoft) }.padding(.trailing, 8).padding(.bottom, 98)
            }
            .overlay(alignment: .bottom) { bar.padding(.bottom, 6) }
        }
        .environment(\.colorScheme, .dark)
    }

    private var picture: some View {
        GeometryReader { space in
            let all = CGRect(origin: .zero, size: space.size)
            let (start, end) = (Self.start.place(on: all), Self.end.place(on: all))
            // If nothing moves it is on its way.
            let gone = moment.isStill ? 0.5 : moment.value([6.2: 0, 9: 1], .easeInOut)
            let now = CGRect(
                x: start.minX + (end.minX - start.minX) * gone, y: start.minY + (end.minY - start.minY) * gone,
                width: start.width + (end.width - start.width) * gone, height: start.height + (end.height - start.height) * gone
            )
            ZStack(alignment: .topLeading) {
                Image(.tutorialRobot).resizable()
                Path { path in
                    path.addRect(all)
                    path.addRect(start)
                    path.addRect(end)
                }
                .fill(.stage.opacity(0.62), style: FillStyle(eoFill: true))
                .opacity(hasEnd)
                RoundedRectangle(cornerRadius: 2).strokeBorder(.frame, lineWidth: 2)
                    .frame(width: now.width, height: now.height).offset(x: now.minX, y: now.minY)
                    .opacity(moment.value([5.9: 0, 6.1: 1, 9.6: 1, 9.9: 0]))
                box(.start, start).opacity(hasStart)
                box(.end, end).opacity(hasEnd)
            }
        }
    }

    /// As `EndsView` draws it, without the grip.
    private func box(_ end: Framing.End, _ place: CGRect) -> some View {
        let isStart = end == .start
        return Rectangle().strokeBorder(end.colour, style: StrokeStyle(lineWidth: 2, dash: isStart ? [] : [6, 4]))
            .overlay(alignment: isStart ? .topLeading : .bottomTrailing) {
                Text(end.name).lettering(.pictureTag).foregroundStyle(end.colour).padding(.horizontal, 7).frame(minHeight: 22)
                    .background(.stage.opacity(0.72), in: .rect(topLeadingRadius: isStart ? 0 : 7, bottomTrailingRadius: isStart ? 7 : 0))
            }
            .frame(width: place.width, height: place.height)
            .offset(x: place.minX, y: place.minY)
    }

    private var bar: some View {
        HStack(spacing: 0) {
            Icon(.iconPlay).frame(width: 44, height: 44)
            button(.start, tap: 1.75)
            GeometryReader { space in
                let place = { (share: Double) in share * space.size.width }, marks = Self.marks
                ZStack(alignment: .leading) {
                    PlayBar.Line()
                    PlayBar.Line(strength: 0.8).frame(width: place(marks.end - marks.start)).offset(x: place(marks.start)).opacity(hasEnd)
                    PlayBar.Mark(end: .start, x: place(marks.start)).opacity(hasStart)
                    PlayBar.Mark(end: .end, x: place(marks.end)).opacity(hasEnd)
                    PlayBar.Knob(isOnMarks: true, x: place(share))
                }
                .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 10)
            button(.end, tap: 4.45)
        }
        .padding(EdgeInsets(top: 4, leading: 2, bottom: 4, trailing: 4))
        .frame(height: 54)
        .foregroundStyle(.overPicture)
    }

    private func button(_ end: Framing.End, tap: Double) -> some View {
        EndButtonFace(end: end, isPicked: false)
            .overlay { EndButtonFace(end: end, isPicked: true).opacity(moment.value([tap: 0, tap + 0.1: 1, tap + 0.7: 1, tap + 1: 0])) }
            .overlay { Finger.tap(tap, at: moment) }
            .overlay(alignment: end == .start ? .top : .topTrailing) {
                Callout(name: end.name, side: end == .start ? .above : .aboveAtTheEdge, ground: end.colour).fixedSize()
                    .offset(x: end == .start ? 0 : -4, y: -34)
            }
    }
}

/// The interface of another app over the picture, and then the export.
struct ExportDrawing: View {
    let moment: Moment

    private var isOver: Bool { 1.05 ..< 7.7 ~= moment.time }

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .topLeading) {
                Color.stage
                FilmStill(.tutorialPortrait, left: 0.4068)
                    .overlay {
                        OverlayPicture(overlay: .tiktok)
                            .opacity(moment.value([1.05: 0, 1.6: 1, 7.5: 1, 7.85: 0]))
                            .offset(y: moment.value([1.05: 8, 1.6: 0]))
                    }
                    .frame(width: space.size.height * 9 / 16)
                    .padding(.leading, 14)
            }
            .frame(width: space.size.width, alignment: .leading)
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 10) {
                    Pill(name: "Export", isMain: true) {}
                        .scaleEffect(moment.value([4: 1, 4.15: 0.9, 4.4: 1]))
                        .overlay { Finger.tap(4.1, at: moment) }
                    NamedButton(name: "Wie in der App") {
                        PictureButton(shown: .iconOverlay, isOn: isOver).overlay { Finger.tap(1, at: moment) }
                    }
                }
                .padding(EdgeInsets(top: 8, leading: 8, bottom: 0, trailing: 8))
            }
            .overlay(alignment: .bottom) { film.padding(14) }
        }
        .environment(\.colorScheme, .dark)
    }

    /// How far the export is.
    private var film: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack(alignment: .leading) {
                Text("Video wird erstellt").opacity(moment.value([6.25: 1, 6.4: 0]))
                HStack(spacing: 8) {
                    PenMark(kind: .chosen, size: 20)
                    Text("Fertig")
                }
                .opacity(moment.value([6.3: 0, 6.5: 1]))
            }
            .lettering(.pill)
            .foregroundStyle(.overPicture)
            ProgressBar(fraction: moment.value([4.7: 0, 6.2: 1]), height: 5)
        }
        .padding(EdgeInsets(top: 11, leading: 14, bottom: 13, trailing: 14))
        .background(.panel.opacity(0.95), in: .rect(cornerRadius: 12))
        .opacity(moment.value([4.4: 0, 4.7: 1, 7.5: 1, 7.8: 0]))
        .offset(y: moment.value([4.4: 10, 4.7: 0]))
    }

    /// Drawn once for a size, and not again while something else moves.
    private struct OverlayPicture: View {
        let overlay: AppOverlay
        @Environment(\.displayScale) private var scale

        var body: some View {
            GeometryReader { space in
                if space.size.width > 0, space.size.height > 0 { Image(uiImage: OverlayLayer.image(of: overlay, size: space.size, scale: scale)) }
            }
        }
    }
}
