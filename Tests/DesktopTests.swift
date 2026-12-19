import AppKit
import MetalKit

extension Desktop {
    func testDesktop() {
        var checks = 0
        func expect(_ value:Bool,_ reason:String) {
            guard value else { fputs("FAIL \(reason)\n",stderr); exit(1) }
            checks += 1
            print("OK \(reason)")
        }
        guard Bundle.main.bundleIdentifier?.hasSuffix(".Tests") == true else { exit(2) }
        timer?.invalidate()
        guard let actor = actors[current.id] else { exit(3) }
        let panel = actor.panel, stage = actor.stage
        expect(panel.isVisible && !panel.isOpaque && !panel.canBecomeKey,"nonactivating transparent panel")
        expect(stage.frameData.count>0 && stage.transform.z != 0,"Metal presented animated geometry")
        expect(stage.containsArt(CGPoint(x:115,y:115)),"opaque body hit")
        expect(!stage.containsArt(CGPoint(x:1,y:1)),"transparent corner passes through")
        expect(preview?.frameData.count ?? 0 > 0,"SwiftUI preview rendered")
        let rig = stage.rig
        for kind in 0...3 {
            let duration = rig.play(kind)
            let first = rig.step(0.15)
            let positions = first.vertices.map { $0.y }
            let later = rig.step(duration/5)
            let other = later.vertices.map { $0.y }
            expect(duration>0 && !positions.isEmpty && positions != other,"animated pose \(kind)")
        }
        actor.config.sound = false
        actor.start = .zero; actor.release()
        actor.start = .zero; actor.release()
        expect(stage.interacting && NSApp.windows.filter({$0.title.contains("对话")}).isEmpty,"repeated clicks interact without chat")
        stage.play(0)
        let origin = panel.frame.origin
        actor.start = .zero; actor.initial = origin
        actor.drag(to:CGPoint(x:-55,y:60)); actor.release()
        expect(panel.frame.origin != origin && current.location == panel.frame.origin,"drag and persist position")
        let dragged = panel.frame.origin
        lock()
        actor.start = .zero; actor.initial = dragged; actor.moved = false
        actor.drag(to:CGPoint(x:-45,y:20))
        expect(panel.frame.origin==dragged,"locked drag")
        actor.start = nil
        lock()
        bind(\.patrol).wrappedValue = true
        actor.last -= 0.1; actor.tick()
        expect(panel.frame.minX != dragged.x,"patrol movement")
        bind(\.passthrough).wrappedValue = true
        actor.tick()
        expect(panel.ignoresMouseEvents,"click-through")
        toggle()
        expect(!panel.isVisible,"hidden panel")
        showAll()
        expect(panel.isVisible,"restore panel")
        bind(\.opacity).wrappedValue = 0.65
        bind(\.size).wrappedValue = 280
        expect(abs(panel.alphaValue-0.65)<0.01 && panel.frame.width==280,"scale and opacity")
        for _ in 0..<12 { add() }
        expect(actors.count==12 && prefs.pets.count==12 && actors.values.allSatisfy{$0.panel.isVisible},"12 independent panels and limit")
        expect(Set(actors.values.map{ObjectIdentifier($0.stage.rig.pages.first!)}).count==1,"texture sharing")
        for _ in 0..<12 { remove() }
        expect(actors.count==1 && prefs.pets.count==1 && actors[current.id] === actor,"remove and preserve final actor")
        let dir = Model.example.folder
        do {
            let models = try Model.scan(dir)
            expect(models.count==1,"discover local companion")
            let fixture = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/fixture")
            let indexed = try Model.scan(fixture)
            expect(indexed.count==1 && indexed[0].name=="Test","indexed catalog")
            let binary = try Rig(indexed[0],gpu)
            expect(binary.step(0.25).count==6,"binary skeleton converted and decoded")
            let temp = fixture.appendingPathComponent("broken.arkmotion")
            try Data("ARKM0001".utf8).write(to:temp)
            expect((try? Motion(temp))==nil,"truncated motion rejected")
            let raw = fixture.appendingPathComponent("raw")
            try FileManager.default.createDirectory(at:raw,withIntermediateDirectories:true)
            for ext in ["json","atlas","png"] {
                let name = "Mochi."+ext
                try Data(contentsOf:dir.appendingPathComponent(name)).write(to:raw.appendingPathComponent(name))
            }
            let standalone = try Model.scan(raw)[0]
            let converted = try Rig(standalone,gpu)
            expect(converted.step(0.3).count == rig.step(0.3).count,"JSON skeleton converted and decoded")
            deploy(models[0])
            expect(current.imported != nil && actors[current.id] !== actor,"reload from external catalog")
            var bad = models[0]
            bad.atlas = dir.appendingPathComponent("missing.atlas")
            bad.skeleton = dir.appendingPathComponent("missing.json")
            deploy(bad)
            expect(current.imported == models[0] && !message.isEmpty,"failed deployment rollback")
            message = ""
            deploy(.example)
            saveNow()
            let saved = try JSONDecoder().decode(Preferences.self,from:Data(contentsOf:Self.file))
            expect(saved.pets.first?.size==280 && saved.pets.first?.patrol==true,"read saved settings")
        } catch { expect(false,error.localizedDescription) }
        print("PASS \(checks) desktop checks")
        NSApp.terminate(nil)
    }
}
