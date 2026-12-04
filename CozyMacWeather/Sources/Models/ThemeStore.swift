import AppKit
import Observation

struct DecorationItem: Identifiable {
    let sprite: String  // path under Resources/Sprites, without .png
    let title: String
    let height: Double  // default height in points
    var id: String { sprite }
}

/// A sprite the user placed on one display in Theme Studio.
struct Decoration: Codable, Identifiable, Equatable {
    var id = UUID()
    var sprite: String
    /// `NSScreen.localizedName` of the display it sits on.
    var screen: String
    /// Bottom-centre of the sprite as fractions of the display: x from the left, y from the bottom.
    var x: Double
    var y: Double
    var height: Double
}

/// Everything the user set up for one theme. Saved per theme, so switching back restores it exactly.
struct ThemeConfig: Codable, Equatable {
    enum CodingKeys: String, CodingKey { case intensity, wind, accumulation, melting, christmasFrame, shovellers, frost, snowInFront, world, decorations, storms, rust, grass, eggHunt, cupid, bats, spooks, cobwebs, leprechaun, gulls, folderTheme }

    var intensity = 0.5
    var wind = 0.15
    var accumulation = true
    var melting = true
    var christmasFrame = false // opt-in
    var shovellers = true
    var frost = true           // files and folders on the desktop now and then freeze over
    var snowInFront = true     // the weather falls in front of open windows (and settles on them), or behind them
    var storms = true          // Rain: thunder and lightning now and then (and Zeus and Poseidon dropping by)
    var rust = true            // Rain: desktop widgets slowly rust in the rain
    var grass = true           // Easter: grass and flowers sprout on windows, widgets and the Dock
    var eggHunt = true         // Easter: the bunny comes now and then and hides eggs to find
    var cupid = true           // Valentine's: Cupid flies by now and then and shoots his arrows
    var bats = true            // Halloween: bats flitting about the sky
    var spooks = true          // Halloween: the witch and ghosts dropping by
    var cobwebs = true         // Halloween: cobwebs in the corners of windows and widgets
    var leprechaun = true      // St. Patrick's: rainbows and the leprechaun now and then
    var gulls = true           // Summer: seagulls gliding over now and then
    /// Folder Themes: the picture every folder on the Desktop wears while this theme plays (a sprite path,
    /// "folders/xmas_gift"); nil = the normal folders.
    var folderTheme: String?
    /// Everything placed in this theme's world (Theme Studio).
    var world: [WorldObject] = []

