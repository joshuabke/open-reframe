// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Testing
@testable import ReframeCore

extension ShotList {
    init(testing shots: [Shot]) {
        self = ShotList(range: shots[0].start ..< shots.last!.end, cuts: shots.map(\.start)).replacing(with: shots)
    }

    private func replacing(with shots: [Shot]) -> ShotList {
        try! JSONDecoder().decode(ShotList.self, from: JSONEncoder().encode(shots))
    }
}

extension Project {
    static func sample(length: Int = 300, rate: FrameRate = FrameRate(25), name: String = "Film.mov") -> Project {
        let facts = #"""
        {"width": 1920, "height": 1080, "pixelWidth": 1, "pixelHeight": 1, "rotation": 0, "isMirrored": false, "codec": "avc1",
         "bitDepth": 8, "chroma": "4:2:0", "isFullRange": false, "isDecodable": true, "duration": {"value": 7200, "timescale": 600},
         "nominalRate": 25, "edits": [{"start": {"value": 0, "timescale": 600}, "duration": {"value": 7200, "timescale": 600}}]}
        """#
        return Project(
            name: name, fileExtension: "mov", source: try! JSONDecoder().decode(SourceFacts.self, from: Data(facts.utf8)),
            timeline: Timeline(rate: rate, isConstant: true, length: length, zero: MediaTime(value: 0, timescale: 600)),
            targetRatio: .portrait
        )
    }
}

struct ProjectTests {
    // MARK: Search and Range

    @Test(arguments: [1, 300, 20000]) func everySourceWaitsForItsRange(_ length: Int) {
        #expect(Project.sample(length: length).state == .waitingForRange)
    }

    @Test func theSearchFindsTheShots() {
        var project = Project.sample(length: 20000)
        #expect(project.shots.covers(0 ..< 20000))
        project.startSearch(in: 500 ..< 900)
        #expect(project.state == .searchingForCuts && project.range == 500 ..< 900 && project.shots.count == 1)
        project.failSearch()
        #expect(project.state == .failed && project.shots.covers(500 ..< 900))
        project.startSearch(in: 500 ..< 900)
        #expect(project.state == .searchingForCuts)
        project.finishSearch(cuts: [600, 700])
        #expect(project.state == .ready && project.shots.frames == [500 ..< 600, 600 ..< 700, 700 ..< 900])
    }

    /// The search runs a second time if the Proxy is damaged.
    @Test func theSameSearchAgainKeepsEveryShot() {
        var project = Project.sample(length: 900)
        project.finishSearch(cuts: [300, 600])
        project.shots = project.shots.zoomed(1, to: 2).split(at: 450).joinedWithNext(2)
        let shots = project.shots
        project.failSearch()
        project.startSearch(in: project.range)
        #expect(project.state == .searchingForCuts)
        project.finishSearch(cuts: [300, 600])
        #expect(project.shots == shots)
    }

    @Test func anotherRangeKeepsWhatIsStillInIt() {
        var project = Project.sample()
        project.startSearch(in: 50 ..< 200)
        project.finishSearch(cuts: [100, 150])
        // The first Cut is removed, another one added.
        project.shots = project.shots.zoomed(0, to: 2).zoomed(2, to: 3).joinedWithNext(0).split(at: 120)
        let ready = project

        project.startSearch(in: 110 ..< 280)
        #expect(project.state == .searchingForCuts)
        // Behind the Shots that are there everything is open.
        #expect(project.shots.frames == [110 ..< 120, 120 ..< 150, 150 ..< 200] && project.range == 110 ..< 280)
        project.finishSearch(cuts: [130, 150, 240])
        // 130 lies where the user has decided already. 200 was only the end of the old Range, so that Shot goes on.
        #expect(project.shots.frames == [110 ..< 120, 120 ..< 150, 150 ..< 240, 240 ..< 280])
        #expect(project.shots.map(\.framing.zoom) == [2, 2, 3, 1])

        // The old end was a Cut as well.
        project = ready
        project.startSearch(in: 0 ..< 300)
        project.finishSearch(cuts: [20, 50, 100, 150, 200])
        #expect(project.shots.frames == [0 ..< 20, 20 ..< 50, 50 ..< 120, 120 ..< 150, 150 ..< 200, 200 ..< 300])
        #expect(project.shots.map(\.framing.zoom) == [1, 1, 2, 2, 3, 1])

        // Nothing in common.
        project = ready
        project.startSearch(in: 220 ..< 300)
        project.finishSearch(cuts: [250])
        #expect(project.shots == ShotList(range: 220 ..< 300, cuts: [250]))
    }

    @Test func rangesThatChangeNothing() {
        var project = Project.sample()
        project.finishSearch(cuts: [100])
        let ready = project
        project.startSearch(in: 0 ..< 300)
        project.startSearch(in: 300 ..< 400)
        project.startSearch(in: 20 ..< 20)
        project.startSearch(in: -5 ..< 1000)
        #expect(project == ready)
        // A second end of the same search.
        project.finishSearch(cuts: [100])
        #expect(project == ready)
    }

    // MARK: File

    private func object(_ data: Data) throws -> NSDictionary { try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary) }

    private func changed(_ data: Data, _ change: (NSMutableDictionary) -> Void) throws -> Data {
        let json = try JSONSerialization.jsonObject(with: data, options: .mutableContainers) as! NSMutableDictionary
        change(json)
        return try JSONSerialization.data(withJSONObject: json)
    }

    private func edited() -> Project {
        var project = Project.sample()
        project.finishSearch(cuts: [100, 200])
        let path = CropPath(start: KeyCrop(cx: 0.1 + 0.2, cy: 1 / 3, s: 0.9), end: KeyCrop(cx: 0.7, cy: 0.4, s: 1.1))
        project.shots = project.shots.withFraming(Framing(path: path, zoom: 1.7), in: .movement, at: 1).suggested(.centred, at: 2)
        return project
    }

    @Test func theFileGivesTheSameProject() throws {
        let project = edited()
        #expect(try Project(json: project.json()) == project)
        let waiting = Project.sample(length: 100_000)
        #expect(try Project(json: waiting.json()) == waiting)
    }

    @Test func fieldsOfANewerVersionSurvive() throws {
        let newer = try changed(edited().json()) { json in
            json["version"] = 7
            json["look"] = ["name": "warm", "values": [1, 2.5, NSNull(), true, 9_007_199_254_740_993]] as [String: Any]
            json.setValue("x", forKeyPath: "source.maker")
            ((json["source"] as! NSDictionary)["edits"] as! [NSMutableDictionary])[0]["speed"] = 1
            let shots = json["shots"] as! [NSMutableDictionary]
            shots[1]["title"] = "Chorus"
            shots[1].setValue("bounce", forKeyPath: "framings.movement.path.easing")
            shots[1].setValue(["zoom": 1], forKeyPath: "framings.follow")
            shots[2].setValue(5, forKeyPath: "framings.autoframe.model")
        }
        var project = try Project(json: newer)
        #expect(try object(project.json()) == object(newer))

        // They move with the Shot, through edits of every kind.
        let formula = project.formula
        project.name = "Other"
        project.targetRatio = TargetRatio(4, 5)!
        project.shots = project.shots.split(at: 150).split(at: 10).dragged(4, x: 0.1, y: 0, with: formula).likePrevious(4, with: formula)
        let again = try object(project.json())
        let before = try object(newer)
        #expect(again["version"] as? Int == 7 && again["look"] as? NSDictionary == before["look"] as? NSDictionary)
        let shots = try #require(again["shots"] as? [NSDictionary])
        #expect(shots.map { $0["title"] as? String } == [nil, nil, "Chorus", "Chorus", nil])
        #expect(shots.map { $0.value(forKeyPath: "framings.movement.path.easing") as? String } == [nil, nil, "bounce", "bounce", "bounce"])
        #expect(shots[4].value(forKeyPath: "framings.manual.model") as? Int == 5)
        #expect(shots[4].value(forKeyPath: "framings.autoframe.model") as? Int == 5)
        #expect(try Project(json: project.json()) == project)
    }

    /// A Movement from before it had a time goes over its whole Shot, with a soft start and stop.
    @Test func theTimeOfAMovement() throws {
        var project = edited()
        let formula = project.formula, old = String(decoding: try project.json(), as: UTF8.self)
        // Nothing new is written as long as nobody uses it.
        #expect(!old.contains("timing") && project.shots[1].time(with: formula) == 100 ... 199 && project.shots[1].framing.timing.curve == .soft)

        project.shots = project.shots.timed(1, .start, at: 120, with: formula).timed(1, .end, at: 180, with: formula).withCurve(.linear, at: 1)
        let new = String(decoding: try project.json(), as: UTF8.self)
        #expect(new.contains(#""timing":{"curve":"linear","first":120,"last":180}"#))
        #expect(try Project(json: Data(new.utf8)) == project)

        // A version that does not know them keeps them with the Movement, whatever it does to the Shot. So they may lie
        // outside of it or be the wrong way round, and the file can be read all the same.
        for (stored, time) in [
            (#""first":-900,"last":5000"#, 100 ... 199), (#""first":300,"last":400"#, 100 ... 199), (#""first":180,"last":120"#, 100 ... 199), (#""last":150"#, 100 ... 150),
            (#""first":-9223372036854775808,"last":-9223372036854775808"#, 100 ... 199), (#""first":9223372036854775807"#, 100 ... 199),
        ] {
            let text = new.replacingOccurrences(of: #""first":120,"last":180"#, with: stored), odd = try Project(json: Data(text.utf8))
            #expect(odd.shots[1].time(with: formula) == time && odd.shots[1].framing.timing.curve == .linear)
            #expect(try String(decoding: odd.json(), as: UTF8.self) == text)
        }
    }

    @Test func unknownValuesOfEveryKindSurvive() throws {
        let text = String(decoding: try edited().json(), as: UTF8.self)
        let extra = #""new":{"a":true,"b":false,"c":1,"d":0,"e":1.5,"f":-9007199254740993,"g":9223372036854775807,"h":18446744073709551615,"i":0.30000000000000004,"j":1e+300,"k":null,"l":"1","m":[[],{},[true,1,null,{"n":[1]}]]}"#
        let newer = "{" + extra + "," + text.dropFirst()
        let again = String(decoding: try Project(json: Data(newer.utf8)).json(), as: UTF8.self)
        #expect(again.contains(extra))
        // 1.0 and 1 are the same number in JSON.
        let one = "{" + #""new":[1.0,true]"# + "," + text.dropFirst()
        #expect(String(decoding: try Project(json: Data(one.utf8)).json(), as: UTF8.self).contains(#""new":[1,true]"#))
    }

    /// The stored Crops must not drift, however often a Project is opened.
    @Test func everyDigitSurvives() throws {
        var numbers = SeededNumbers(state: 5)
        var project = Project.sample(length: 5000)
        project.finishSearch(cuts: Array(1 ..< 2000))
        for index in 0 ..< 200 {
            let values = (0 ..< 6).map { _ in Double.random(in: 1e-6 ... 1, using: &numbers) }
            let path = CropPath(start: KeyCrop(cx: values[0], cy: values[1], s: values[2]), end: KeyCrop(cx: values[3], cy: values[4], s: values[5]))
            project.shots = project.shots.withFraming(Framing(path: path), in: .movement, at: index)
        }
        // Without a field from another version nothing is read a second time, by the way that has to keep the digits.
        project.unknown["new"] = .bool(true)
        let again = try Project(json: project.json())
        #expect(again == project)
        #expect(try again.json() == project.json())
    }

    /// Against plain reading and writing on the same machine at the same time, so a slow one does not fail. It takes
    /// about 6 times as long; trying every type for every value took more than 30 times.
    @Test func manyShotsAreReadAndWrittenQuickly() throws {
        var project = Project.sample(length: 200_000)
        project.finishSearch(cuts: (1 ..< 2000).map { 100 * $0 })
        project.unknown["new"] = .bool(true)
        let clock = ContinuousClock()
        let own = try (0 ..< 3).map { _ in try clock.measure { _ = try Project(json: project.json()) } }.min()!
        let plain = try (0 ..< 3).map { _ in
            try clock.measure { _ = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)) }
        }.min()!
        print("2000 Shots written and read in \(own), plain \(plain)")
        #expect(own < plain * 12)
    }

    @Test func undoBringsUnknownFieldsBack() throws {
        let newer = try changed(edited().json()) { ($0["shots"] as! [NSMutableDictionary])[1]["title"] = "Chorus" }
        var editor = ProjectEditor(try Project(json: newer))
        editor.edit { $0.joinedWithNext(0) }
        #expect(try !String(decoding: editor.project.json(), as: UTF8.self).contains("Chorus"))
        editor.undo()
        #expect(try object(editor.project.json()) == object(newer))
    }

    static let damages: [(String, @Sendable (NSMutableDictionary) -> Void)] = [
        ("a gap between Shots", { ($0["shots"] as! [NSMutableDictionary])[1]["start"] = 101 }),
        ("an empty Shot", { ($0["shots"] as! [NSMutableDictionary])[2]["end"] = 200 }),
        ("no Shots", { $0["shots"] = [Any]() }),
        ("Shots beyond the end", { ($0["shots"] as! [NSMutableDictionary])[2]["end"] = 301 }),
        ("a Crop without size", { ($0["shots"] as! [NSMutableDictionary])[0].setValue(0, forKeyPath: "framings.manual.path.start.s") }),
        ("no zoom", { ($0["shots"] as! [NSMutableDictionary])[0].setValue(0, forKeyPath: "framings.manual.zoom") }),
        ("a Mode nobody knows", { ($0["shots"] as! [NSMutableDictionary])[0]["mode"] = "follow" }),
        ("a Mode without its Framing", { ($0["shots"] as! [NSMutableDictionary])[0]["mode"] = "movement" }),
        ("a target ratio of nothing", { $0["targetRatio"] = "9:0" }),
        ("a path for an extension", { $0["fileExtension"] = "mov/../../x" }),
        ("no speed", { $0["highestSpeed"] = 0 }),
        ("no picture", { $0.setValue(0, forKeyPath: "source.height") }),
        ("a search beyond the Range", { $0["searched"] = [0, 400] }),
        ("parts of a search in the wrong order", { $0["searchedAhead"] = [[20, 40]] }),
        ("no name", { $0["name"] = nil }),
    ]

    @Test(arguments: damages.indices) func aFileThatMakesNoSenseIsRefused(_ index: Int) throws {
        let (name, damage) = Self.damages[index]
        let data = try changed(edited().json(), damage)
        #expect(throws: (any Error).self, "\(name)") { try Project(json: data) }
    }

    @Test func targetRatios() throws {
        #expect(TargetRatio.presets.map(\.description) == ["9:16", "4:5", "1:1", "16:9"])
        #expect(TargetRatio(0, 5) == nil && TargetRatio(5, 101) == nil)
        #expect(TargetRatio(9, 16) == .portrait && TargetRatio(21, 9)?.value == 21.0 / 9)
        #expect(String(decoding: try JSONEncoder().encode([TargetRatio.portrait]), as: UTF8.self) == #"["9:16"]"#)
    }
}
