// The nine themes, in the app's order. `shot` is a real capture of the theme on a desktop (scripts/make_promo_shots.sh).
export type Theme = { id: string; name: string; line: string; accent: string; sprite: string };

export const themes: Theme[] = [
  { id: "christmas", name: "Christmas", line: "Snow that piles up on your windows and Dock, people shovelling it, and Santa landing on your roof.", accent: "#e8484a", sprite: "santa-santa_ready" },
  { id: "newYear", name: "New Year's Eve", line: "A countdown in any time zone, fireworks you light yourself, and a show in the middle of your screen at midnight.", accent: "#f2c230", sprite: "newyear-rocket" },
  { id: "rain", name: "Rain", line: "Thunderstorms, wet windows, rusting widgets — and Zeus and Poseidon dropping by.", accent: "#6aa8e0", sprite: "rain-zeus" },
  { id: "easter", name: "Easter", line: "Grass and flowers growing on your windows, and the Easter Bunny hiding eggs for you to find.", accent: "#f59ac0", sprite: "easter-bunny" },
  { id: "valentine", name: "Valentine's Day", line: "Cupid's arrows — whoever he hits falls in love and walks off hand in hand.", accent: "#ff6f91", sprite: "valentine-cupid" },
  { id: "halloween", name: "Halloween", line: "Bats that scatter from your pointer, a ghost drifting through your windows, the witch across the moon.", accent: "#ff8a2a", sprite: "halloween-witch" },
  { id: "thanksgiving", name: "Thanksgiving", line: "Autumn leaves drifting down over a harvest of pumpkins, apples and hay.", accent: "#e08a3a", sprite: "halloween-pumpkin" },
  { id: "stPatrick", name: "St. Patrick's Day", line: "Shamrocks falling, a rainbow across the sky, and a leprechaun jigging along your Dock.", accent: "#4ec46a", sprite: "stpatrick-leprechaun_jig" },
  { id: "summer", name: "Summer", line: "Seagulls gliding over, a beach ball to kick about, palms swaying in the breeze.", accent: "#3ab8e8", sprite: "summer-ball" },
];
