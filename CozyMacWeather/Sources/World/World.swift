import AppKit
import QuartzCore

// The interactive world on the desktop: things the user places stand on real surfaces — the Dock, the screen
// bottom, the top edge of an app's window (and ride along with it), a widget or a flying island — and are hidden
// by exactly the windows that are in front of them, as if they were part of the desktop.

/// One thing placed in the world.
struct WorldObject: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: String           // "house", "island" or a sprite path such as "npcs_props/tree_0"
    var anchor: WorldAnchor
    var height: Double         // points
    var anchor2: WorldAnchor?  // the other end (a string of lights hangs between `anchor` and this)
    var cord: Double?          // a string of lights: its cord's length (points), fixed when it was hung
    var aim: Double?           // a cannon: where it points (radians from the right, up is π/2); nil: the default
    var power: Double?         // a cannon: how fast it fires (points a second); nil: the default
    /// Moved in Theme Studio's Layers: "back" (behind every window) or "<window id>|<app>" (just in front of that
    /// window, behind the ones in front of it). Nil: where it stands decides. A window that's gone (closed, or
    /// after a restart) no longer counts, so a newly opened window is always in front of everything.
    var layer: String?
}

/// What an object stands on.
struct WorldAnchor: Codable, Equatable {
    enum Kind: String, Codable { case dock, floor, window, widget, island, free, icon }
    var kind: Kind
    var key = ""               // window: owning app; widget: its title; island: the island's id; icon: the folder's name
    var screen: String
    var x: Double              // position along the surface, 0…1 (free: fraction of the screen width)
    var y: Double = 0          // free only: fraction of the screen height (a hanging lamp: −1, it hangs from above)
    /// The Dock: points from its left end, or from its right end (one of the two, the nearer). The Dock grows and
    /// shrinks with the apps that are open, so a fraction of its width drifts; this keeps things over the same
    /// icons. Nil for both (older scenes): `x` alone.
    var dockLeft: Double?
    var dockRight: Double?
    /// A window: where it was ("@WxH@midX,top", like a widget's key): with several windows of one app, the nearest.
    var near: String?
}

enum WorldCategory: String, CaseIterable, Identifiable {
    case buildings = "Buildings", christmas = "Christmas", newYear = "Party", fireworks = "Fireworks", rainyDay = "Rainy Day", easter = "Easter"
    case love = "Love", spooky = "Spooky", harvest = "Harvest", luck = "Luck", beach = "Beach"
    case storm = "Storm", nature = "Nature", decor = "Decor"
    case people = "People", sky = "Sky"
    case folders = "Folder Themes"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .buildings: "house.fill"
        case .nature: "tree.fill"
        case .christmas: "star.fill"
        case .newYear: "party.popper.fill"
        case .fireworks: "flame.fill"
        case .rainyDay: "umbrella.fill"
        case .easter: "hare.fill"
        case .love: "heart.fill"
        case .spooky: "moon.stars.fill"
        case .harvest: "leaf.fill"
        case .luck: "sparkles"
        case .beach: "sun.max.fill"
        case .storm: "cloud.bolt.fill"
        case .decor: "sparkles"
        case .people: "figure.wave"
        case .sky: "cloud.fill"
        case .folders: "folder.fill"
        }
    }
}

/// Something the palette offers.
struct WorldItem: Identifiable {
    let kind: String
    let title: String
    let height: Double
    let category: WorldCategory
    var id: String { kind }

    /// What Theme Studio's palette offers for a theme.
    static func items(for theme: Theme?) -> [WorldItem] {
        switch theme {
        case .christmas: christmas
        case .newYear: newYear
        case .rain: rain
        case .easter: easter
        case .valentine: valentine
        case .halloween: halloween
        case .thanksgiving: thanksgiving
        case .stPatrick: stPatrick
        case .summer: summer
        default: []
        }
    }

    /// Summer: beach houses with a lifebuoy and a surfboard, and a few things for the beach.
    static let summer: [WorldItem] = [
        WorldItem(kind: "house:summer", title: "Beach House", height: 120, category: .buildings),
        WorldItem(kind: "house:summer2", title: "Pink Beach House", height: 110, category: .buildings),
        WorldItem(kind: "house:summer3", title: "Sunny Beach House", height: 100, category: .buildings),
        WorldItem(kind: "summer/ball", title: "Beach Ball", height: 22, category: .beach),
        WorldItem(kind: "summer/parasol", title: "Parasol", height: 64, category: .beach),
        WorldItem(kind: "summer/chair", title: "Deck Chair", height: 32, category: .beach),
        WorldItem(kind: "summer/castle", title: "Sandcastle", height: 34, category: .beach),
        WorldItem(kind: "summer/icecream", title: "Ice Cream", height: 30, category: .beach),
        WorldItem(kind: "summer/crab", title: "Crab", height: 16, category: .beach),
        WorldItem(kind: "summer/palm", title: "Palm Tree", height: 100, category: .nature),
        WorldItem(kind: "person:man", title: "Man", height: 50, category: .people),
        WorldItem(kind: "person:woman", title: "Woman", height: 50, category: .people),
        WorldItem(kind: "island:summer", title: "Beach Island", height: 230, category: .sky),
    ]

    /// St. Patrick's Day: green cottages with shamrocks and a pot of gold, and a few lucky things.
    static let stPatrick: [WorldItem] = [
        WorldItem(kind: "house:stpatrick", title: "Shamrock Cottage", height: 120, category: .buildings),
        WorldItem(kind: "house:stpatrick2", title: "Meadow Cottage", height: 110, category: .buildings),
        WorldItem(kind: "house:stpatrick3", title: "Golden Cottage", height: 100, category: .buildings),
        WorldItem(kind: "stpatrick/leprechaun", title: "Leprechaun", height: 50, category: .luck),
        WorldItem(kind: "stpatrick/pot", title: "Pot of Gold", height: 34, category: .luck),
        WorldItem(kind: "stpatrick/harp", title: "Harp", height: 48, category: .luck),
        WorldItem(kind: "stpatrick/horseshoe", title: "Lucky Horseshoe", height: 26, category: .luck),
        WorldItem(kind: "stpatrick/hat", title: "Green Hat", height: 24, category: .luck),
        WorldItem(kind: "stpatrick/clover", title: "Shamrock", height: 40, category: .nature),
        WorldItem(kind: "person:man", title: "Man", height: 50, category: .people),
        WorldItem(kind: "person:woman", title: "Woman", height: 50, category: .people),
        WorldItem(kind: "island:stpatrick", title: "Rainbow Island", height: 230, category: .sky),
    ]

    /// Thanksgiving: farmhouses with leaf wreaths and pumpkins, and a little harvest.
    static let thanksgiving: [WorldItem] = [
        WorldItem(kind: "house:thanksgiving", title: "Red Farmhouse", height: 120, category: .buildings),
        WorldItem(kind: "house:thanksgiving2", title: "Mustard Farmhouse", height: 110, category: .buildings),
        WorldItem(kind: "house:thanksgiving3", title: "Cream Farmhouse", height: 100, category: .buildings),
        WorldItem(kind: "thanksgiving/pumpkins", title: "Pumpkins", height: 30, category: .harvest),
        WorldItem(kind: "thanksgiving/apples", title: "Apple Basket", height: 26, category: .harvest),
        WorldItem(kind: "thanksgiving/cornucopia", title: "Horn of Plenty", height: 22, category: .harvest),
        WorldItem(kind: "thanksgiving/hay", title: "Hay Bale", height: 28, category: .harvest),
        WorldItem(kind: "thanksgiving/leafpile", title: "Leaf Pile", height: 18, category: .harvest),
        WorldItem(kind: "thanksgiving/tree", title: "Autumn Tree", height: 100, category: .nature),
        WorldItem(kind: "thanksgiving/tree2", title: "Red Maple", height: 90, category: .nature),
        WorldItem(kind: "person:man", title: "Man", height: 50, category: .people),
        WorldItem(kind: "person:woman", title: "Woman", height: 50, category: .people),
        WorldItem(kind: "island:thanksgiving", title: "Harvest Island", height: 230, category: .sky),
    ]

    /// Halloween: haunted cottages with pumpkins on the step, jack-o'-lanterns (click: light or snuff the candle), a
    /// gravestone, the bubbling cauldron, sweets, a scarecrow, a black cat, an owl, a ghost, the witch, a spider on
    /// its thread (it hangs from a folder), a dead tree — and the graveyard island.
    static let halloween: [WorldItem] = [
        WorldItem(kind: "house:halloween", title: "Haunted House", height: 120, category: .buildings),
        WorldItem(kind: "house:halloween2", title: "Creepy Cottage", height: 110, category: .buildings),
        WorldItem(kind: "house:halloween3", title: "Spooky Cottage", height: 100, category: .buildings),
        WorldItem(kind: "halloween/pumpkin", title: "Jack-o'-Lantern", height: 30, category: .spooky),
        WorldItem(kind: "halloween/pumpkin_scary", title: "Scary Pumpkin", height: 34, category: .spooky),
        WorldItem(kind: "halloween/pumpkin_cute", title: "Happy Pumpkin", height: 26, category: .spooky),
        WorldItem(kind: "halloween/cauldron", title: "Cauldron", height: 42, category: .spooky),
        WorldItem(kind: "halloween/grave", title: "Gravestone", height: 36, category: .spooky),
        WorldItem(kind: "halloween/candy", title: "Sweets", height: 20, category: .spooky),
        WorldItem(kind: "halloween/ghost", title: "Ghost", height: 40, category: .spooky),
        WorldItem(kind: "halloween/witch", title: "Witch", height: 56, category: .spooky),
        WorldItem(kind: "halloween/cat", title: "Black Cat", height: 34, category: .spooky),
        WorldItem(kind: "halloween/owl", title: "Owl", height: 40, category: .spooky),
        WorldItem(kind: "halloween/scarecrow", title: "Scarecrow", height: 70, category: .spooky),
        WorldItem(kind: WorldArt.spider, title: "Spider", height: 26, category: .spooky),
        WorldItem(kind: "halloween/tree", title: "Dead Tree", height: 100, category: .nature),
        WorldItem(kind: "halloween/lantern", title: "Lantern", height: 32, category: .decor),
        WorldItem(kind: "person:man", title: "Man", height: 50, category: .people),
        WorldItem(kind: "person:woman", title: "Woman", height: 50, category: .people),
        WorldItem(kind: "island:halloween", title: "Graveyard Island", height: 230, category: .sky),
    ]

    /// Valentine's Day: cottages with hearts and roses, Cupid (click him: he shoots), roses, chocolates, a love letter,
    /// heart balloons, a bench for two, a teddy, a heart arch — and the heart garland.
    static let valentine: [WorldItem] = [
        WorldItem(kind: "house:valentine", title: "Rose Cottage", height: 120, category: .buildings),
        WorldItem(kind: "house:valentine2", title: "Blush Cottage", height: 110, category: .buildings),
        WorldItem(kind: "house:valentine3", title: "Sweetheart Cottage", height: 100, category: .buildings),
        WorldItem(kind: "valentine/cupid", title: "Cupid", height: 56, category: .love),
        WorldItem(kind: "valentine/roses", title: "Roses", height: 46, category: .love),
        WorldItem(kind: "valentine/chocolates", title: "Chocolates", height: 30, category: .love),
        WorldItem(kind: "valentine/letter", title: "Love Letter", height: 18, category: .love),
        WorldItem(kind: "valentine/balloon_red", title: "Heart Balloon", height: 64, category: .love),
        WorldItem(kind: "valentine/balloon_pink", title: "Heart Balloon", height: 60, category: .love),
        WorldItem(kind: "valentine/teddy", title: "Teddy Bear", height: 34, category: .love),
        WorldItem(kind: "valentine/heart", title: "Big Heart", height: 30, category: .love),
        WorldItem(kind: "valentine/bench", title: "Bench for Two", height: 30, category: .love),
        WorldItem(kind: "valentine/arch", title: "Heart Arch", height: 80, category: .decor),
        WorldItem(kind: "valentine/lantern", title: "Lantern", height: 80, category: .decor),
        WorldItem(kind: Lights.hearts, title: "Heart Garland", height: 40, category: .decor),
        WorldItem(kind: "valentine/rosebush", title: "Rose Bush", height: 38, category: .nature),
        WorldItem(kind: "valentine/topiary", title: "Heart Topiary", height: 60, category: .nature),
        WorldItem(kind: "person:man", title: "Man", height: 50, category: .people),
        WorldItem(kind: "person:woman", title: "Woman", height: 50, category: .people),
        WorldItem(kind: "island:valentine", title: "Rose Garden Island", height: 230, category: .sky),
    ]

