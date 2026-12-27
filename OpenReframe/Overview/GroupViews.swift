// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Above the Shots of a Group. A tap picks all of them, or none.
struct GroupHeading: View {
    let group: ShotGroup
    /// How many of its Shots are picked.
    let picked: Int
    let action: () -> Void

    private var isAll: Bool { picked == group.shots.count }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(verbatim: group.letter).lettering(.pictureTag)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 22, minHeight: 22)
                    .foregroundStyle(picked > 0 ? .onStrong : .overPicture)
                    .background(picked > 0 ? .strong : .stage.opacity(0.64), in: .rect(cornerRadius: 5))
                HeadingWords(name: "Gruppe \(group.letter)", count: group.shots.count)
                circle
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.tap)
        .accessibilityLabel("Gruppe \(group.letter), \(Texts.shots(group.shots.count))")
        .accessibilityValue(isAll ? "alle gewählt" : picked > 0 ? "\(picked) gewählt" : "")
        .accessibilityAddTraits(.isHeader)
    }

    private var circle: some View {
        Circle().strokeBorder(.muted, lineWidth: 1.8)
            .overlay {
                if picked > 0 {
                    Circle().fill(.strong)
                    if isAll { Image(.iconCheck).resizable().frame(width: 15, height: 15).foregroundStyle(.onStrong) } else { Capsule().fill(.onStrong).frame(width: 10, height: 2.4) }
                }
            }
            .frame(width: 22, height: 22)
    }
}

/// "Gruppe A  2 Shots".
struct HeadingWords: View {
    let name: LocalizedStringKey
    let count: Int

    var body: some View {
        // In large text there may be no room for both in one line.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) { words }
            VStack(alignment: .leading, spacing: 0) { words }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var words: some View {
        Text(name).lettering(.group)
        Text(verbatim: Texts.shots(count)).lettering(.small).foregroundStyle(.muted)
    }
}

/// Above the Groups, as long as more may be found. What is there can be used already.
struct LooksPanel: View {
    let looks: ShotLooks
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = Text("\(looks.done) von \(looks.count)").font(Lettering.pill.font(for: typeSize))
        VStack(alignment: .leading, spacing: 9) {
            Text("Sucht noch: \(count) Shots angesehen").lettering(.value)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.raised)
                    Capsule().fill(.strong).frame(width: space.size.width * Double(looks.done) / Double(max(looks.count, 1)))
                }
            }
            .frame(height: 4)
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
        .background(.panel, in: .rect(cornerRadius: Look.radius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ähnliche Shots werden gesucht")
        .accessibilityValue("\(looks.done) von \(looks.count) Shots angesehen")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// "Wohin gehört Shot 16?", at the bottom in place of the buttons, so that the Shots stay in sight.
struct SortPanel: View {
    let project: OpenProject

    var body: some View {
        let overview = project.overview, shots = project.project.shots, picked = overview.picked
        let numbers = shots.indices.filter { picked.contains(shots[$0].start) }.map { $0 + 1 }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                question(numbers).lettering(.question).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                HeaderButton(icon: .iconClose, name: "Schließen", action: overview.stopSorting)
            }
            .padding(EdgeInsets(top: 6, leading: 16, bottom: 0, trailing: 6))
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(overview.targets, id: \.self) { target in button(target) }
                }
                .padding(EdgeInsets(top: 5, leading: 16, bottom: 16, trailing: 16))
            }
            .scrollIndicators(.hidden)
        }
        .background { UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20).fill(.panel).ignoresSafeArea(edges: .bottom) }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, overview.stopSorting)
    }

    private func question(_ numbers: [Int]) -> Text {
        switch numbers.count {
        case 1: Text("Wohin gehört Shot \(numbers[0])?")
        case 2, 3: Text("Wohin gehören Shot \(numbers.dropLast().map(String.init).joined(separator: ", ")) und \(numbers[numbers.count - 1])?")
        default: Text("Wohin gehören \(numbers.count) Shots?")
        }
    }

    private func button(_ target: GroupTarget) -> some View {
        let overview = project.overview
        let group = if case .group(let start) = target { overview.group(of: start) } else { ShotGroup?.none }
        let isHere = group.map { overview.picked.isSubset(of: $0.shots) } ?? false
        return Button { overview.sort(to: target) } label: {
            VStack(spacing: 6) {
                ZStack {
                    Color.raised
                    if let group { picture(group) } else { Icon(target == .new ? .iconPlus : .iconNone) }
                }
                .frame(width: 65, height: 37)
                .clipShape(.rect(cornerRadius: 5))
                .overlay { if isHere { RoundedRectangle(cornerRadius: 8).inset(by: -3.25).stroke(.strong, lineWidth: 2.5) } }
                (group.map { Text("Gruppe \($0.letter)") } ?? Text(target == .new ? "Neue Gruppe" : "Zu keiner"))
                    .lettering(.target).multilineTextAlignment(.center)
            }
            .frame(minWidth: 65, minHeight: 60, alignment: .top)
        }
        .buttonStyle(.tap)
        .accessibilityAddTraits(isHere ? .isSelected : [])
    }

    /// The whole picture: it is about the camera, not about the Crop.
    @ViewBuilder private func picture(_ group: ShotGroup) -> some View {
        let shots = project.project.shots
        if let index = shots.index(at: group.shots[0]) {
            StoredPicture(file: project.pictures.file(for: project.framesOfPicture(shots[index].frames)), version: project.picturesVersion, longSide: 200, fills: true)
                .id(shots[index].start)
        }
    }
}
