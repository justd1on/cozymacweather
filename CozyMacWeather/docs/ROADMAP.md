# Úkolníček — interaktivní vánoční svět na ploše

Cíl: plocha je živý svět, ve kterém normálně pracuješ v oknech a kolem tebe žijí postavičky a objekty.
Commit až na konci (pak web na prodej).

## Hotovo
- [x] **Sníh padá i na otevřená okna** — vánoční motiv kreslí počasí nad okny (vrstva „In Front“) a sníh se drží na jejich horních hranách.
- [x] **Domy z Blenderu** — dům s komínem, dveřmi a oknem; Blender vyrenderuje sprite ve stylu postaviček a vypočítá přesné body (komín, dveře, okno, střecha).
- [x] **Létající vánoční ostrov z Blenderu** — houpe se ve vzduchu, světýlka blikají, dá se přidat v Theme Studiu; jeho horní plocha je povrch pro dům, postavičky i sníh.
- [x] **Objekty ve světě** — dům, stromy, lucerny, ostrov… položené na okno, Dock, widget, zem nebo ostrov; drží se svého povrchu (jedou s oknem) a schovají se za okna, která jsou před nimi.
- [x] **Theme Studio = plocha** — úpravy přímo na ploše: dole paleta (stavby, příroda, ozdoby, postavičky, ostrovy, nastavení), položit / posunout / smazat / zvětšit kolečkem, zvýraznění povrchů, Uložit (⌘S / ⌃S).
- [x] **Santa létá jen na domy** — přistane saněmi na hřebeni střechy, dojde ke komínu, skočí do něj (saze + sníh), za chvíli vyleze, nasedne a odletí (opraveno zaseknutí při odletu). Shození ze střechy = odemčení.
- [x] **Postavička vejde do domu a zamává z okna** — chodí ke dveřím domů na svém povrchu, uvnitř mává z rozsvíceného okna, pak zase vyjde.
- [x] **Postavičky v paletě** (kategorie People) — muž a žena se dají položit kamkoli, i na ostrov, a žijí tam.

## Dál
- [ ] Vyzkoušet v reálném provozu: sníh na ostrově, postavičky na oknech, chování při přesouvání oken.
- [ ] Odemčený Santa jako položka v paletě (teď se přesouvá tažením myší).
- [ ] Lampy zavěšené na složkách na ploše.
- [ ] Další postavičky a činnosti (stavění sněhuláka, koulovaná, …).
- [ ] Tapety ve stylu referenčního obrázku (zasněžená ulice v noci).
- [ ] Web s prodejem (Unlimited $1 → $5/měsíc).

## Testovací přepínače (jen debug build)
`-theme christmas -changesWallpaper NO` (nemění tapetu), `--demo-world` (ukázkový svět jen v paměti),
`--no-occlusion` (vidět věci schované za okny), `--visit-houses` (postavičky chodí do domů pořád),
`--capture-characters <png> <s> [--knock-at <s>]`, `--capture-editor <dir> <s> [--palette People]`.