    init() {}

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(intensity, forKey: .intensity); try c.encode(wind, forKey: .wind)
        try c.encode(accumulation, forKey: .accumulation); try c.encode(melting, forKey: .melting)
        try c.encode(christmasFrame, forKey: .christmasFrame); try c.encode(shovellers, forKey: .shovellers)
        try c.encode(frost, forKey: .frost); try c.encode(snowInFront, forKey: .snowInFront)
        try c.encode(world, forKey: .world)
        try c.encode(storms, forKey: .storms); try c.encode(rust, forKey: .rust)
        try c.encode(grass, forKey: .grass); try c.encode(eggHunt, forKey: .eggHunt); try c.encode(cupid, forKey: .cupid)
        try c.encode(bats, forKey: .bats); try c.encode(spooks, forKey: .spooks); try c.encode(cobwebs, forKey: .cobwebs)
        try c.encode(leprechaun, forKey: .leprechaun); try c.encode(gulls, forKey: .gulls)
        try c.encodeIfPresent(folderTheme, forKey: .folderTheme)
    }

    /// Missing keys keep their defaults, so setups saved by older versions still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ThemeConfig()
        intensity = try c.decodeIfPresent(Double.self, forKey: .intensity) ?? d.intensity
        wind = try c.decodeIfPresent(Double.self, forKey: .wind) ?? d.wind
        accumulation = try c.decodeIfPresent(Bool.self, forKey: .accumulation) ?? d.accumulation
        melting = try c.decodeIfPresent(Bool.self, forKey: .melting) ?? d.melting
        christmasFrame = try c.decodeIfPresent(Bool.self, forKey: .christmasFrame) ?? d.christmasFrame
        shovellers = try c.decodeIfPresent(Bool.self, forKey: .shovellers) ?? d.shovellers
        frost = try c.decodeIfPresent(Bool.self, forKey: .frost) ?? d.frost
        snowInFront = try c.decodeIfPresent(Bool.self, forKey: .snowInFront) ?? d.snowInFront
        storms = try c.decodeIfPresent(Bool.self, forKey: .storms) ?? d.storms
        rust = try c.decodeIfPresent(Bool.self, forKey: .rust) ?? d.rust
        grass = try c.decodeIfPresent(Bool.self, forKey: .grass) ?? d.grass
        eggHunt = try c.decodeIfPresent(Bool.self, forKey: .eggHunt) ?? d.eggHunt
        cupid = try c.decodeIfPresent(Bool.self, forKey: .cupid) ?? d.cupid
        bats = try c.decodeIfPresent(Bool.self, forKey: .bats) ?? d.bats
        spooks = try c.decodeIfPresent(Bool.self, forKey: .spooks) ?? d.spooks
        cobwebs = try c.decodeIfPresent(Bool.self, forKey: .cobwebs) ?? d.cobwebs
        leprechaun = try c.decodeIfPresent(Bool.self, forKey: .leprechaun) ?? d.leprechaun
        gulls = try c.decodeIfPresent(Bool.self, forKey: .gulls) ?? d.gulls
        folderTheme = try c.decodeIfPresent(String.self, forKey: .folderTheme)
        if let world = try c.decodeIfPresent([WorldObject].self, forKey: .world) {
            self.world = world
        } else { // setups from before the world: flat decorations become free-standing objects
            let old = try c.decodeIfPresent([Decoration].self, forKey: .decorations) ?? []
            world = old.map { WorldObject(kind: $0.sprite, anchor: WorldAnchor(kind: .free, screen: $0.screen, x: $0.x, y: $0.y), height: $0.height) }
        }
    }
}

/// Saved theme setups and the theme on the desktop.
@MainActor @Observable
final class ThemeStore {
    static let shared = ThemeStore()

    private(set) var configs: [String: ThemeConfig] = [:]