    /// Easter: pastel cottages with egg wreaths and tulips, painted eggs (click one: it hatches), a basket, the bunny,
    /// a chick, a lamb, a chocolate bunny, an egg tree — and spring flowers.
    static let easter: [WorldItem] = [
        WorldItem(kind: "house:easter", title: "Pink Cottage", height: 120, category: .buildings),
        WorldItem(kind: "house:easter2", title: "Mint Cottage", height: 110, category: .buildings),
        WorldItem(kind: "house:easter3", title: "Lemon Cottage", height: 100, category: .buildings),
        WorldItem(kind: "easter/basket", title: "Egg Basket", height: 30, category: .easter),
        WorldItem(kind: "easter/egg_1", title: "Painted Egg", height: 20, category: .easter),
        WorldItem(kind: "easter/egg_2", title: "Painted Egg", height: 20, category: .easter),
        WorldItem(kind: "easter/egg_3", title: "Painted Egg", height: 20, category: .easter),
        WorldItem(kind: "easter/egg_4", title: "Painted Egg", height: 20, category: .easter),
        WorldItem(kind: "easter/egg_5", title: "Painted Egg", height: 20, category: .easter),
        WorldItem(kind: "easter/egg_6", title: "Painted Egg", height: 20, category: .easter),
        WorldItem(kind: "easter/bunny", title: "Bunny", height: 40, category: .easter),
        WorldItem(kind: "easter/chick", title: "Chick", height: 24, category: .easter),
        WorldItem(kind: "easter/lamb", title: "Lamb", height: 38, category: .easter),
        WorldItem(kind: "easter/choco", title: "Chocolate Bunny", height: 38, category: .easter),
        WorldItem(kind: "easter/eggtree", title: "Egg Tree", height: 62, category: .easter),
        WorldItem(kind: "easter/blossom", title: "Blossom Tree", height: 100, category: .nature),
        WorldItem(kind: "easter/tulips", title: "Tulips", height: 36, category: .nature),
        WorldItem(kind: "easter/daffodils", title: "Daffodils", height: 34, category: .nature),
        WorldItem(kind: "easter/carrots", title: "Carrots", height: 22, category: .nature),
        WorldItem(kind: Lights.eggs, title: "Egg Garland", height: 40, category: .decor),
        WorldItem(kind: "person:man", title: "Man", height: 50, category: .people),
        WorldItem(kind: "person:woman", title: "Woman", height: 50, category: .people),
        WorldItem(kind: "island:easter", title: "Spring Island", height: 230, category: .sky),
    ]

    /// Rain: cottages with gutters and rain barrels, puddles and wellies, a frog, a rubber duck and a paper boat —
    /// and the storm's own: Zeus on his cloud and Poseidon on his wave.
    static let rain: [WorldItem] = [
        WorldItem(kind: "house:rain", title: "Yellow Cottage", height: 120, category: .buildings),
        WorldItem(kind: "house:rain2", title: "Sage Cottage", height: 110, category: .buildings),
        WorldItem(kind: "house:rain3", title: "Blue Cottage", height: 100, category: .buildings),
        WorldItem(kind: "rain/umbrella", title: "Umbrella", height: 62, category: .rainyDay),
        WorldItem(kind: "rain/umbrella_stand", title: "Umbrella Stand", height: 46, category: .rainyDay),
        WorldItem(kind: "rain/wellies", title: "Wellies", height: 28, category: .rainyDay),
        WorldItem(kind: "rain/puddle", title: "Puddle", height: 12, category: .rainyDay),
        WorldItem(kind: "rain/duck", title: "Rubber Duck", height: 26, category: .rainyDay),
        WorldItem(kind: "rain/boat", title: "Paper Boat", height: 24, category: .rainyDay),
        WorldItem(kind: "rain/frog", title: "Frog", height: 26, category: .rainyDay),
        WorldItem(kind: "rain/snail", title: "Snail", height: 20, category: .rainyDay),
        WorldItem(kind: "rain/barrel", title: "Rain Barrel", height: 40, category: .rainyDay),
        WorldItem(kind: "rain/zeus", title: "Zeus", height: 84, category: .storm),
        WorldItem(kind: "rain/poseidon", title: "Poseidon", height: 84, category: .storm),
        WorldItem(kind: "rain/tree", title: "Tree", height: 100, category: .nature),
        WorldItem(kind: "rain/bush", title: "Flower Bush", height: 34, category: .nature),
        WorldItem(kind: "rain/mushrooms", title: "Mushrooms", height: 30, category: .nature),
        WorldItem(kind: "rain/cattails", title: "Cattails", height: 50, category: .nature),
        WorldItem(kind: "rain/lamp", title: "Street Lamp", height: 84, category: .decor),
        WorldItem(kind: Lights.clothesline, title: "Clothesline", height: 40, category: .decor),
        WorldItem(kind: "person:man", title: "Man", height: 50, category: .people),
        WorldItem(kind: "person:woman", title: "Woman", height: 50, category: .people),
        WorldItem(kind: "island:rain", title: "Rain Island", height: 230, category: .sky),
    ]

    /// New Year's Eve: the same kinds of things as Christmas, each made for the party (houses dressed for it, its own
    /// island, party lights and bunting) — and fireworks to set off with a click.
    static let newYear: [WorldItem] = [
        WorldItem(kind: "house:newyear", title: "Party House", height: 120, category: .buildings),
        WorldItem(kind: "house:newyear2", title: "Teal House", height: 110, category: .buildings),
        WorldItem(kind: "house:newyear3", title: "Cream House", height: 100, category: .buildings),
        WorldItem(kind: "newyear/champagne", title: "Champagne", height: 46, category: .newYear),
        WorldItem(kind: "newyear/glasses", title: "Glasses", height: 30, category: .newYear),
        WorldItem(kind: "newyear/balloon_gold", title: "Balloon", height: 64, category: .newYear),
        WorldItem(kind: "newyear/balloon_silver", title: "Balloon", height: 60, category: .newYear),
        WorldItem(kind: "newyear/balloon_red", title: "Balloon", height: 62, category: .newYear),
        WorldItem(kind: "newyear/disco_ball", title: "Disco Ball", height: 44, category: .newYear),
        WorldItem(kind: "newyear/clock", title: "Clock", height: 54, category: .newYear),
        WorldItem(kind: "newyear/party_hat", title: "Party Hat", height: 24, category: .newYear),
        WorldItem(kind: "newyear/pyro_cannon", title: "Cannon", height: 48, category: .fireworks),
        WorldItem(kind: "newyear/pyro_rocket", title: "Rocket", height: 60, category: .fireworks),
        WorldItem(kind: "newyear/pyro_golden", title: "Golden Rain", height: 62, category: .fireworks),
        WorldItem(kind: "newyear/pyro_comet", title: "Comet", height: 70, category: .fireworks),
        WorldItem(kind: "newyear/pyro_whistler", title: "Whistler", height: 56, category: .fireworks),
        WorldItem(kind: "newyear/pyro_bigbang", title: "Big Bang", height: 64, category: .fireworks),
        WorldItem(kind: "newyear/pyro_roman", title: "Roman Candle", height: 66, category: .fireworks),
        WorldItem(kind: "newyear/pyro_fountain", title: "Fountain", height: 40, category: .fireworks),
        WorldItem(kind: "newyear/pyro_battery", title: "Battery", height: 38, category: .fireworks),
        WorldItem(kind: "newyear/pyro_firecracker", title: "Firecracker", height: 30, category: .fireworks),
        WorldItem(kind: "newyear/pyro_string", title: "Firecracker String", height: 50, category: .fireworks),
        WorldItem(kind: "newyear/rocket_box", title: "Fireworks Box", height: 36, category: .fireworks),
        WorldItem(kind: Lights.fuse, title: "Fuse", height: 40, category: .fireworks),
        WorldItem(kind: Lights.gold, title: "Party Lights", height: 40, category: .decor),
        WorldItem(kind: Lights.bunting, title: "Bunting", height: 40, category: .decor),
        WorldItem(kind: "person:man", title: "Man", height: 50, category: .people),
        WorldItem(kind: "person:woman", title: "Woman", height: 50, category: .people),
        WorldItem(kind: "island:newyear", title: "Party Island", height: 230, category: .sky),
    ]

    static let christmas: [WorldItem] = [
        WorldItem(kind: "house", title: "Cottage", height: 120, category: .buildings),
        WorldItem(kind: "npcs_props/cabin_large", title: "Log Cabin", height: 110, category: .buildings),
        WorldItem(kind: "npcs_props/cabin_small", title: "Little Cabin", height: 100, category: .buildings),
        WorldItem(kind: "xmas/tree_decorated", title: "Christmas Tree", height: 120, category: .christmas),
        WorldItem(kind: WorldArt.snowplow, title: "Snowplow", height: 34, category: .christmas),
        WorldItem(kind: "reindeer/reindeer_idle_0", title: "Reindeer", height: 62, category: .christmas),
        WorldItem(kind: "reindeer/sleigh_empty", title: "Sleigh", height: 44, category: .christmas),
        WorldItem(kind: "xmas/gift_red", title: "Present", height: 30, category: .christmas),
        WorldItem(kind: "xmas/gift_green", title: "Present", height: 26, category: .christmas),
        WorldItem(kind: "xmas/gift_blue", title: "Present", height: 34, category: .christmas),
        WorldItem(kind: "xmas/candy_cane", title: "Candy Cane", height: 46, category: .christmas),
        WorldItem(kind: "xmas/gingerbread", title: "Gingerbread", height: 40, category: .christmas),
        WorldItem(kind: "xmas/wreath", title: "Wreath", height: 44, category: .christmas),
        WorldItem(kind: "xmas/stocking", title: "Stocking", height: 40, category: .christmas),
        WorldItem(kind: Cannon.kind, title: "Christmas Cannon", height: 84, category: .christmas),
        WorldItem(kind: "npcs_props/tree_0", title: "Pine", height: 90, category: .nature),
        WorldItem(kind: "npcs_props/tree_1", title: "Snowy Pine", height: 90, category: .nature),
        WorldItem(kind: "npcs_props/drift_l", title: "Snowdrift", height: 40, category: .nature),
        WorldItem(kind: "npcs_props/lantern_ground", title: "Lantern", height: 38, category: .decor),
        WorldItem(kind: "lamp:hanging", title: "Hanging Lantern", height: 26, category: .decor),
        WorldItem(kind: Lights.kind, title: "Christmas Lights", height: 40, category: .decor),
        WorldItem(kind: "santa/gift_sack", title: "Gift Sack", height: 42, category: .decor),
        WorldItem(kind: "person:man", title: "Man", height: 50, category: .people),
        WorldItem(kind: "person:woman", title: "Woman", height: 50, category: .people),
        WorldItem(kind: WorldArt.santa, title: "Santa", height: 60, category: .people), // once he's been unlocked
        WorldItem(kind: "island", title: "Flying Island", height: 230, category: .sky),
        // Not placed: clicking one dresses every folder on the Desktop in it (FolderThemer).
        WorldItem(kind: "folders/xmas_snowy", title: "Snowy", height: 0, category: .folders),
        WorldItem(kind: "folders/xmas_gift", title: "Gift", height: 0, category: .folders),
        WorldItem(kind: "folders/xmas_holly", title: "Holly", height: 0, category: .folders),
    ]
}

