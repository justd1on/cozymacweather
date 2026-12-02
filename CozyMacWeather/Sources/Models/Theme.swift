import SwiftUI

/// A look the user picks in Theme Studio. Rain is free; everything else is part of CozyMacWeather Unlimited.
/// Listed in this order (never numbered). A theme without weather yet is still being made and shows as
/// "Coming Soon"; the last slots are placeholders for themes still to be dreamt up.
/// Which set of wallpapers the themes put up: the cartoon ones (everyone) or the painted ones (Unlimited).
enum WallpaperStyle: String, CaseIterable {
    case animated = "Animated", theme = "Theme"
}

enum Theme: String, CaseIterable, Identifiable {
    case rain, christmas, newYear, easter, valentine, halloween, thanksgiving, stPatrick, summer
    case soon1, soon2, soon3

    var id: Self { self }
    var number: Int { Self.allCases.firstIndex(of: self)! + 1 }
    var isFree: Bool { self == .rain }
    var isAvailable: Bool { weather != nil }

    /// The theme has its own world: people and things to place in Theme Studio, music and the full-screen
    /// backdrop.
    var hasWorld: Bool { isAvailable }

    /// Music played while the theme is on (Resources/Sounds, public-domain tunes).
    var playlist: [String] {
        switch self {
        case .christmas: ["carol_jingle_bells", "carol_we_wish_you", "carol_deck_the_halls", "carol_silent_night", "carol_joy_to_the_world"]
        case .newYear: ["newyear_auld_lang_syne_party", "newyear_blue_danube_party", "newyear_auld_lang_syne", "newyear_blue_danube"]
        case .rain: ["rain_gymnopedie", "rain_rainy_window"]
        case .easter: ["easter_spring", "easter_morning"]
        case .valentine: ["valentine_canon", "valentine_fur_elise"]
        case .halloween: ["halloween_mountain_king", "halloween_toccata"]
        case .thanksgiving: ["thanksgiving_over_the_river", "thanksgiving_we_gather"]
        case .stPatrick: ["stpatrick_washerwoman", "stpatrick_londonderry"]
        case .summer: ["summer_seaside", "summer_afternoon"]
        default: []
        }
    }

    /// The full-screen backdrop: icons tiled over a base colour (sRGB) — shown round a window that fills the screen.
    var backdrop: (icons: [String], base: (CGFloat, CGFloat, CGFloat))? {
        switch self {
        case .christmas: (["xmas/candy_cane", "xmas/gift_green", "xmas/tree_decorated", "xmas/gift_red", "xmas/candy_cane", "xmas/gift_blue"], (0.70, 0.07, 0.11))
        case .newYear: (["newyear/glasses", "newyear/rocket", "newyear/balloon_gold", "newyear/champagne", "newyear/star", "newyear/balloon_silver"], (0.07, 0.06, 0.13))
        case .rain: (["rain/umbrella", "rain/duck", "rain/wellies", "rain/frog", "rain/boat", "rain/umbrella_stand"], (0.17, 0.25, 0.36))
        case .easter: (["easter/egg_1", "easter/chick", "easter/egg_2", "easter/bunny", "easter/egg_3", "easter/tulips"], (0.56, 0.78, 0.66))
        case .summer: (["summer/ball", "summer/icecream", "summer/palm", "summer/crab", "summer/castle", "summer/parasol"], (0.2, 0.66, 0.86))
        case .stPatrick: (["stpatrick/clover", "stpatrick/pot", "stpatrick/hat", "stpatrick/horseshoe", "stpatrick/harp", "stpatrick/leprechaun"], (0.16, 0.5, 0.26))
        case .thanksgiving: (["thanksgiving/pumpkins", "thanksgiving/apples", "thanksgiving/leafpile", "thanksgiving/tree", "thanksgiving/cornucopia", "thanksgiving/hay"], (0.55, 0.3, 0.14))
        case .halloween: (["halloween/pumpkin", "halloween/ghost", "halloween/bat_up", "halloween/cat", "halloween/pumpkin_cute", "halloween/candy"], (0.24, 0.13, 0.34))
        case .valentine: (["valentine/heart", "valentine/roses", "valentine/letter", "valentine/teddy", "valentine/chocolates", "valentine/balloon_pink"], (0.86, 0.42, 0.52))
        default: nil
        }
    }

    /// The particle effect behind the theme; nil while the theme is still being designed.
    var weather: WeatherMode? {
        switch self {
        case .rain: .rain
        case .christmas: .snow
        case .newYear: .clear // nothing falls: the party has fireworks instead
        case .easter: .clear // nothing falls: grass grows instead
        case .valentine: .clear // nothing falls: hearts float up from the couples
        case .halloween: .clear // nothing falls: bats flit about instead
        case .thanksgiving: .leaves // autumn leaves drifting down (they don't pile up: that's Christmas's snow)
        case .summer: .clear // nothing falls: seagulls glide by instead
        case .stPatrick: .shamrocks // a few clovers (and a coin now and then) drifting down, never piling up
        default: nil
        }
    }

    var title: String {
        switch self {
        case .rain: "Rain"
        case .christmas: "Christmas"
        case .newYear: "New Year's Eve"
        case .easter: "Easter"
        case .valentine: "Valentine's Day"
        case .halloween: "Halloween"
        case .thanksgiving: "Thanksgiving"
        case .stPatrick: "St. Patrick's Day"
        case .summer: "Summer"
        default: "Coming Soon"
        }
    }