    private static var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CozyMacWeather", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("themes.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.file),
           let saved = try? JSONDecoder().decode([String: ThemeConfig].self, from: data) {
            configs = saved
        }
        // Every launch starts on a fresh canvas: the settings stay, the placed things don't (scenes worth keeping
        // are saved as presets).
        #if DEBUG // dev aid: `--keep-scene` starts with the last saved scene (to replay a placed world)
        if CommandLine.arguments.contains("--keep-scene") { return }
        #endif
        for key in configs.keys { configs[key]?.world = [] }
    }

    /// Puts a saved scene into its theme (it's then opened like the theme itself).
    func load(_ preset: Preset) {
        configs[preset.theme] = preset.config
    }

    #if DEBUG
    private static var demoWorld: [WorldObject]?
    private static var demoParty: [WorldObject]?
    private static var demoRain: [WorldObject]?
    private static var demoEaster: [WorldObject]?
    private static var demoValentine: [WorldObject]?
    private static var demoHalloween: [WorldObject]?
    private static var demoThanksgiving: [WorldObject]?
    private static var demoStPatrick: [WorldObject]?
    private static var demoSummer: [WorldObject]?
    #endif

    func config(_ theme: Theme) -> ThemeConfig {
        var config = configs[theme.rawValue] ?? {
            var fresh = ThemeConfig()
            if theme == .thanksgiving || theme == .stPatrick { fresh.intensity = 0.3 } // just a few leaves drifting down
            return fresh
        }()
        #if DEBUG
        // Dev aid: `--demo-world` furnishes the Christmas world in memory only (nothing is saved).
        if theme == .christmas, CommandLine.arguments.contains("--demo-world") {
            if let demo = Self.demoWorld { config.world = demo; return config }
            let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
            let island = WorldObject(kind: "island", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.72, y: 0.62), height: 230)
            config.world = [
                WorldObject(kind: "house", anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.2), height: 110),
                WorldObject(kind: "npcs_props/tree_0", anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.32), height: 80),
                island,
                WorldObject(kind: "house", anchor: WorldAnchor(kind: .island, key: island.id.uuidString, screen: screen, x: 0.3),
                            height: WorldArt.heightOnIsland("house", islandHeight: 230) ?? 90),
                WorldObject(kind: "npcs_props/snowman_pot", anchor: WorldAnchor(kind: .floor, screen: screen, x: 0.06), height: 70),
                WorldObject(kind: "xmas/tree_decorated", anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.5), height: 120),
                WorldObject(kind: "xmas/gift_red", anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.56), height: 30),
                WorldObject(kind: "xmas/gift_blue", anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.6), height: 34),
                WorldObject(kind: "reindeer/reindeer_idle_0", anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.7), height: 62),
                WorldObject(kind: "reindeer/sleigh_empty", anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.8), height: 44),
                WorldObject(kind: "xmas/snowplow", anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.4), height: 34),
                WorldObject(kind: "xmas/candy_cane", anchor: WorldAnchor(kind: .floor, screen: screen, x: 0.13), height: 46),
                WorldObject(kind: "house", anchor: WorldAnchor(kind: .floor, screen: screen, x: 0.88), height: 120),
                WorldObject(kind: "person:woman", anchor: WorldAnchor(kind: .island, key: island.id.uuidString, screen: screen, x: 0.75), height: 50),
                WorldObject(kind: "person:man", anchor: WorldAnchor(kind: .window, key: "Finder", screen: screen, x: 0.4), height: 50),
                WorldObject(kind: "person:man", anchor: WorldAnchor(kind: .widget, key: "@164x164@912,566", screen: screen, x: 0.5), height: 50),
                WorldObject(kind: "person:woman", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.45, y: 0.55), height: 50),
                WorldObject(kind: "house", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.3, y: 0.5), height: 100),
                WorldObject(kind: "lamp:hanging", anchor: WorldAnchor(kind: .icon, key: "Work", screen: screen, x: 0), height: 26),
                WorldObject(kind: "lamp:hanging", anchor: WorldAnchor(kind: .icon, key: "Blender", screen: screen, x: 0), height: 26),
                WorldObject(kind: Lights.kind, anchor: WorldAnchor(kind: .free, screen: screen, x: 0, y: 0.72), height: 40,
                            anchor2: WorldAnchor(kind: .icon, key: "Visual Studio Code", screen: screen, x: 0)),
                WorldObject(kind: Lights.kind, anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.04), height: 40,
                            anchor2: WorldAnchor(kind: .dock, screen: screen, x: 0.3)),
            ]
            Self.demoWorld = config.world // stable ids, like a saved world
        }
        // `--demo-world` with New Year's Eve: a party along the Dock.
        if theme == .newYear, CommandLine.arguments.contains("--demo-world") {
            if let demo = Self.demoParty { config.world = demo; return config }
            let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
            func on(_ kind: String, _ x: Double, _ h: Double) -> WorldObject {
                WorldObject(kind: kind, anchor: WorldAnchor(kind: .dock, screen: screen, x: x), height: h)
            }
            let island = WorldObject(kind: "island:newyear", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.75, y: 0.6), height: 230)
            config.world = [
                on("house:newyear", 0.07, 110), on("newyear/pyro_cannon", 0.17, 48), on("newyear/pyro_rocket", 0.22, 60),
                on("newyear/pyro_golden", 0.25, 62), on("newyear/pyro_whistler", 0.28, 56), on("person:man", 0.34, 50),
                on("person:woman", 0.4, 50), on("newyear/pyro_bigbang", 0.47, 64), on("newyear/pyro_roman", 0.51, 66),
                on("newyear/pyro_fountain", 0.56, 40), on("newyear/pyro_battery", 0.62, 38), on("newyear/pyro_firecracker", 0.67, 30),
                on("newyear/pyro_string", 0.71, 50), on("newyear/pyro_comet", 0.75, 70), on("newyear/champagne", 0.8, 46),
                on("house:newyear2", 0.9, 100),
                WorldObject(kind: "house:newyear3", anchor: WorldAnchor(kind: .floor, screen: screen, x: 0.5), height: 100),
                island,
                WorldObject(kind: Lights.bunting, anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.05), height: 40,
                            anchor2: WorldAnchor(kind: .dock, screen: screen, x: 0.3)),
                WorldObject(kind: Lights.gold, anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.55), height: 40,
                            anchor2: WorldAnchor(kind: .dock, screen: screen, x: 0.85)),
            ]
            // a fuse along three of the rockets: lighting one sets the others off in turn
            let fused = config.world.filter { ["newyear/pyro_rocket", "newyear/pyro_golden", "newyear/pyro_whistler"].contains($0.kind) }
            for (a, b) in zip(fused, fused.dropFirst()) {
                var fuse = WorldObject(kind: Lights.fuse, anchor: WorldAnchor(kind: .free, key: "obj:\(a.id.uuidString)", screen: screen, x: 0), height: 40)
                fuse.anchor2 = WorldAnchor(kind: .free, key: "obj:\(b.id.uuidString)", screen: screen, x: 0)
                config.world.append(fuse)
            }
            Self.demoParty = config.world
        }
        // `--demo-world` with Rain: a rainy street along the Dock.
        if theme == .rain, CommandLine.arguments.contains("--demo-world") {
            if let demo = Self.demoRain { config.world = demo; return config }
            let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
            func on(_ kind: String, _ x: Double, _ h: Double) -> WorldObject {
                WorldObject(kind: kind, anchor: WorldAnchor(kind: .dock, screen: screen, x: x), height: h)
            }
            config.world = [
                on("house:rain", 0.07, 110), on("rain/barrel", 0.15, 40), on("rain/umbrella", 0.2, 62), on("person:man", 0.25, 50),
                on("rain/frog", 0.3, 26), on("rain/puddle", 0.35, 12), on("rain/duck", 0.36, 26), on("rain/zeus", 0.43, 84),
                on("person:woman", 0.5, 50), on("rain/wellies", 0.54, 28), on("rain/poseidon", 0.6, 84), on("rain/lamp", 0.66, 84),
                on("rain/umbrella_stand", 0.7, 46), on("rain/snail", 0.74, 20), on("rain/boat", 0.78, 24), on("rain/mushrooms", 0.82, 30),
                on("house:rain2", 0.9, 100),
                WorldObject(kind: "house:rain3", anchor: WorldAnchor(kind: .floor, screen: screen, x: 0.5), height: 100),
                WorldObject(kind: "rain/tree", anchor: WorldAnchor(kind: .floor, screen: screen, x: 0.3), height: 100),
                WorldObject(kind: "island:rain", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.75, y: 0.6), height: 230),
                WorldObject(kind: Lights.clothesline, anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.05), height: 40,
                            anchor2: WorldAnchor(kind: .dock, screen: screen, x: 0.3)),
            ]
            Self.demoRain = config.world
        }
        // `--demo-world` with Summer: a beach along the Dock.
        if theme == .summer, CommandLine.arguments.contains("--demo-world") {
            if let demo = Self.demoSummer { config.world = demo; return config }
            let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
            func on(_ kind: String, _ x: Double, _ h: Double) -> WorldObject {
                WorldObject(kind: kind, anchor: WorldAnchor(kind: .dock, screen: screen, x: x), height: h)
            }
            config.world = [
                on("house:summer", 0.07, 110), on("summer/palm", 0.16, 100), on("person:man", 0.25, 50), on("summer/ball", 0.31, 22),
                on("summer/parasol", 0.4, 64), on("summer/chair", 0.44, 32), on("person:woman", 0.52, 50), on("summer/castle", 0.6, 34),
                on("summer/icecream", 0.66, 30), on("summer/crab", 0.71, 16), on("house:summer2", 0.85, 110), on("house:summer3", 0.95, 100),
                WorldObject(kind: "island:summer", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.75, y: 0.6), height: 230),
            ]
            Self.demoSummer = config.world
        }
        // `--demo-world` with St. Patrick's: a lucky street along the Dock.
        if theme == .stPatrick, CommandLine.arguments.contains("--demo-world") {
            if let demo = Self.demoStPatrick { config.world = demo; return config }
            let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
            func on(_ kind: String, _ x: Double, _ h: Double) -> WorldObject {
                WorldObject(kind: kind, anchor: WorldAnchor(kind: .dock, screen: screen, x: x), height: h)
            }
            config.world = [
                on("house:stpatrick", 0.07, 110), on("stpatrick/pot", 0.16, 34), on("person:man", 0.25, 50), on("stpatrick/leprechaun", 0.33, 50),
                on("stpatrick/harp", 0.41, 48), on("person:woman", 0.5, 50), on("stpatrick/horseshoe", 0.58, 26), on("stpatrick/hat", 0.65, 24),
                on("stpatrick/clover", 0.72, 40), on("house:stpatrick2", 0.85, 110), on("house:stpatrick3", 0.95, 100),
                WorldObject(kind: "island:stpatrick", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.75, y: 0.6), height: 230),
            ]
            Self.demoStPatrick = config.world
        }
        // `--demo-world` with Thanksgiving: a little harvest along the Dock.
        if theme == .thanksgiving, CommandLine.arguments.contains("--demo-world") {
            if let demo = Self.demoThanksgiving { config.world = demo; return config }
            let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
            func on(_ kind: String, _ x: Double, _ h: Double) -> WorldObject {
                WorldObject(kind: kind, anchor: WorldAnchor(kind: .dock, screen: screen, x: x), height: h)
            }
            config.world = [
                on("house:thanksgiving", 0.07, 110), on("thanksgiving/pumpkins", 0.16, 30), on("person:man", 0.25, 50), on("thanksgiving/hay", 0.32, 28),
                on("thanksgiving/apples", 0.4, 26), on("person:woman", 0.5, 50), on("thanksgiving/leafpile", 0.58, 18), on("thanksgiving/cornucopia", 0.66, 22),
                on("thanksgiving/tree", 0.75, 100), on("house:thanksgiving2", 0.86, 110), on("house:thanksgiving3", 0.95, 100),
                WorldObject(kind: "island:thanksgiving", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.75, y: 0.6), height: 230),
            ]
            Self.demoThanksgiving = config.world
        }
        // `--demo-world` with Halloween: a spooky street along the Dock.
        if theme == .halloween, CommandLine.arguments.contains("--demo-world") {
            if let demo = Self.demoHalloween { config.world = demo; return config }
            let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
            func on(_ kind: String, _ x: Double, _ h: Double) -> WorldObject {
                WorldObject(kind: kind, anchor: WorldAnchor(kind: .dock, screen: screen, x: x), height: h)
            }
            config.world = [
                on("house:halloween", 0.07, 110), on("halloween/pumpkin", 0.15, 30), on("halloween/cauldron", 0.2, 42), on("person:man", 0.25, 50),
                on("halloween/grave", 0.3, 36), on("halloween/cat", 0.35, 34), on("halloween/ghost", 0.4, 40), on("person:woman", 0.48, 50),
                on("halloween/pumpkin_scary", 0.53, 34), on("halloween/candy", 0.57, 20), on("halloween/owl", 0.61, 40),
                on("halloween/scarecrow", 0.66, 70), on("halloween/witch", 0.72, 56), on("halloween/lantern", 0.77, 32),
                on("halloween/pumpkin_cute", 0.8, 26), on("house:halloween2", 0.87, 110), on("house:halloween3", 0.95, 100),
                WorldObject(kind: "halloween/tree", anchor: WorldAnchor(kind: .floor, screen: screen, x: 0.3), height: 100),
                WorldObject(kind: "island:halloween", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.75, y: 0.6), height: 230),
            ]
            Self.demoHalloween = config.world
        }
        // `--demo-world` with Valentine's: a street of sweethearts along the Dock.
        if theme == .valentine, CommandLine.arguments.contains("--demo-world") {
            if let demo = Self.demoValentine { config.world = demo; return config }
            let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
            func on(_ kind: String, _ x: Double, _ h: Double) -> WorldObject {
                WorldObject(kind: kind, anchor: WorldAnchor(kind: .dock, screen: screen, x: x), height: h)
            }
            config.world = [
                on("house:valentine", 0.07, 110), on("valentine/roses", 0.15, 46), on("valentine/cupid", 0.2, 56), on("person:man", 0.25, 50),
                on("valentine/letter", 0.3, 18), on("valentine/chocolates", 0.34, 30), on("valentine/balloon_red", 0.38, 64),
                on("valentine/balloon_pink", 0.4, 60), on("person:woman", 0.5, 50), on("valentine/teddy", 0.55, 34), on("valentine/heart", 0.6, 30),
                on("valentine/bench", 0.66, 30), on("valentine/lantern", 0.72, 80), on("valentine/rosebush", 0.77, 38),
                on("house:valentine2", 0.85, 110), on("house:valentine3", 0.94, 100),
                WorldObject(kind: "valentine/arch", anchor: WorldAnchor(kind: .floor, screen: screen, x: 0.3), height: 80),
                WorldObject(kind: "island:valentine", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.75, y: 0.6), height: 230),
                WorldObject(kind: Lights.hearts, anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.05), height: 40,
                            anchor2: WorldAnchor(kind: .dock, screen: screen, x: 0.3)),
            ]
            Self.demoValentine = config.world
        }
        // `--demo-world` with Easter: a spring street along the Dock.
        if theme == .easter, CommandLine.arguments.contains("--demo-world") {
            if let demo = Self.demoEaster { config.world = demo; return config }
            let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
            func on(_ kind: String, _ x: Double, _ h: Double) -> WorldObject {
                WorldObject(kind: kind, anchor: WorldAnchor(kind: .dock, screen: screen, x: x), height: h)
            }
            config.world = [
                on("house:easter", 0.07, 110), on("easter/basket", 0.15, 30), on("easter/bunny", 0.2, 40), on("person:man", 0.25, 50),
                on("easter/chick", 0.3, 24), on("easter/egg_1", 0.34, 20), on("easter/egg_4", 0.36, 20), on("easter/lamb", 0.42, 38),
                on("person:woman", 0.5, 50), on("easter/choco", 0.55, 38), on("easter/eggtree", 0.6, 62), on("easter/tulips", 0.66, 36),
                on("easter/daffodils", 0.7, 34), on("easter/carrots", 0.75, 22), on("house:easter2", 0.84, 110), on("house:easter3", 0.94, 100),
                WorldObject(kind: "easter/blossom", anchor: WorldAnchor(kind: .floor, screen: screen, x: 0.3), height: 100),
                WorldObject(kind: "island:easter", anchor: WorldAnchor(kind: .free, screen: screen, x: 0.75, y: 0.6), height: 230),
                WorldObject(kind: Lights.eggs, anchor: WorldAnchor(kind: .dock, screen: screen, x: 0.05), height: 40,
                            anchor2: WorldAnchor(kind: .dock, screen: screen, x: 0.3)),
            ]
            Self.demoEaster = config.world
        }
        #endif
        return config
    }

    /// The setup currently on the desktop (a locked theme falls back to Rain's).
    var live: ThemeConfig { WeatherSettings.shared.effectiveTheme.map(config) ?? ThemeConfig() }

    /// Puts `theme` on the desktop: its saved setup and its wallpaper.
    func activate(_ theme: Theme) {
        WeatherSettings.shared.theme = theme
        apply(config(theme))
        WallpaperManager.apply(theme)
    }

    func save(_ config: ThemeConfig, for theme: Theme) {
        configs[theme.rawValue] = config
        if let data = try? JSONEncoder().encode(configs) { try? data.write(to: Self.file, options: .atomic) }
        if WeatherSettings.shared.effectiveTheme == theme { apply(config) }
    }

    /// Takes one placed thing (and whatever stands on it) off the theme on the desktop — triple-clicked away.
    func removeObject(_ id: UUID) {
        guard let theme = WeatherSettings.shared.effectiveTheme else { return }
        var c = config(theme)
        c.world.removeAll { $0.id == id || $0.anchor.key == id.uuidString || WorldLayout.isFuse($0, to: id) }
        save(c, for: theme)
    }

    /// Shows a setup on the desktop without saving it (Theme Studio edits live).
    func preview(_ config: ThemeConfig) { apply(config) }

    private func apply(_ config: ThemeConfig) {
        let s = WeatherSettings.shared
        s.intensity = config.intensity
        s.wind = config.wind
        s.accumulation = config.accumulation
        s.melting = config.melting
        s.christmasFrame = config.christmasFrame
        s.shovellers = config.shovellers
        s.layer = config.snowInFront ? .front : .behind
    }
}