// MARK: - Art

/// Images and Blender-computed points (chimney, door, window, roof, island surface…) for world objects.
@MainActor
enum WorldArt {
    struct Art {
        let image: CGImage
        let size: CGSize            // pixels
        var aspect: CGFloat { size.width / size.height }
        let base: CGPoint           // the point that stands on the surface, as fractions (x from left, y from bottom)
        let anchors: [String: CGPoint]
        let pxPerMetre: CGFloat
        let lights: [(at: CGPoint, color: String)]
    }

    private static var cache: [String: Art] = [:]
    private static let meta: [String: Any] = {
        guard let url = AppResource.url("Sprites/world/world.json"), let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return json
    }()

    /// Things that do something when clicked on the desktop.
    static func reacts(_ kind: String) -> Bool {
        kind == "newyear/rocket_box" || kind == "newyear/champagne" || kind.hasPrefix("newyear/balloon") || kind.hasPrefix("newyear/pyro_")
            || rainReacts.contains(kind) || (kind.hasPrefix("easter/") && kind != "easter/blossom")
            || (kind.hasPrefix("valentine/") && !["valentine/arch", "valentine/bench", "valentine/topiary"].contains(kind))
            || kind.hasPrefix("halloween/") || kind == spider || kind == "thanksgiving/leafpile" || kind.hasPrefix("stpatrick/") || kind.hasPrefix("summer/")
    }

    /// The rainy things that do something when clicked.
    static let rainReacts: Set<String> = ["rain/zeus", "rain/poseidon", "rain/duck", "rain/frog", "rain/umbrella", "rain/puddle",
                                          "rain/boat", "rain/snail", "rain/barrel", "rain/lamp"]

    /// An island's front layer (Sprites/world/<name>_front.png), if it has one.
    static func front(_ kind: String) -> CGImage? {
        if let cached = fronts[kind] { return cached }
        let image = SpriteLibrary.image("world/\(worldName(kind))_front")?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        fronts[kind] = image
        return image
    }
    private static var fronts: [String: CGImage?] = [:]

    static func art(_ kind: String) -> Art? {
        // (a character's picture wears the theme's costume)
        let key = personStyle(kind) != nil ? "\(kind)#\(PuppetCostume.of(WeatherSettings.shared.effectiveTheme))" : kind
        if let cached = cache[key] { return cached }
        if Lights.isString(kind) { // drawn live between its two ends; this is just the palette's picture
            let tile = Lights.tile(kind)
            let art = Art(image: tile, size: CGSize(width: tile.width, height: tile.height), base: CGPoint(x: 0.5, y: 0.5),
                          anchors: [:], pxPerMetre: 1, lights: [])
            cache[kind] = art
            return art
        }
        if kind == Cannon.kind, let image = Cannon.paletteImage() { // three pictures, the barrel aimed
            let art = Art(image: image, size: CGSize(width: image.width, height: image.height),
                          base: CGPoint(x: 0.5, y: Cannon.foot / Cannon.canvas.height), anchors: [:], pxPerMetre: 1, lights: [])
            cache[kind] = art
            return art
        }
        if let style = personStyle(kind) { // a jointed character: its picture stands in for it in Theme Studio
            let image = puppetPicture(style)
            let art = Art(image: image, size: CGSize(width: image.width, height: image.height), base: CGPoint(x: 19.0 / 50, y: 2.0 / 66),
                          anchors: [:], pxPerMetre: 1, lights: [])
            cache[key] = art
            return art
        }
        let path = isHouse(kind) || isIsland(kind) ? "world/\(worldName(kind))" : kind == Self.lamp ? "npcs_props/lantern_hanging_0" : kind == Self.spider ? "halloween/spider"
            : kind == Self.santa ? "santa/santa_ready" : kind
        guard let image = SpriteLibrary.image(path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        var anchors: [String: CGPoint] = [:], lights: [(CGPoint, String)] = [], ppm: CGFloat = 1
        if let entry = meta[worldName(kind)] as? [String: Any] {
            for (name, value) in entry["anchors"] as? [String: [Double]] ?? [:] where value.count == 2 {
                anchors[name] = CGPoint(x: value[0], y: value[1])
            }
            for light in entry["lights"] as? [[String: Any]] ?? [] {
                if let at = light["at"] as? [Double], at.count == 2 { lights.append((CGPoint(x: at[0], y: at[1]), light["color"] as? String ?? "Y")) }
            }
            ppm = CGFloat((entry["pxPerMetre"] as? NSNumber)?.doubleValue ?? 1)
        }
        let base: CGPoint
        if isHouse(kind) {
            base = anchors["base"] ?? CGPoint(x: 0.5, y: 0)
        } else if isHanging(kind) {
            base = CGPoint(x: 0.5, y: 1) // hangs from the top of its handle
        } else if isIsland(kind) { // the middle of its top
            let l = anchors["surface_left"] ?? .zero, r = anchors["surface_right"] ?? CGPoint(x: 1, y: 0)
            base = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
        } else if kind == snowplow {
            base = CGPoint(x: 0.5, y: 1.5 / 40) // set into the ground a little, so its round wheels touch it (as it drives)
        } else {
            base = CGPoint(x: 0.5, y: 0.02)
        }
        let art = Art(image: image, size: size, base: base, anchors: anchors, pxPerMetre: ppm, lights: lights)
        cache[kind] = art
        return art
    }

    /// A house people can go into ("house", or a theme's own: "house:newyear"…) — same model, so the same door,
    /// window and chimney points; and a flying island ("island", "island:newyear").
    nonisolated static func isHouse(_ kind: String) -> Bool { kind == "house" || kind.hasPrefix("house:") || houseAliases[kind] != nil }
    nonisolated static func isIsland(_ kind: String) -> Bool { kind == "island" || kind.hasPrefix("island:") }
    /// Its picture and points in Sprites/world: "house:newyear2" -> "house_newyear2".
    nonisolated static func worldName(_ kind: String) -> String { houseAliases[kind] ?? kind.replacingOccurrences(of: ":", with: "_") }
    /// Christmas's two cabins kept their old names (saved scenes use them) but are now the same house as the Cottage.
    nonisolated static let houseAliases = ["npcs_props/cabin_large": "house_xmas2", "npcs_props/cabin_small": "house_xmas3"]

    nonisolated static let snowplow = "xmas/snowplow"
    nonisolated static let santa = "person:santa"

    /// A lantern hanging on a string from a folder on the desktop.
    static let lamp = "lamp:hanging"
    /// Halloween: a spider dangling on its thread from a folder (it swings like the lantern).
    nonisolated static let spider = "spider:hanging"
    /// Things that hang from a folder on the desktop and swing.
    static func isHanging(_ kind: String) -> Bool { kind == lamp || kind == spider }
    static let lampString: CGFloat = 12

    /// "person:man" / "person:woman": a character that walks on whatever it was put on.
    static func personStyle(_ kind: String) -> PuppetStyle? {
        switch kind {
        case "person:man": .man
        case "person:woman": .woman
        default: nil
        }
    }

    /// The puppet standing idle, 50 × 66 points with the feet at (19, 2) — the same size it walks at.
    private static func puppetPicture(_ style: PuppetStyle) -> CGImage {
        let scale: CGFloat = 3
        let ctx = CGContext(data: nil, width: Int(50 * scale), height: Int(66 * scale), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let layer = PuppetLayer()
        layer.bounds = CGRect(x: -19, y: -2, width: 50, height: 66)
        layer.configure(style, scale: scale)
        layer.dress(PuppetCostume.of(WeatherSettings.shared.effectiveTheme))
        layer.apply(PuppetSolver.solve(PuppetMotion.idle(1), rig: layer.rig))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 19, y: 2) // render(in:) draws from the layer's origin, not its bounds' corner: the figure's left half was cut off
        layer.render(in: ctx)
        return ctx.makeImage()!
    }

    /// Height for a house standing on an island so both are drawn at the same real-world scale.
    static func heightOnIsland(_ kind: String, islandHeight: Double) -> Double? {
        guard let island = art("island"), let object = art(kind), isHouse(kind) else { return nil }
        let pointsPerMetre = islandHeight / Double(island.size.height) * Double(island.pxPerMetre)
        return Double(object.size.height) / Double(object.pxPerMetre) * pointsPerMetre
    }
}

// MARK: - Resolving anchors

/// Surfaces of one display that things can stand on, in display-local points (origin bottom-left).
struct WorldSurface {
    enum Kind { case dock, floor, window(TrackedWindow), widget(TrackedWindow), island(UUID) }
    let kind: Kind
    let from: CGPoint
    let to: CGPoint           // usually horizontal; an island's top is slightly tilted

    func point(at t: Double) -> CGPoint {
        CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
    }

    func fraction(of x: CGFloat) -> Double { Double(min(max((x - from.x) / max(to.x - from.x, 1), 0), 1)) }

    func y(at x: CGFloat) -> CGFloat { point(at: fraction(of: x)).y }

    /// Where on this surface an anchor is (on the Dock: kept from its nearer end).
    func point(for a: WorldAnchor) -> CGPoint {
        if case .dock = kind {
            if let d = a.dockLeft { return point(at: fraction(of: from.x + d)) }
            if let d = a.dockRight { return point(at: fraction(of: to.x - d)) }
        }
        return point(at: a.x)
    }

    /// The anchor for a spot at `x` on this surface.
    func anchor(at x: CGFloat, screen: String, y: Double = 0) -> WorldAnchor {
        var a = WorldAnchor(kind: anchorKind, key: key, screen: screen, x: fraction(of: x), y: y)
        switch kind {
        case .dock:
            let left = max(x - from.x, 0), right = max(to.x - x, 0)
            if left <= right { a.dockLeft = Double(left) } else { a.dockRight = Double(right) }
        case .window(let w): a.near = Self.widgetKey(w.frame)
        default: break
        }
        return a
    }

    /// A key's size and spot (see `widgetKey`).
    static func parseKey(_ key: String) -> (size: CGSize, spot: CGPoint)? {
        let fields = key.split(separator: "@")
        guard key.hasPrefix("@"), fields.count == 2 else { return nil }
        let size = fields[0].split(separator: "x").compactMap { Double($0) }
        let spot = fields[1].split(separator: ",").compactMap { Double($0) }
        guard size.count == 2, spot.count == 2 else { return nil }
        return (CGSize(width: size[0], height: size[1]), CGPoint(x: spot[0], y: spot[1]))
    }

    /// "@164x164@626,832": a widget's size, then where it was (moved, it's still found by its size).
    static func widgetKey(_ f: CGRect) -> String { "@\(Int(f.width))x\(Int(f.height))@\(Int(f.midX)),\(Int(f.maxY))" }

    var anchorKind: WorldAnchor.Kind {
        switch kind {
        case .dock: .dock
        case .floor: .floor
        case .window: .window
        case .widget: .widget
        case .island: .island
        }
    }