    var tagline: String {
        switch self {
        case .rain: "A cosy shower with thunderstorms, wet windows, rusting widgets, umbrellas — and Zeus and Poseidon dropping by."
        case .christmas: "Snow that piles up on your windows and Dock, desktop toys, a festive frame — and Santa."
        case .newYear: "Confetti on your windows, fireworks at midnight, champagne to pop and balloons to burst."
        case .summer: "Seagulls gliding over, a beach ball to kick about, palms swaying, sandcastles and ice cream."
        case .stPatrick: "Shamrocks drifting down, a rainbow across the sky and a leprechaun jigging along your Dock — catch him for his gold."
        case .thanksgiving: "Autumn leaves drifting gently down, a harvest of pumpkins, apples and hay, and cosy farmhouses."
        case .halloween: "Bats you can scare, a ghost drifting through your windows, the witch across the moon, cobwebs and glowing pumpkins."
        case .valentine: "Cupid's arrows, couples strolling hand in hand with hearts above them, roses, chocolates and love letters."
        case .easter: "Grass and flowers sprouting on your windows, the Easter Bunny hiding eggs to hunt, and chicks hatching."
        default: "We're still dreaming this one up."
        }
    }

    var symbol: String {
        switch self {
        case .rain: "cloud.rain.fill"
        case .christmas: "snowflake"
        case .newYear: "party.popper.fill"
        case .easter: "hare.fill"
        case .valentine: "heart.fill"
        case .halloween: "moon.stars.fill"
        case .thanksgiving: "leaf.fill"
        case .stPatrick: "sparkles"
        case .summer: "sun.max.fill"
        default: "questionmark"
        }
    }

    /// Bundled wallpaper (Resources/Wallpapers, 16:9) set on every display when the theme is chosen: the cartoon
    /// ("Animated") one, or the painted ("Theme") one. Rain has only its cartoon.
    func wallpaper(_ style: WallpaperStyle) -> String? {
        switch self {
        case .soon1, .soon2, .soon3: return nil
        default: return style == .theme && self != .rain ? "theme/\(rawValue).jpg" : "animated/\(rawValue).jpg"
        }
    }

    /// Where the moon is in the wallpaper (fractions: x of its width, y from the top and radius of its height):
    /// Santa's sleigh flies across it.
    func moon(_ style: WallpaperStyle) -> (x: CGFloat, y: CGFloat, radius: CGFloat)? {
        switch (self, style) {
        case (.christmas, .animated): (0.794, 0.1667, 0.0756)
        case (.christmas, .theme): (0.5956, 0.1366, 0.0264)
        case (.halloween, .animated): (0.7375, 0.2333, 0.133)
        case (.halloween, .theme): (0.633, 0.093, 0.044)
        default: nil
        }
    }

    /// Falling particles drawn over previews of this theme.
    var effectScene: ThemeArt.Scene? {
        switch self {
        case .rain: .rainfall
        case .christmas: .snowfall
        default: nil
        }
    }

    /// Things the user can place on the desktop in Theme Studio.
    var decorationItems: [DecorationItem] {
        switch self {
        case .christmas: [
            DecorationItem(sprite: "npcs_props/tree_0", title: "Pine", height: 90),
            DecorationItem(sprite: "npcs_props/tree_1", title: "Snowy Pine", height: 90),
            DecorationItem(sprite: "npcs_props/cabin_small", title: "Cottage", height: 110),
            DecorationItem(sprite: "npcs_props/cabin_large", title: "Cabin", height: 100),
            DecorationItem(sprite: "npcs_props/snowman_pot", title: "Snowman", height: 80),
            DecorationItem(sprite: "npcs_props/snowman_beanie", title: "Snowman", height: 80),
            DecorationItem(sprite: "npcs_props/lantern_ground", title: "Lantern", height: 36),
            DecorationItem(sprite: "santa/gift_sack", title: "Gift Sack", height: 44),
            DecorationItem(sprite: "npcs_props/drift_l", title: "Snowdrift", height: 44),
        ]
        default: []
        }
    }

    var scene: ThemeArt.Scene {
        switch self {
        case .rain: .rain
        case .christmas: .cabin
        case .newYear: .party
        case .easter: .eggHunt
        case .valentine: .cupid
        case .halloween: .haunted
        case .thanksgiving: .harvest
        case .stPatrick: .rainbow
        case .summer: .beach
        default: .mystery(number)
        }
    }

    /// Icon tint, top to bottom.
    var colors: [Color] {
        switch self {
        case .rain: [Color(red: 0.36, green: 0.52, blue: 0.72), Color(red: 0.20, green: 0.30, blue: 0.46)]
        case .christmas: [Color(red: 0.86, green: 0.22, blue: 0.24), Color(red: 0.12, green: 0.45, blue: 0.30)]
        case .newYear: [Color(red: 0.98, green: 0.78, blue: 0.30), Color(red: 0.20, green: 0.14, blue: 0.38)]
        case .easter: [Color(red: 0.98, green: 0.72, blue: 0.82), Color(red: 0.45, green: 0.75, blue: 0.55)]
        case .valentine: [Color(red: 0.98, green: 0.55, blue: 0.68), Color(red: 0.62, green: 0.12, blue: 0.24)]
        case .halloween: [Color(red: 0.98, green: 0.55, blue: 0.18), Color(red: 0.28, green: 0.14, blue: 0.42)]
        case .thanksgiving: [Color(red: 0.96, green: 0.66, blue: 0.24), Color(red: 0.62, green: 0.26, blue: 0.12)]
        case .stPatrick: [Color(red: 0.45, green: 0.82, blue: 0.4), Color(red: 0.1, green: 0.42, blue: 0.2)]
        case .summer: [Color(red: 1, green: 0.82, blue: 0.3), Color(red: 0.16, green: 0.6, blue: 0.82)]
        default: ThemeArt.mysteryColors(number)
        }
    }
}