    var key: String {
        switch kind {
        case .window(let w): w.owner
        // A widget by its size and spot, never its name: macOS shows window names only with Screen Recording allowed
        // (so they come and go), and two widgets of one app share a name.
        case .widget(let w): Self.widgetKey(w.frame)
        case .island(let id): id.uuidString
        default: ""
        }
    }
}

/// Where each object of one display is right now.
@MainActor
struct WorldLayout {
    struct Placed {
        let object: WorldObject
        let art: WorldArt.Art
        var base: CGPoint             // display-local
        var size: CGSize
        let layer: Layer
        /// Where it would be without a layer set in Layers (what it stands on decides).
        var natural: Layer
        var frame: CGRect { CGRect(x: base.x - size.width * art.base.x, y: base.y - size.height * art.base.y, width: size.width, height: size.height) }
    }
    /// Which occlusion group an object belongs to.
    enum Layer: Hashable { case dock, back, window(CGWindowID) }

    let screenName: String
    let screen: CGRect                // global AppKit frame of the display
    var placed: [Placed] = []
    var surfaces: [WorldSurface] = []
    /// Folders on the desktop of this display (display-local picture rects): lamps hang from them.
    var folders: [(name: String, picture: CGRect)] = []
    /// Every file and folder on this display's desktop (lights can be tied to any of them).
    var icons: [(name: String, picture: CGRect)] = []
    /// Strings of lights: where their two ends are now, and the windows that hide them.
    var lights: [(object: WorldObject, a: CGPoint, b: CGPoint, layer: Layer, natural: Layer)] = []

    /// The occlusion group set in Layers, if it still applies (never for things on the Dock: always in front).
    static func chosenLayer(_ object: WorldObject, natural: Layer) -> Layer? {
        guard let key = object.layer, natural != .dock else { return nil }
        if key == "back" { return .back }
        let parts = key.split(separator: "|", maxSplits: 1)
        guard parts.count == 2, let id = CGWindowID(parts[0]),
              WindowTracker.shared.stack.contains(where: { $0.id == id && $0.owner == parts[1] }) else { return nil }
        return .window(id)
    }

    /// How a layer is kept in a `WorldObject` (nil: none set).
    static func layerKey(_ layer: Layer) -> String? {
        switch layer {
        case .back: return "back"
        case .window(let id): return WindowTracker.shared.stack.first { $0.id == id }.map { "\(id)|\($0.owner)" }
        case .dock: return nil
        }
    }

    /// The top of the usable screen, right under the menu bar (display-local): a lamp hangs from it when it isn't
    /// tied to a folder or under a window.
    var ceiling: CGFloat = 0

    /// Where a hanging lamp's (or spider's) string is tied: under its folder, under the bottom edge of a widget or a
    /// window, or from the top of the screen.
    func hook(for a: WorldAnchor) -> CGPoint? {
        switch a.kind {
        case .icon: return folders.first { $0.name == a.key }.map { Self.lampHook($0.picture) }
        case .free: return CGPoint(x: a.x * screen.width, y: ceiling)
        case .window, .widget:
            guard let s = surface(for: a), let bottom = underside(of: s) else { return nil }
            return CGPoint(x: s.point(at: a.x).x, y: bottom)
        default: return nil
        }
    }

    /// The bottom edge of a widget's or a window's surface (display-local y).
    func underside(of s: WorldSurface) -> CGFloat? {
        switch s.kind {
        case .window(let w), .widget(let w): return w.frame.minY - screen.minY
        default: return nil
        }
    }

    /// Where a lamp's string is tied: the folder picture's lower right corner.
    static func lampHook(_ picture: CGRect) -> CGPoint { CGPoint(x: picture.maxX - 9, y: picture.minY + 8) }

    init(objects: [WorldObject], screen: NSScreen, time: CFTimeInterval) {
        screenName = screen.localizedName
        self.screen = screen.frame
        let tracker = WindowTracker.shared
        let origin = screen.frame.origin
        func local(_ r: CGRect) -> CGRect { r.offsetBy(dx: -origin.x, dy: -origin.y) }

        var dockRect: CGRect?
        // A hidden Dock leaves only a sliver at the screen edge: then there is no Dock to stand on.
        if let dock = tracker.dockFrame, dock.intersects(screen.frame), dock.maxY - screen.frame.minY > 8 {
            let d = local(dock); dockRect = d
            surfaces.append(WorldSurface(kind: .dock, from: CGPoint(x: d.minX, y: d.maxY), to: CGPoint(x: d.maxX, y: d.maxY)))
        }
        surfaces.append(WorldSurface(kind: .floor, from: .zero, to: CGPoint(x: screen.frame.width, y: 0)))
        let usableTop = screen.visibleFrame.maxY - screen.frame.minY - 2 // a top right under the menu bar is hidden by it
        ceiling = usableTop
        for w in tracker.windows where w.frame.intersects(screen.frame) {
            let f = local(w.frame)
            guard f.maxY < usableTop else { continue }
            surfaces.append(WorldSurface(kind: w.isWidget ? .widget(w) : .window(w),
                                         from: CGPoint(x: f.minX + 6, y: f.maxY), to: CGPoint(x: f.maxX - 6, y: f.maxY)))
        }

        for icon in DesktopIcons.shared.icons where icon.picture.intersects(screen.frame) {
            icons.append((icon.name, local(icon.picture)))
            if icon.isFolder { folders.append((icon.name, local(icon.picture))) }
        }

        let mine = objects.filter { $0.anchor.screen == screenName }
        // Islands first: other things can stand on them.
        for object in mine where WorldArt.isIsland(object.kind) {
            guard let art = WorldArt.art(object.kind) else { continue }
            let size = CGSize(width: object.height * art.aspect, height: object.height)
            let bob = sin(time * 1.1 + Double(abs(object.id.hashValue % 100))) * 3
            let base = CGPoint(x: object.anchor.x * screen.frame.width, y: object.anchor.y * screen.frame.height + bob)
            let p = Placed(object: object, art: art, base: base, size: size, layer: Self.chosenLayer(object, natural: .back) ?? .back, natural: .back)
            placed.append(p)
            if let l = art.anchors["surface_left"], let r = art.anchors["surface_right"] {
                let f = p.frame
                surfaces.append(WorldSurface(kind: .island(object.id),
                                             from: CGPoint(x: f.minX + l.x * f.width, y: f.minY + l.y * f.height),
                                             to: CGPoint(x: f.minX + r.x * f.width, y: f.minY + r.y * f.height)))
            }
        }
        for object in mine where Lights.isString(object.kind) && !Lights.isFuse(object.kind) { // hung between two points; gone if either end is
            guard let end2 = object.anchor2, let a = end(object.anchor), let b = end(end2) else { continue }
            let layer: Layer
            switch (a.layer, b.layer) {
            case (.window(let id), _), (_, .window(let id)): layer = .window(id)
            case (.dock, .dock): layer = .dock
            default: layer = .back
            }
            lights.append((object, a.point, b.point, Self.chosenLayer(object, natural: layer) ?? layer, layer))
        }
        for object in mine where !WorldArt.isIsland(object.kind) && !Lights.isString(object.kind) {
            guard let art = WorldArt.art(object.kind) else { continue }
            let size = CGSize(width: object.height * art.aspect, height: object.height)
            let a = object.anchor
            var base: CGPoint?, layer = Layer.back
            switch a.kind {
            case _ where WorldArt.isHanging(object.kind): // on its string, from wherever it's tied; gone with that
                if let hook = hook(for: a) { base = CGPoint(x: hook.x, y: hook.y - WorldArt.lampString) }
                if a.kind == .window, let s = surface(for: a), case .window(let w) = s.kind { layer = .window(w.id) }
            case .free:
                base = CGPoint(x: a.x * screen.frame.width, y: a.y * screen.frame.height)
            case .dock:
                if let s = surfaces.first(where: { if case .dock = $0.kind { true } else { false } }) { base = s.point(for: a); layer = .dock }
                else if let s = surfaces.first(where: { if case .floor = $0.kind { true } else { false } }) {
                    base = s.point(at: Self.dockToFloor(a.x, screen: screen.frame)) // Dock hidden: on the ground below it
                }
            case .floor:
                if let s = surfaces.first(where: { if case .floor = $0.kind { true } else { false } }) {
                    base = s.point(at: a.x)
                    if let dockRect, dockRect.minX < base!.x, base!.x < dockRect.maxX { layer = .dock } // in front of the Dock
                }
            case .window, .widget:
                if let s = surface(for: a) {
                    base = s.point(at: a.x)
                    if case .window(let w) = s.kind { layer = .window(w.id) }
                }
            case .island: // in the island's layer: it goes wherever the island is put in Layers
                if let s = surfaces.first(where: { $0.anchorKind == .island && $0.key == a.key }) { base = s.point(at: a.x) }
                if let island = placed.first(where: { $0.object.id.uuidString == a.key }) { layer = island.layer }
            case .icon: // hangs under its folder; gone with the folder
                if let f = folders.first(where: { $0.name == a.key }) {
                    let hook = Self.lampHook(f.picture)
                    base = CGPoint(x: hook.x, y: hook.y - WorldArt.lampString)
                }
            }
            if let base { placed.append(Placed(object: object, art: art, base: base, size: size, layer: Self.chosenLayer(object, natural: layer) ?? layer, natural: layer)) }
        }
        for object in mine where Lights.isFuse(object.kind) { // fuses: from one placed firework to another
            guard let a2 = object.anchor2, let a = fuseEnd(object.anchor), let b = fuseEnd(a2) else { continue }
            let layer: Layer
            switch (a.layer, b.layer) {
            case (.window(let id), _), (_, .window(let id)): layer = .window(id)
            case (.dock, .dock): layer = .dock
            default: layer = .back
            }
            lights.append((object, a.point, b.point, Self.chosenLayer(object, natural: layer) ?? layer, layer))
        }
    }

    /// A fuse's end: "obj:<id>" is the firework it's tied to (at its foot).
    private func fuseEnd(_ a: WorldAnchor) -> (point: CGPoint, layer: Layer)? {
        guard a.key.hasPrefix("obj:"), let id = UUID(uuidString: String(a.key.dropFirst(4))),
              let p = placed.first(where: { $0.object.id == id }) else { return nil }
        let f = p.frame
        return (CGPoint(x: f.midX, y: f.minY + min(f.height * 0.12, 6)), p.layer)
    }

    /// Where a fuse being laid would be tied: the firework under the pointer (nil: none there).
    static func fuseEnd(at p: CGPoint, in layout: WorldLayout, screen: NSScreen) -> (anchor: WorldAnchor, point: CGPoint)? {
        guard let hit = layout.placed.last(where: { isFirework($0.object.kind) && $0.frame.insetBy(dx: -8, dy: -8).contains(p) }) else { return nil }
        let f = hit.frame
        return (WorldAnchor(kind: .free, key: "obj:\(hit.object.id.uuidString)", screen: screen.localizedName, x: 0, y: 0),
                CGPoint(x: f.midX, y: f.minY + min(f.height * 0.12, 6)))
    }

    static func isFirework(_ kind: String) -> Bool { kind.hasPrefix("newyear/pyro_") || kind == "newyear/rocket_box" }

    /// Whether `object` is a fuse tied to the thing `id`.
    static func isFuse(_ object: WorldObject, to id: UUID) -> Bool {
        Lights.isFuse(object.kind) && (object.anchor.key == "obj:\(id.uuidString)" || object.anchor2?.key == "obj:\(id.uuidString)")
    }

    /// The fireworks tied together by fuses: pairs of ids.
    var fuseLinks: [(UUID, UUID)] {
        lights.compactMap { string in
            guard Lights.isFuse(string.object.kind), let b = string.object.anchor2,
                  let x = UUID(uuidString: String(string.object.anchor.key.dropFirst(4))), let y = UUID(uuidString: String(b.key.dropFirst(4))) else { return nil }
            return (x, y)
        }
    }

    /// Where along the screen bottom a spot on the Dock is (the Dock spans the middle of the screen).
    static func dockToFloor(_ x: Double, screen: CGRect) -> Double {
        let frame = WindowTracker.shared.dockFrame ?? CGRect(x: screen.minX + screen.width * 0.2, y: 0, width: screen.width * 0.6, height: 0)
        return (frame.minX - screen.minX + x * frame.width) / max(screen.width, 1)
    }

    /// The surface an anchor is on: by its key, or — for a widget without a name — the widget nearest to where it was.
    func surface(for a: WorldAnchor) -> WorldSurface? {
        switch a.kind {
        case .dock, .floor: return surfaces.first { $0.anchorKind == a.kind }
        case .free, .icon: return nil
        default:
            let same = surfaces.filter { $0.anchorKind == a.kind && $0.key == a.key }
            if same.count > 1, let hint = a.near.flatMap(WorldSurface.parseKey) { // several windows of one app: where it was
                return same.min { distance($0, hint.spot) < distance($1, hint.spot) }
            }
            if let first = same.first { return first }
            guard a.kind == .widget else { return nil }
            guard let (size, spot) = WorldSurface.parseKey(a.key) else { // older scenes: a widget by its name
                return surfaces.first { if case .widget(let w) = $0.kind { w.title == a.key } else { false } }
            }
            // The same-sized widget nearest to where it was (it may have been moved since).
            return surfaces.filter { s in
                guard case .widget(let w) = s.kind else { return false }
                return abs(w.frame.width - size.width) < 3 && abs(w.frame.height - size.height) < 3
            }.min { distance($0, spot) < distance($1, spot) }
        }
    }

    /// How far a window's or widget's top middle is from `spot` (global points).
    private func distance(_ s: WorldSurface, _ spot: CGPoint) -> CGFloat {
        switch s.kind {
        case .window(let w), .widget(let w): return hypot(w.frame.midX - spot.x, w.frame.maxY - spot.y)
        default: return .greatestFiniteMagnitude
        }
    }

    /// The same spot, kept the current way (saving): older scenes kept the Dock as a fraction of its width, widgets
    /// by name and windows by their app alone.
    func refreshed(_ a: WorldAnchor) -> WorldAnchor {
        guard a.screen == screenName else { return a }
        let old: Bool
        switch a.kind {
        case .dock: old = a.dockLeft == nil && a.dockRight == nil
        case .widget: old = !a.key.hasPrefix("@")
        case .window: old = a.near == nil
        default: old = false
        }
        guard old, let s = surface(for: a) else { return a }
        return s.anchor(at: s.point(at: a.x).x, screen: a.screen, y: a.y)
    }

    /// Where an end of a string of lights is tied (display-local), and the windows that hide it.
    func end(_ a: WorldAnchor) -> (point: CGPoint, layer: Layer)? {
        switch a.kind {
        case .free:
            return (CGPoint(x: a.x * screen.width, y: a.y * screen.height), .back)
        case .icon:
            return icons.first { $0.name == a.key }.map { (CGPoint(x: $0.picture.midX, y: $0.picture.maxY - 5), .back) }
        case .dock, .floor, .window, .widget, .island:
            guard let s = surface(for: a) else { return nil }
            let layer: Layer
            switch s.kind {
            case .window(let w): layer = .window(w.id)
            case .dock: layer = .dock
            default: layer = .back
            }
            return (s.point(for: a), layer)
        }
    }

    /// The highest surface right below `p` (things dropped there land on it, like falling).
    func surface(below p: CGPoint, reach: CGFloat = 2000) -> WorldSurface? {
        surfaces.filter { s in
            p.x >= min(s.from.x, s.to.x) && p.x <= max(s.from.x, s.to.x) && s.y(at: p.x) <= p.y + 14 && p.y - s.y(at: p.x) < reach
        }.max { $0.y(at: p.x) < $1.y(at: p.x) }
    }
}

// MARK: - Rendering

/// The world's layers inside the character window: one group per occlusion level, each masked by the windows
/// that are in front of it, so a window covers things standing behind it exactly like the real desktop.
@MainActor
final class WorldRenderer {
    let root = CALayer()
    private let back = CALayer(), dock = CALayer()
    /// The wallpaper's sky (Santa far off, crossing the moon): behind every window and everything placed.
    let sky = CALayer()
    private var windowGroups: [CGWindowID: CALayer] = [:]
    private var nodes: [UUID: CALayer] = [:]
    private var masksGeneration = -1
    /// A window fills this display: only the Dock group (and the separate frame) should remain — the rest of the
    /// world is hidden, so nothing lingers in the gap below or beside the window.
    var screenFilled = false {
        didSet {
            guard screenFilled != oldValue else { return }
            masksGeneration = -1
            if !screenFilled { fadeBackIn = true } // the window went: the world comes back gently, with the backdrop
        }
    }
    private var fadeBackIn = false
    private let screen: NSScreen

    /// Back after a window filled the screen: fades in as long as the full-screen backdrop takes to melt away.
    static func fadeIn(_ layer: CALayer) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = CACurrentMediaTime() + 0.2 // as the curtain parts…
        fade.duration = 0.55                        // …and done when it's gone
        fade.fillMode = .backwards
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(fade, forKey: "fadeBackIn")
    }

    init(screen: NSScreen, size: CGSize) {
        self.screen = screen
        root.frame = CGRect(origin: .zero, size: size)
        for g in [sky, back, dock] { g.frame = root.bounds; root.addSublayer(g) }
    }

    func update(_ objects: [WorldObject], time: CFTimeInterval) -> WorldLayout {
        if !watchingIcons, objects.contains(where: { WorldArt.isHanging($0.kind) || Lights.isString($0.kind) }) { // tied to icons
            DesktopIcons.shared.start(); watchingIcons = true
        }
        let layout = WorldLayout(objects: objects, screen: screen, time: time)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        var live = Set<UUID>()
        // Stacking follows the scene's order (Layers): the last thing is the front one. Below zero, so the walkers,
        // cobwebs and grass added to the same groups stay in front of what's placed, as before.
        var depth: [UUID: CGFloat] = [:]
        for (i, o) in objects.enumerated() { depth[o.id] = CGFloat(i - objects.count) }
        for p in layout.placed {
            live.insert(p.object.id)
            let node = nodes[p.object.id] ?? makeNode(p)
            let group = groupLayer(p.layer)
            if node.superlayer !== group { group.addSublayer(node) }
            node.setZ(depth[p.object.id] ?? 0)
            let f = p.frame
            if WorldArt.isHanging(p.object.kind) {
                swing(node, p, time: time)
                continue
            }
            if node.bounds.size != f.size { resize(node, p) }
            node.setPosition(CGPoint(x: f.midX, y: f.midY))
            if p.object.kind == Cannon.kind { Cannon.pose(node, p.object, time: time) }
            node.setHidden((WorldArt.personStyle(p.object.kind) != nil || p.object.kind == WorldArt.snowplow || p.object.kind == WorldArt.santa
                            || Cannon.freed.contains(p.object.id))
                && !WorldEditor.shared.isEditing) // the live one walks (or drives); a reindeer picked up is out as a character
        }
        for (id, node) in nodes where !live.contains(id) { node.removeFromSuperlayer(); nodes[id] = nil }
        // An island's front (the lamp, its lights, the present at the edge): drawn over whatever stands on the island.
        var fronted = Set<UUID>()
        for p in layout.placed where WorldArt.isIsland(p.object.kind) {
            guard let image = WorldArt.front(p.object.kind) else { continue }
            fronted.insert(p.object.id)
            let front = islandFronts[p.object.id] ?? {
                let l = CALayer()
                l.contents = image
                l.contentsScale = screen.backingScaleFactor
                islandFronts[p.object.id] = l
                return l
            }()
            // Over the island and whatever stands on it, under anything put in front of them in Layers.
            let onIt = objects.filter { $0.anchor.kind == .island && $0.anchor.key == p.object.id.uuidString }.compactMap { depth[$0.id] }
            front.setZ((onIt + [depth[p.object.id] ?? 0]).max()! + 0.5)
            let group = groupLayer(p.layer)
            if front.superlayer !== group { group.addSublayer(front) }
            if front.frame != p.frame { front.frame = p.frame }
            let t = nodes[p.object.id]?.transform ?? CATransform3DIdentity
            if !CATransform3DEqualToTransform(front.transform, t) { front.transform = t }
            front.setHidden(nodes[p.object.id]?.isHidden ?? false)
        }
        for (id, l) in islandFronts where !fronted.contains(id) { l.removeFromSuperlayer(); islandFronts[id] = nil }
        var strung = Set<UUID>()
        for string in layout.lights {
            strung.insert(string.object.id)
            let node = lightNodes[string.object.id] ?? {
                let n = LightsNode(bounds: root.bounds, kind: string.object.kind)
                lightNodes[string.object.id] = n
                return n
            }()
            let group = groupLayer(string.layer)
            if node.layer.superlayer !== group { group.addSublayer(node.layer) }
            node.layer.setZ(depth[string.object.id] ?? 0)
            node.update(string.a, string.b, cord: string.object.cord.map { CGFloat($0) })
        }
        for (id, node) in lightNodes where !strung.contains(id) { node.layer.removeFromSuperlayer(); lightNodes[id] = nil }
        #if DEBUG
        let occlusion = !CommandLine.arguments.contains("--no-occlusion") // dev aid: see things hidden behind windows
        #else
        let occlusion = true
        #endif
        if occlusion, WindowTracker.shared.generation != masksGeneration { updateMasks(layout) }
        CATransaction.commit()
        notePointer(time: time)
        // Files and folders on the desktop now and then freeze over (not while Theme Studio is open).
        let frosty = ThemeStore.shared.live.frost && WeatherSettings.shared.isChristmas && !WorldEditor.shared.isEditing
        if frosty, !watchingIcons { DesktopIcons.shared.start(); watchingIcons = true }
        frost.update(icons: DesktopIcons.shared.icons, time: time, enabled: frosty)
        // At Halloween, cobwebs in the corners of windows and widgets.
        let spooky = ThemeStore.shared.live.cobwebs && WeatherSettings.shared.effectiveTheme == .halloween && !WeatherSettings.shared.isPaused
            && !WorldEditor.shared.isEditing
        cobwebs.update(surfaces: layout.surfaces, time: time, enabled: spooky)
        // In the rain, widgets slowly rust.
        let rainy = ThemeStore.shared.live.rust && WeatherSettings.shared.effectiveTheme == .rain && !WorldEditor.shared.isEditing
            && !WeatherSettings.shared.isPaused
        rust.update(widgets: WindowTracker.shared.windows, time: time, enabled: rainy)
        // At Easter, grass sprouts on windows, widgets and the Dock.
        let spring = ThemeStore.shared.live.grass && WeatherSettings.shared.effectiveTheme == .easter && !WeatherSettings.shared.isPaused
        meadow.update(surfaces: layout.surfaces, time: time, enabled: spring)
        return layout
    }

    private func groupLayer(_ layer: WorldLayout.Layer) -> CALayer {
        switch layer {
        case .dock: return dock
        case .back: return back
        case .window(let id):
            if let g = windowGroups[id] { return g }
            let g = CALayer(); g.frame = root.bounds
            root.insertSublayer(g, below: dock)
            windowGroups[id] = g
            masksGeneration = -1 // a new group needs its mask
            return g
        }
    }

    /// Back group: hidden behind every window. A window's group: hidden behind the windows in front of it.
    private func updateMasks(_ layout: WorldLayout) {
        masksGeneration = WindowTracker.shared.generation
        let windows = WindowTracker.shared.stack // front to back, our own (the Dashboard) too
        let origin = layout.screen.origin
        func mask(excluding rects: [CGRect]) -> CAShapeLayer {
            // The screen minus the union of the windows (an even-odd path would show through where an odd number
            // of windows overlap).
            var covered = CGPath(rect: .null, transform: nil)
            for r in rects { covered = covered.union(CGPath(rect: r.offsetBy(dx: -origin.x, dy: -origin.y), transform: nil)) }
            let path = CGPath(rect: root.bounds, transform: nil).subtracting(covered)
            let m = CAShapeLayer(); m.path = path; m.frame = root.bounds
            return m
        }
        back.mask = mask(excluding: windows.map(\.frame))
        sky.mask = mask(excluding: windows.map(\.frame))
        // A window filling the display hides everything but the Dock group (and the frame, which is a separate window).
        back.isHidden = screenFilled
        sky.isHidden = screenFilled
        for (id, group) in windowGroups {
            guard let index = windows.firstIndex(where: { $0.id == id }) else { group.isHidden = true; continue }
            group.isHidden = screenFilled
            group.mask = mask(excluding: windows[..<index].map(\.frame))
        }
        if fadeBackIn {
            fadeBackIn = false
            for layer in [back, sky] + Array(windowGroups.values) where !layer.isHidden { WorldRenderer.fadeIn(layer) }
        }
        for (id, group) in windowGroups where !windows.contains(where: { $0.id == id }) && group.sublayers?.isEmpty ?? true {
            group.removeFromSuperlayer(); windowGroups[id] = nil
        }
    }

    private func makeNode(_ p: WorldLayout.Placed) -> CALayer {
        let node = CALayer()
        node.name = p.object.kind
        nodes[p.object.id] = node
        if WorldArt.isHanging(p.object.kind) { buildLamp(node, p) } else { resize(node, p) }
        return node
    }

    // MARK: Lamps

    /// A hanging lamp swinging like a pendulum: it sways in the wind, swings when its folder is moved and when
    /// the pointer brushes past it, then settles.
    private struct Swing {
        var angle: CGFloat = 0, speed: CGFloat = 0
        var hook: CGPoint, hookVelocity: CGVector = .zero
        var time: CFTimeInterval
    }
    private var swings: [UUID: Swing] = [:]
    private var lightNodes: [UUID: LightsNode] = [:]
    private var islandFronts: [UUID: CALayer] = [:]
    private lazy var frost = Frost(parent: back, screen: screen.frame)
    private lazy var rust = Rust(parent: back, screen: screen.frame)
    private lazy var cobwebs = Cobwebs(screen: screen.frame) { [unowned self] in self.layer(for: $0) }
    private lazy var meadow = Meadow(screen: screen.frame) { [unowned self] in self.layer(for: $0) }

    /// The layer something standing on `s` is drawn in (hidden by the same windows as it).
    func layer(for s: WorldSurface) -> CALayer {
        switch s.kind {
        case .window(let w): groupLayer(.window(w.id))
        case .dock: dock
        default: back
        }
    }
    private var lastPointer: (p: CGPoint, time: CFTimeInterval)?
    private var watchingIcons = false

    /// The string, the lantern and its flame. The node hangs from its top centre (the knot on the folder).
    private func buildLamp(_ node: CALayer, _ p: WorldLayout.Placed) {
        node.sublayers?.forEach { $0.removeFromSuperlayer() }
        let lantern = p.frame.size, string = WorldArt.lampString
        node.bounds = CGRect(x: 0, y: 0, width: lantern.width, height: lantern.height + string)
        node.anchorPoint = CGPoint(x: 0.5, y: 1)
        let cord = CAShapeLayer()
        let path = CGMutablePath()
        path.move(to: CGPoint(x: lantern.width / 2, y: lantern.height + string))
        path.addLine(to: CGPoint(x: lantern.width / 2, y: lantern.height - 1))
        cord.path = path
        cord.strokeColor = CGColor(srgbRed: 24 / 255, green: 22 / 255, blue: 40 / 255, alpha: 1)
        cord.lineWidth = 1.1
        node.addSublayer(cord)
        let glow = CAGradientLayer() // the flame's warm light, fading out
        glow.type = .radial
        let d = lantern.width * 3.2
        glow.frame = CGRect(x: lantern.width / 2 - d / 2, y: lantern.height * 0.4 - d / 2, width: d, height: d)
        glow.colors = [CGColor(srgbRed: 1, green: 0.78, blue: 0.36, alpha: 0.55), CGColor(srgbRed: 1, green: 0.6, blue: 0.2, alpha: 0.18),
                       CGColor(srgbRed: 1, green: 0.55, blue: 0.2, alpha: 0)]
        glow.locations = [0, 0.4, 1]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5); glow.endPoint = CGPoint(x: 1, y: 1)
        let flicker = CAKeyframeAnimation(keyPath: "opacity") // runs in the window server: no CPU
        flicker.values = [1, 0.78, 0.95, 0.7, 1, 0.86, 0.93]
        flicker.keyTimes = [0, 0.12, 0.3, 0.45, 0.62, 0.8, 1]
        flicker.duration = 1.7 + Double(abs(p.object.id.hashValue % 7)) * 0.13
        flicker.repeatCount = .infinity; flicker.preferredFrameRateRange = .decor
        glow.add(flicker, forKey: "flicker")
        if p.object.kind == WorldArt.lamp { node.addSublayer(glow) } // (a spider doesn't glow)
        let picture = CALayer()
        picture.contents = p.art.image
        picture.contentsScale = screen.backingScaleFactor
        picture.frame = CGRect(origin: .zero, size: lantern)
        node.addSublayer(picture)
        // Snow settles on its little roof while it snows (it builds up over a minute).
        let cap = CAShapeLayer()
        let w = lantern.width * 0.74, h = lantern.height * 0.045, y = lantern.height * 0.655
        let mound = CGMutablePath()
        mound.move(to: CGPoint(x: lantern.width / 2 - w / 2, y: y))
        mound.addQuadCurve(to: CGPoint(x: lantern.width / 2 + w / 2, y: y), control: CGPoint(x: lantern.width / 2, y: y + h * 3))
        mound.closeSubpath()
        cap.path = mound
        cap.fillColor = CGColor(srgbRed: 0.97, green: 0.98, blue: 1, alpha: 1)
        cap.strokeColor = CGColor(srgbRed: 0.68, green: 0.75, blue: 0.87, alpha: 1)
        cap.lineWidth = 0.5
        let settle = CABasicAnimation(keyPath: "opacity")
        settle.fromValue = 0; settle.toValue = 1; settle.duration = 60; settle.fillMode = .forwards; settle.isRemovedOnCompletion = false
        if WeatherSettings.shared.effectiveMode == .snow { cap.add(settle, forKey: "settle") } else { cap.opacity = 0 }
        if p.object.kind == WorldArt.lamp { node.addSublayer(cap) }
    }

    private func swing(_ node: CALayer, _ p: WorldLayout.Placed, time: CFTimeInterval) {
        let hook = CGPoint(x: p.base.x, y: p.base.y + WorldArt.lampString)
        if node.bounds.width != p.frame.width { buildLamp(node, p) }
        var s = swings[p.object.id] ?? {
            var fresh = Swing(hook: hook, time: time)
            #if DEBUG
            if CommandLine.arguments.contains("--nudge-lamps") { fresh.speed = 3 } // dev aid: see them swing
            #endif
            return fresh
        }()
        let dt = CGFloat(min(max(time - s.time, 0), 1.0 / 20))
        if dt > 0 {
            // The folder moved: the knot's acceleration swings the lamp the other way.
            let v = CGVector(dx: (hook.x - s.hook.x) / dt, dy: (hook.y - s.hook.y) / dt)
            let ax = min(max((v.dx - s.hookVelocity.dx) / dt, -6000), 6000)
            s.hookVelocity = v
            let length = WorldArt.lampString + p.frame.height * 0.5
            let wind = CGFloat(WeatherSettings.shared.wind)
            let gust = wind * (4 + 2.5 * sin(CGFloat(time) * 1.3 + CGFloat(abs(p.object.id.hashValue % 100))))
            // A pendulum under the world's gravity: a lantern on a cord swings on for a while (it halves in ~4 s),
            // and the hook being jerked sideways swings it exactly as much as physics says.
            let accel = -(CGFloat(Physics.g) / length) * sin(s.angle) - 0.3 * s.speed - (ax / length) * cos(s.angle) + gust
            s.speed += accel * dt
            // The pointer brushing past knocks it along: at most up to the pointer's own speed, never beyond.
            let mouse = NSEvent.mouseLocation
            let local = CGPoint(x: mouse.x - screen.frame.minX, y: mouse.y - screen.frame.minY)
            if let last = lastPointer, time > last.time {
                let center = CGPoint(x: hook.x + sin(s.angle) * length, y: hook.y - cos(s.angle) * length)
                let near = hypot(local.x - center.x, local.y - center.y)
                if near < 26 {
                    let target = (local.x - last.p.x) / CGFloat(time - last.time) * cos(s.angle) / length // rad/s
                    if abs(target) > abs(s.speed) || (target > 0) != (s.speed > 0) {
                        s.speed += (target - s.speed) * 0.6 * (1 - near / 26)
                    }
                }
            }
            s.angle += s.speed * dt
            if abs(s.angle) > 1.3 { s.angle = s.angle > 0 ? 1.3 : -1.3; s.speed *= -0.3 } // bumps its limit and swings back
        }
        s.hook = hook; s.time = time
        swings[p.object.id] = s
        node.position = hook
        node.setAffineTransform(CGAffineTransform(rotationAngle: s.angle))
    }

    /// Call once a frame after `update` (the pointer's last position, for lamps it brushes past).
    func notePointer(time: CFTimeInterval) {
        let mouse = NSEvent.mouseLocation
        lastPointer = (CGPoint(x: mouse.x - screen.frame.minX, y: mouse.y - screen.frame.minY), time)
    }

    /// Builds the object's layers: the picture, plus a lit room behind a house's window and twinkling lights.
    private func resize(_ node: CALayer, _ p: WorldLayout.Placed) {
        node.sublayers?.forEach { $0.removeFromSuperlayer() }
        let size = p.frame.size
        node.bounds = CGRect(origin: .zero, size: size)
        let scale = screen.backingScaleFactor
        if WorldArt.isHouse(p.object.kind), let tl = p.art.anchors["window_tl"], let br = p.art.anchors["window_br"] {
            let room = CAGradientLayer() // warm lamp-lit room seen through the window pane
            room.colors = [CGColor(srgbRed: 1, green: 0.86, blue: 0.5, alpha: 1), CGColor(srgbRed: 0.95, green: 0.55, blue: 0.25, alpha: 1)]
            room.frame = CGRect(x: tl.x * size.width, y: br.y * size.height, width: (br.x - tl.x) * size.width, height: (tl.y - br.y) * size.height)
            room.name = "room"
            node.addSublayer(room)
            let slot = CALayer(); slot.name = "windowSlot"; slot.frame = room.frame; slot.masksToBounds = true
            node.addSublayer(slot) // a character waving from the window is placed in here
        }
        if p.object.kind == Cannon.kind { Cannon.build(node, size: size, scale: scale); return }
        let picture = CALayer()
        picture.contentsScale = scale
        picture.frame = node.bounds
        if p.object.kind == WorldArt.snowplow { // vectors, drawn at exactly this size
            picture.contents = PlowArt.image(pixels: Int((size.height * scale).rounded()), outline: CrispArt.outline * scale)
        } else if WorldArt.isIsland(p.object.kind) || WorldArt.personStyle(p.object.kind) != nil {
            picture.contents = p.art.image // (an island's front is a separate picture over it: they must match)
        } else { // sharp at any size, with a thin outline
            CrispArt.apply(p.art.image, to: picture, size: size, scale: scale)
        }
        node.addSublayer(picture)
        if p.object.kind.hasPrefix("reindeer/reindeer_idle") { // the design's eight frames: it looks about, nods
            let frames = (0..<8).compactMap { SpriteLibrary.image("reindeer/reindeer_idle_\($0)")?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
            let anim = CAKeyframeAnimation(keyPath: "contents")
            anim.values = frames
            anim.calculationMode = .discrete
            anim.duration = 8 / 5.0
            anim.repeatCount = .infinity; anim.preferredFrameRateRange = .decor
            anim.timeOffset = Double(abs(p.object.id.hashValue % 8)) / 5
            picture.add(anim, forKey: "idle")
        }
        if p.object.kind.hasPrefix("newyear/balloon") { // tugs gently at its string
            picture.anchorPoint = CGPoint(x: 0.5, y: 0.02)
            picture.position = CGPoint(x: size.width / 2, y: size.height * 0.02)
            let sway = CABasicAnimation(keyPath: "transform.rotation")
            sway.fromValue = -0.06; sway.toValue = 0.06
            sway.duration = 2.2 + Double(abs(p.object.id.hashValue % 10)) / 10
            sway.autoreverses = true; sway.repeatCount = .infinity; sway.preferredFrameRateRange = .decor
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.add(sway, forKey: "sway")
        }
        if p.object.kind.hasPrefix("valentine/balloon") { // tugs gently at its string
            picture.anchorPoint = CGPoint(x: 0.5, y: 0.02)
            picture.position = CGPoint(x: size.width / 2, y: size.height * 0.02)
            let sway = CABasicAnimation(keyPath: "transform.rotation")
            sway.fromValue = -0.07; sway.toValue = 0.07
            sway.duration = 2.4 + Double(abs(p.object.id.hashValue % 10)) / 10
            sway.autoreverses = true; sway.repeatCount = .infinity; sway.preferredFrameRateRange = .decor
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.add(sway, forKey: "sway")
        }
        if p.object.kind == "valentine/cupid" { // hovering on his wings
            let float = CABasicAnimation(keyPath: "transform.translation.y")
            float.fromValue = -2; float.toValue = 3; float.duration = 1.1; float.autoreverses = true; float.repeatCount = .infinity; float.preferredFrameRateRange = .decor
            float.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.add(float, forKey: "float")
        }
        if p.object.kind == "rain/lamp" || p.object.kind == "valentine/lantern" || p.object.kind == "halloween/lantern"
            || p.object.kind.hasPrefix("halloween/pumpkin") { // the lamp's warm light (a candle in a pumpkin)
            let glow = CAGradientLayer()
            glow.type = .radial
            let d = size.width * 4.2
            let low = p.object.kind.hasPrefix("halloween/")
            glow.frame = CGRect(x: size.width / 2 - d / 2, y: size.height * (low ? 0.45 : 0.84) - d / 2, width: d, height: d)
            glow.colors = [CGColor(srgbRed: 1, green: 0.85, blue: 0.5, alpha: 0.6), CGColor(srgbRed: 1, green: 0.72, blue: 0.3, alpha: 0.18),
                           CGColor(srgbRed: 1, green: 0.7, blue: 0.3, alpha: 0)]
            glow.locations = [0, 0.35, 1]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5); glow.endPoint = CGPoint(x: 1, y: 1)
            glow.name = "glow"
            node.insertSublayer(glow, below: picture)
        }
        if p.object.kind == "stpatrick/pot" { // the gold glints
            for k in 0..<3 {
                let glint = CALayer()
                let d = size.width * 0.12
                glint.bounds = CGRect(x: 0, y: 0, width: d, height: d); glint.cornerRadius = d / 2
                glint.position = CGPoint(x: size.width * (0.3 + 0.2 * CGFloat(k)), y: size.height * (0.82 + 0.05 * CGFloat(k % 2)))
                glint.backgroundColor = CGColor(srgbRed: 1, green: 0.98, blue: 0.8, alpha: 1)
                glint.shadowColor = CGColor(srgbRed: 1, green: 0.9, blue: 0.4, alpha: 1); glint.shadowOpacity = 1; glint.shadowRadius = d; glint.shadowOffset = .zero
                let blink = CABasicAnimation(keyPath: "opacity"); blink.fromValue = 0; blink.toValue = 1
                blink.duration = 0.6 + Double(k) * 0.23; blink.autoreverses = true; blink.repeatCount = .infinity; blink.preferredFrameRateRange = .decor; blink.timeOffset = Double(k) * 0.4
                glint.add(blink, forKey: "blink")
                node.addSublayer(glint)
            }
        }
        if p.object.kind == "summer/palm" || p.object.kind == "summer/parasol" { // swaying in the sea breeze
            picture.anchorPoint = CGPoint(x: 0.5, y: 0.02)
            picture.position = CGPoint(x: size.width / 2, y: size.height * 0.02)
            let sway = CABasicAnimation(keyPath: "transform.rotation")
            sway.fromValue = -0.035; sway.toValue = 0.035; sway.duration = 2.6 + Double(abs(p.object.id.hashValue % 10)) / 10
            sway.autoreverses = true; sway.repeatCount = .infinity; sway.preferredFrameRateRange = .decor; sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.add(sway, forKey: "sway")
        }
        if p.object.kind == "stpatrick/clover" || p.object.kind == "stpatrick/hat" { // swaying in the breeze
            picture.anchorPoint = CGPoint(x: 0.5, y: 0.02)
            picture.position = CGPoint(x: size.width / 2, y: size.height * 0.02)
            let sway = CABasicAnimation(keyPath: "transform.rotation")
            sway.fromValue = -0.05; sway.toValue = 0.05; sway.duration = 1.8 + Double(abs(p.object.id.hashValue % 10)) / 10
            sway.autoreverses = true; sway.repeatCount = .infinity; sway.preferredFrameRateRange = .decor; sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.add(sway, forKey: "sway")
        }
        if p.object.kind == "stpatrick/leprechaun" { // jigging on the spot: hop, kick, hop
            let frames = ["stpatrick/leprechaun_stand", "stpatrick/leprechaun_jig"].compactMap {
                SpriteLibrary.image($0)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            if frames.count == 2 {
                let anim = CAKeyframeAnimation(keyPath: "contents")
                anim.values = frames; anim.calculationMode = .discrete; anim.duration = 0.5; anim.repeatCount = .infinity; anim.preferredFrameRateRange = .decor
                picture.add(anim, forKey: "jig")
                let hop = CAKeyframeAnimation(keyPath: "transform.translation.y")
                hop.values = [0, 4, 0]; hop.duration = 0.25; hop.repeatCount = .infinity; hop.preferredFrameRateRange = .decor
                picture.add(hop, forKey: "hop")
            }
        }
        if p.object.kind == "halloween/ghost" || p.object.kind == "halloween/witch" { // hovering
            let float = CABasicAnimation(keyPath: "transform.translation.y")
            float.fromValue = -2; float.toValue = 4; float.duration = 1.6; float.autoreverses = true; float.repeatCount = .infinity; float.preferredFrameRateRange = .decor
            float.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.add(float, forKey: "float")
            picture.opacity = p.object.kind == "halloween/ghost" ? 0.9 : 1
        }
        if p.object.kind == "rain/zeus" || p.object.kind == "rain/poseidon" { // riding his cloud / his wave
            let float = CABasicAnimation(keyPath: "transform.translation.y")
            float.fromValue = -1.5; float.toValue = 2
            float.duration = 1.8 + Double(abs(p.object.id.hashValue % 10)) / 20
            float.autoreverses = true; float.repeatCount = .infinity; float.preferredFrameRateRange = .decor
            float.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.add(float, forKey: "float")
        }
        if p.object.kind == "newyear/disco_ball" { // glints flashing on the mirrors
            for k in 0..<4 {
                let glint = CALayer()
                let d = size.width * 0.16
                glint.bounds = CGRect(x: 0, y: 0, width: d, height: d)
                glint.position = CGPoint(x: size.width * (0.3 + 0.13 * CGFloat(k)), y: size.height * (0.55 + 0.08 * CGFloat(k % 2)))
                glint.cornerRadius = d / 2
                glint.backgroundColor = CGColor(gray: 1, alpha: 0.9)
                glint.shadowColor = CGColor(gray: 1, alpha: 1); glint.shadowOpacity = 1; glint.shadowRadius = d; glint.shadowOffset = .zero
                let blink = CABasicAnimation(keyPath: "opacity")
                blink.fromValue = 0; blink.toValue = 1
                blink.duration = 0.5 + Double(k) * 0.17; blink.autoreverses = true; blink.repeatCount = .infinity; blink.preferredFrameRateRange = .decor
                blink.timeOffset = Double(k) * 0.3
                glint.add(blink, forKey: "blink")
                node.addSublayer(glint)
            }
        }
        if WorldArt.isHouse(p.object.kind) { addDoor(to: node, image: p.art.image, size: size) }
        for (i, light) in p.art.lights.enumerated() {
            let glow = CALayer()
            let d = (WorldArt.isHouse(p.object.kind) ? max(3, size.height * 0.03) : max(8, size.height * 0.07)) * 2.6 // (a house's bulbs are small)
            glow.frame = CGRect(x: light.at.x * size.width - d / 2, y: light.at.y * size.height - d / 2, width: d, height: d)
            glow.contents = Self.glowImage(light.color) // a drawn glow: a live shadow per bulb kept the window server busy
            let twinkle = CABasicAnimation(keyPath: "opacity") // runs in the window server: no CPU
            twinkle.fromValue = 1; twinkle.toValue = 0.25
            twinkle.duration = 0.7 + Double(i % 4) * 0.23; twinkle.autoreverses = true; twinkle.repeatCount = .infinity; twinkle.preferredFrameRateRange = .decor
            twinkle.timeOffset = Double(i) * 0.37
            glow.add(twinkle, forKey: "twinkle")
            node.addSublayer(glow)
        }
    }

    /// A bulb's glow ("R", "G", "B", or warm yellow): a bright middle fading out, drawn once per colour.
    private static var glows: [String: CGImage] = [:]
    private static func glowImage(_ color: String) -> CGImage {
        if let ready = glows[color] { return ready }
        let rgb: (CGFloat, CGFloat, CGFloat) = ["R": (1, 0.35, 0.3), "G": (0.4, 1, 0.5), "B": (0.45, 0.65, 1)][color] ?? (1, 0.85, 0.4)
        let n = 64
        let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let stops: [(CGFloat, CGFloat)] = [(0, 0.85), (0.2, 0.6), (0.45, 0.22), (1, 0)]
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  colors: stops.map { CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: $0.1) } as CFArray,
                                  locations: stops.map(\.0))!
        let c = CGPoint(x: CGFloat(n) / 2, y: CGFloat(n) / 2)
        ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(n) / 2, options: [])
        let image = ctx.makeImage()!
        glows[color] = image
        return image
    }

    /// The occlusion group for something standing on `surface` at `x`: hidden by exactly the windows that hide the
    /// surface (the back for the floor and islands, a window's own group for its top edge, the Dock's group).
    func host(for surface: SurfaceID?, x: CGFloat) -> CALayer? {
        switch surface {
        case .dock?: return dock
        case .window(let id)?:
            // A desktop widget is behind every window, like the back group (things placed on it are drawn there
            // too); a window group would stay hidden, as widgets aren't in the windows it's masked against.
            if WindowTracker.shared.windows.contains(where: { $0.id == id && $0.isWidget }) { return back }
            return groupLayer(.window(id))
        case .island?: return back
        case .floor?: return nil // the bottom edge of the screen is in front of every window, like the Dock
        case nil: return nil
        }
    }

    /// The occlusion group a placed object is drawn in.
    func host(ofObject id: UUID) -> CALayer? { nodes[id]?.superlayer }

    /// The layer a character can be put into to appear inside a house's window.
    func windowSlot(of house: UUID) -> CALayer? { nodes[house]?.sublayers?.first { $0.name == "windowSlot" } }

    /// The layer a character is put into while going through a house's door: the door frame clips it.
    func doorSlot(of house: UUID) -> CALayer? { nodes[house]?.sublayers?.first { $0.name == "doorSlot" } }

    // The cottage's door in its picture (pixels, y down): an arched door, hinged on the left.
    private static let door = (left: 172.0, right: 282.0, top: 455.0, bottom: 702.0, image: CGSize(width: 816, height: 767))

    /// The door as it really opens: a warm, dim room behind the doorway, and the door itself (cut from the
    /// picture) swinging inwards on its hinge in perspective. Hidden while it's shut, so the picture shows.
    private func addDoor(to node: CALayer, image: CGImage, size: CGSize) {
        let d = Self.door
        let sx = size.width / d.image.width, sy = size.height / d.image.height
        let frame = CGRect(x: d.left * sx, y: (d.image.height - d.bottom) * sy, width: (d.right - d.left) * sx,
                           height: (d.bottom - d.top) * sy)
        func arch() -> CAShapeLayer {
            let inner = frame.insetBy(dx: frame.width * 0.04, dy: 0)
            let r = inner.width / 2
            let path = CGMutablePath()
            path.move(to: CGPoint(x: inner.minX, y: inner.minY))
            path.addLine(to: CGPoint(x: inner.minX, y: inner.maxY - r))
            path.addArc(center: CGPoint(x: inner.midX, y: inner.maxY - r), radius: r, startAngle: .pi, endAngle: 0, clockwise: true)
            path.addLine(to: CGPoint(x: inner.maxX, y: inner.minY))
            path.closeSubpath()
            let m = CAShapeLayer(); m.path = path; m.frame = node.bounds
            return m
        }
        let doorway = CALayer()
        doorway.name = "doorway"; doorway.frame = node.bounds; doorway.mask = arch(); doorway.isHidden = true
        let room = CAGradientLayer()
        room.frame = frame
        room.colors = [CGColor(srgbRed: 0.58, green: 0.34, blue: 0.16, alpha: 1), CGColor(srgbRed: 0.22, green: 0.12, blue: 0.08, alpha: 1)]
        room.startPoint = CGPoint(x: 0.5, y: 0); room.endPoint = CGPoint(x: 0.5, y: 1)
        doorway.addSublayer(room)
        let panel = CALayer()
        panel.name = "panel"
        panel.contents = image // the door's part of the picture (unit rect, measured from the bottom like the layer)
        panel.contentsRect = CGRect(x: d.left / d.image.width, y: (d.image.height - d.bottom) / d.image.height,
                                    width: (d.right - d.left) / d.image.width, height: (d.bottom - d.top) / d.image.height)
        panel.contentsGravity = .resize
        panel.bounds = CGRect(origin: .zero, size: frame.size)
        panel.anchorPoint = CGPoint(x: 0, y: 0.5)
        panel.position = CGPoint(x: frame.minX, y: frame.midY)
        let shade = CALayer()
        shade.frame = panel.bounds
        shade.backgroundColor = CGColor(srgbRed: 0.12, green: 0.06, blue: 0.04, alpha: 1)
        shade.opacity = 0
        panel.addSublayer(shade)
        doorway.addSublayer(panel)
        node.addSublayer(doorway)
        let slot = CALayer() // someone stepping through, in front of the room, clipped by the frame
        slot.name = "doorSlot"; slot.frame = node.bounds; slot.mask = arch()
        node.addSublayer(slot)
    }

    /// Something used up (a rocket fired, a firecracker gone off): gone for a moment, then a fresh one stands there.
    func vanish(_ id: UUID, for seconds: Double) {
        guard let node = nodes[id] else { return }
        let anim = CAKeyframeAnimation(keyPath: "opacity")
        anim.values = [0, 0, 1]; anim.keyTimes = [0, 0.85, 1]; anim.duration = seconds
        node.add(anim, forKey: "vanish")
    }

    /// A candle in a pumpkin (or a lamp) put out, or lit again. Returns whether it's lit now.
    @discardableResult
    func toggleGlow(_ id: UUID) -> Bool {
        guard let glow = nodes[id]?.sublayers?.first(where: { $0.name == "glow" }) else { return false }
        let lit = glow.isHidden
        glow.isHidden = !lit
        return lit
    }

    /// How a clicked thing moves.
    enum Jiggle { case hop, squash, spin, rock, wiggle, flicker, rise, bounce, scuttle }

    /// A placed thing answering a click: it hops, squashes, spins, rocks… (on top of where it stands).
    func jiggle(_ id: UUID, _ style: Jiggle) {
        guard let node = nodes[id], let picture = node.sublayers?.last(where: { $0.contents != nil }) ?? node.sublayers?.last else { return }
        let h = node.bounds.height
        // scale about the feet: the picture's anchor is its middle
        func feet(_ sx: CGFloat, _ sy: CGFloat, dy: CGFloat = 0, angle: CGFloat = 0) -> NSValue {
            var t = CATransform3DMakeTranslation(0, -h / 2 * (1 - sy) + dy, 0)
            t = CATransform3DRotate(t, angle, 0, 0, 1)
            t = CATransform3DScale(t, sx, sy, 1)
            return NSValue(caTransform3D: t)
        }
        let anim = CAKeyframeAnimation(keyPath: "transform")
        switch style {
        case .hop:
            anim.values = [feet(1, 1), feet(1.12, 0.84), feet(0.94, 1.08, dy: h * 0.35), feet(0.98, 1.03, dy: h * 0.42),
                           feet(1.1, 0.88), feet(1, 1)]
            anim.keyTimes = [0, 0.15, 0.4, 0.55, 0.85, 1]
            anim.duration = 0.6
        case .squash:
            anim.values = [feet(1, 1), feet(1.18, 0.78), feet(0.92, 1.1), feet(1.04, 0.96), feet(1, 1)]
            anim.keyTimes = [0, 0.25, 0.55, 0.8, 1]
            anim.duration = 0.45
        case .spin:
            anim.values = (0...12).map { k in feet(1, 1, angle: sin(CGFloat(k) / 12 * .pi * 4) * 0.35 * (1 - CGFloat(k) / 12)) }
            anim.duration = 1.1
        case .rock:
            anim.values = (0...10).map { k in feet(1, 1, angle: sin(CGFloat(k) / 10 * .pi * 3) * 0.22 * (1 - CGFloat(k) / 10)) }
            anim.duration = 1.4
        case .wiggle:
            anim.values = (0...8).map { k in feet(1 + 0.04 * sin(CGFloat(k) * 2.4), 1, angle: (k % 2 == 0 ? 1 : -1) * 0.07 * (1 - CGFloat(k) / 8)) }
            anim.duration = 0.5
        case .flicker:
            let flick = CAKeyframeAnimation(keyPath: "opacity")
            flick.values = [1, 0.2, 1, 0.1, 0.9, 0.3, 1]
            flick.duration = 0.8
            node.sublayers?.first(where: { $0.name == "glow" })?.add(flick, forKey: "flicker")
            return
        case .bounce: // kicked: up high spinning, down, a smaller bounce, a little one
            anim.values = [feet(1, 1), feet(1, 1, dy: h * 2.6, angle: 3), feet(1.1, 0.85, angle: 6), feet(1, 1, dy: h * 1.1, angle: 8),
                           feet(1.05, 0.92, angle: 9.4), feet(1, 1, dy: h * 0.35, angle: 10.4), feet(1, 1, angle: 4 * .pi)]
            anim.keyTimes = [0, 0.28, 0.5, 0.66, 0.8, 0.9, 1]
            anim.duration = 1.6
        case .scuttle: // sideways and back, claws up
            anim.values = [feet(1, 1), feet(1, 1, dy: 0, angle: 0.08), feet(1, 1, angle: -0.08), feet(1, 1, angle: 0.08), feet(1, 1)]
            let slide = CAKeyframeAnimation(keyPath: "position.x")
            let x = picture.position.x
            slide.values = [x, x + h * 1.4, x + h * 2, x + h * 0.6, x]; slide.duration = 1.4
            picture.add(slide, forKey: "slide")
            anim.duration = 1.4
        case .rise: // up, a flourish, and back down
            anim.values = [feet(1, 1), feet(1, 1, dy: h * 0.25), feet(1.05, 1.05, dy: h * 0.28, angle: -0.08), feet(1.05, 1.05, dy: h * 0.28, angle: 0.08),
                           feet(1, 1, dy: h * 0.2), feet(1, 1)]
            anim.keyTimes = [0, 0.25, 0.45, 0.65, 0.85, 1]
            anim.duration = 1.4
        }
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        picture.add(anim, forKey: "jiggle")
    }

    /// Opens each house's door as far as given (0 shut … 1 wide); doors not listed are shut.
    func setDoors(_ open: [UUID: Float]) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (id, node) in nodes where WorldArt.isHouse(node.name ?? "") {
            guard let doorway = node.sublayers?.first(where: { $0.name == "doorway" }),
                  let panel = doorway.sublayers?.first(where: { $0.name == "panel" }) else { continue }
            var amount = CGFloat(open[id] ?? 0)
            #if DEBUG // dev aid: `--door-open 0.5` holds every door half open
            if let i = CommandLine.arguments.firstIndex(of: "--door-open"), i + 1 < CommandLine.arguments.count,
               let v = Double(CommandLine.arguments[i + 1]) { amount = v }
            #endif
            doorway.isHidden = amount < 0.01
            guard amount >= 0.01 else { continue }
            // Swings in on the hinge: seen edge-on it narrows, and it darkens as it turns away from the light.
            let angle = amount * 1.35
            panel.setAffineTransform(CGAffineTransform(scaleX: max(cos(angle), 0.04), y: 1))
            panel.sublayers?.first?.opacity = Float(sin(angle) * 0.55)
        }
        CATransaction.commit()
    }
}

/// Every frame the scene is laid out again, but a layer is only touched when something about it really changed:
/// setting a property, even to the value it has, sends the layer to the window server, which then draws the whole
/// window again (60 times a second, for a scene where nothing moved).
extension CALayer {
    func setPosition(_ p: CGPoint) { if position != p { position = p } }
    func setZ(_ z: CGFloat) { if zPosition != z { zPosition = z } }
    func setHidden(_ h: Bool) { if isHidden != h { isHidden = h } }
    func setOpacity(_ o: Float) { if opacity != o { opacity = o } }
    func setAffine(_ t: CGAffineTransform) { if affineTransform() != t { setAffineTransform(t) } }
}

extension CAFrameRateRange {
    /// For decorations that loop for ever (twinkling bulbs, swaying palms): 24 frames a second is plenty, and the
    /// window server then redraws their windows that often — not at the display's 60 or 120.
    static let decor = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24)
}
