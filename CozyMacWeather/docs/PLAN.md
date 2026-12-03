# Plán: postavičky jako z animáku + živá plocha

Zadání (zkráceně): lidé nesmí jen zmizet a objevit se, musí být vidět každý pohyb. Postavy muže a ženy mají
vypadat **přesně** jako v návrhu (`assets/raw/sheet_npcs_props.jpg`), jen s klouby, rozpohybované a s fyzikou.
Musí přesně stát na tom, na co je položím, nesmí létat a musí opravdu odhrabávat sníh. Sníh musí padat na okna
a widgety. Na složky na ploše jde pověsit lampy. Složky a soubory na ploše občas náhodně zamrznou (ledová textura).

Pracuju po jednom úkolu. Každý úkol má na konci **kontrolu**: snímky nebo měření, které ukážou, že to opravdu
funguje. Bez kontroly není hotovo.

---

## Část A — Postavičky

### A1. Díly postav vyřezané přímo z návrhu
Teď se postavy kreslí kódem, a proto návrhu neodpovídají. Nově se každý díl vyřízne z původního obrázku:
- **Díly:** hlava (s čepicí, bambulí a vlasy), trup (bunda a šála), konec šály, rameno, předloktí, palčák,
  stehno, lýtko, bota a lopata. Muž i žena.
- **Zdroj:** hlavně první snímek (postava stojí). Co v něm není vidět (ruka přes bundu, lopata přes nohu),
  vezmu z ostatních snímků, nebo to dokreslím ve stejném stylu: stejné barvy, tlustá tmavá linka, jednoduché stínování.
- **Průhlednost:** JPG má bílé pozadí, takže alfa kanál vznikne podle obrysové linky. Bílá uvnitř postavy
  (sníh na lopatě, oči) musí zůstat.
- **Klouby:** každý díl má bod otáčení (rameno, loket, zápěstí, kyčel, koleno, kotník, krk) a přesahy, aby v kloubu
  nebyla vidět mezera (díl o kousek přesahuje pod sousední, jako papírová loutka).
- **Výstup:** PNG díly v `Sprites/rig/` a `rig.json` (body otáčení, délky kostí, pořadí vrstev).
- **Kontrola:** stejná póza jako na snímku 1 návrhu, poskládaná z dílů a položená vedle originálu. Musí vypadat stejně.

### A2. Kostra a pózy podle návrhu
- Proporce převezmu z návrhu: velká hlava, krátké nohy, široká bunda. Upravím kostru (délky, výška kyčlí a ramen).
- Návrh má 4 klíčové pózy (stojí s lopatou, nabírá, nese sníh, hází) a ty se z loutky musí dát poskládat.
- Ruce na lopatě drží dvoukloubová IK, takže obě dlaně zůstanou na násadě.
- **Kontrola:** kontaktní arch, kde vedle každého snímku návrhu stojí jeho póza z loutky.

### A3. Animace (pohyb, žádné teleporty)
- **Chůze:** krok s váhou (tělo se při došlapu zhoupne, ruce kmitají, hlava se trochu zpožďuje). Nohy nekloužou:
  noha na zemi stojí, dokud se nezvedne.
- **Otočka:** 2–3 snímky natočení, ne okamžité překlopení.
- **Klid:** dýchání, mrkání, rozhlížení, opření o lopatu, zahřívání rukou dechem.
- **Odhrabávání:** nápřah, zapíchnutí lopaty do sněhu, zvednutí s nákladem (na lopatě je vidět sníh), otočka trupu
  a hod. Načasované podle návrhu.
- **Mávání, rozzlobení (pěst), pád, ležení ve sněhu, vstávání.**
- **Vstup do domu:** dojde ke dveřím a dveře se otevřou (dveře jsou samostatný díl domu z Blenderu, otáčí se v pantu).
  Vejde dovnitř, takže ho futra postupně zakryjí, a dveře se zavřou. Za chvíli se rozsvítí, objeví se v okně a mává.
  Pak zhasne, dveře se otevřou a vyjde ven.
- **Kontrola:** sekvence snímků po 0,1 s pro každou animaci, které ukážou plynulost.

### A4. Fyzika
- **Sekundární pohyb (pružiny):** bambule na čepici, konec šály (řetízek bodů), lopata v ruce. Reagují na chůzi,
  otočku, vítr a pád.
- **Hadrová panenka (ragdoll):** když postavu shodím nebo hodím myší, spadne skutečně. Klouby jsou body spojené
  vazbami s omezením úhlů (koleno se neohne dopředu), všechno padá gravitací a dopadne na povrch.
  Pak se postava sama zvedne do stoje.
- **Tažení myší:** postava visí za ruku nebo bundu a končetiny se houpou. Po puštění letí rychlostí myši.
- **Dopad:** dřep v kolenou (absorpce), obláček sněhu, při velkém pádu pád na zadek.
- **Kontrola:** snímky pádu, hodu a tažení. Žádný díl se neutrhne ani neprojde povrchem.

### A5. Přesné stání na povrchu (opravit „létání“)
- **Najít příčiny:**
  - Povrch ostrova v sněhové mapě je vodorovný, ale skutečný vršek ostrova je nakloněný.
  - Okraj povrchu se počítá jinak ve světě a jinak ve sněhové mapě (odsazení 6 vs 8 bodů).
  - Postava začne padat, když okno na chvíli zmizí (přepnutí plochy, mezera mezi dvěma polohami okna).
  - Výška ostrova se aktualizuje se zpožděním.
- **Jeden zdroj pravdy:** výška chodidla = profil povrchu v daném x (včetně sklonu) + výška sněhu.
  Svět i sníh berou povrchy ze stejného místa.
- Když okno pod postavou jen zakryje jiné okno, postava nepadá, jen se schová. Padá, až když okno zmizí nebo se rychle
  pohne. Když se okno pohne pomalu, postava jede s ním.
- **Kontrola:** postava položená na Dock, okno, widget, ostrov a zem. Měřím rozdíl mezi chodidlem a povrchem
  (< 1 bod) po dobu 30 s, i při houpání ostrova a posunu okna.

### A6. Opravdové odhrabávání sněhu
- Postava si vybírá místo, kde leží nejvíc sněhu, a jde tam.
- Lopata nabere viditelný kus závěje (v mapě sněhu vznikne důlek). Na lopatě je vidět náklad sněhu,
  hodí ho obloukem a sníh dopadne jako hromádka jinam (závěj tam naroste).
- Za postavou zůstává odhrabaná cestička. Když je čisto, postava odpočívá.
- Na zemi (spodní okraj obrazovky) musí být závěj vidět i tam, kde postavy pracují. Zkontrolovat, jestli se nekreslí
  pod Dockem nebo za okny.
- **Kontrola:** mapa sněhu před a po 60 s práce (číselně) + snímky s viditelnou cestičkou a hromádkou.

---

## Část B — Živá plocha

### B1. Sníh na oknech a widgetech (teď nefunguje)
- **Diagnostika ve skutečné aplikaci:**
  - Vidí sledovač oken všechna okna a widgety?
  - Je vánoční vrstva opravdu nad okny („In Front“)?
  - Vznikají povrchy v mapě sněhu? Dopadají na ně vločky?
  - Nemaže je tání? Nekreslí se, ale za oknem?
- **Oprava podle nálezu.** Widgety macOS (Sonoma+) patří procesu widgetů, takže ověřit, že se rozpoznají.
- Sníh se na horní hraně okna drží, při posunutí okna jede s ním, při rychlém zatřesení spadne.
- **Kontrola:** snímek obrazovky s otevřenými okny a widgetem, na jejichž hranách leží sníh.

### B2. Sledování ikon na ploše (složky a soubory)
- Pozice, velikost a název každé ikony na ploše přes Accessibility (Finder → plocha → položky).
  Aktualizace při přesunu ikony, přejmenování, přidání nebo smazání. Bez zátěže: dotazovat se jen při změně,
  ne každý snímek.
- Fallback bez oprávnění: ikony se nesledují, lampy a led se nezobrazí a v Theme Studiu bude vysvětlení.
- **Kontrola:** výpis ikon a jejich obdélníků porovnaný se snímkem plochy.

### B3. Lampy zavěšené na složkách
- Nový povrch „ikona“ v Theme Studiu: lampu přetáhnu na složku a pověsí se pod ni na provázek.
- **Fyzika kyvadla:** lampa se zhoupne, když se ikona posune nebo kolem projede kurzor, a vítr ji pohupuje.
  Plamínek bliká a svítí do okolí.
- Ukládá se podle názvu složky. Když složka zmizí, lampa se schová a vrátí se, až bude složka zpět.
- Sníh se usazuje na stříšce lampy.
- **Kontrola:** snímky lampy pod složkou, sekvence houpání.

### B4. Náhodné zamrzání složek a souborů
- **Ledová textura (Blender nebo procedurálně):** průsvitná namodralá krusta s mrazivými krystaly na okrajích,
  odlesk, praskliny a malé rampouchy na spodní hraně.
- **Zamrzání:** občas (náhodně, řádově jednou za několik minut) začne jedna ikona zamrzat. Mráz postupně
  dorůstá od okrajů ke středu (animace pár sekund).
- **Rozmrznutí:** klik na zamrzlou ikonu led nalomí (praskliny) a druhý ho rozbije, takže střepy odpadnou s fyzikou.
  Jinak led po čase sám odkape. Ikona přitom normálně funguje: kliky na ni procházejí, led je jen vizuální.
- Zapnutí/vypnutí a četnost v nastavení Theme Studia.
- **Kontrola:** snímky průběhu zamrzání, prasknutí a odtání.

---

## Pořadí práce
A1 → A2 → A3 → A4 → A5 → A6 → B1 → B2 → B3 → B4.
Po každém úkolu aktualizuju tento soubor (✔ + co se ověřilo). Výkon hlídám průběžně: plynulý chod
vedle VS Code, žádná práce na hlavním vlákně navíc.

## Stav
- [x] A1 Díly z návrhu — `scripts/make_rig.py` → `Sprites/rig/` (13 dílů × 2 postavy + `rig.json`). Ověřeno: klidová póza složená z dílů = návrh; ohnuté pózy bez mezer v kloubech.
- [x] A2 Kostra a pózy — `Puppet.swift` načítá rig, kostra z návrhu, pěsti kloužou po násadě (ruka nikdy neodpadne), dvě lopaty (rovná / pracovní 3/4). Ověřeno: arch póz vedle snímků návrhu.
- [x] A3 Animace — prolínání póz (nic neskočí), otočka přes profil, mrkání, dech v mrazu, rozhlížení / zahřívání rukou, chůze s lopatou na rameni vs. tlačení sněhem, vstávání přes klek, dveře se otevřou v pantu → vejde (rám ho zakryje) → mává z okna → vyjde. Ověřeno: sekvence snímků, arch póz vs. návrh.
- [x] A4 Fyzika — `Ragdoll.swift`: pád / hod / tažení za bundu je fyzika (tuhý trup, končetiny na lanech, IK ohne klouby), leží tak, jak dopadl, a vstane; lopata vypadne, dopadne a převrhne se; pružiny bambule a šály; měkký dopad do dřepu. Ověřeno: sekvence shození a zvednutí myší.
- [x] A5 Přesné stání — příčina „létání“: postavy se kreslily nad všemi okny, i když povrch pod nimi byl za oknem → teď se schovají se svým povrchem; maska zakrytí měla chybu (sudá/lichá) → sjednocení oken; šikmý vršek ostrova (17 bodů) má sklon i ve sněhové mapě; skrytý Dock. Ověřeno: měření 30 s, odchylka chodidel ≤ 0,2 bodu.
- [x] A6 Odhrabávání — každý má svůj úsek; jde k nejhlubší závěji, list lopaty při chůzi hrne sníh (je na něm vidět a roste), plná lopata → zvedne, otočí se a hodí balisticky za okraj úseku (hromady), stopy ve sněhu; Dock zakrývá zem pod sebou celou výškou a postavy se rodí na Docku. Ověřeno: měření — úsek na Docku za 40 s z 637 na 56 (−91 %), snímky cestičky a hromad.
- [x] B1 Sníh na oknech a widgetech — příčina: maximalizované okno má horní hranu těsně pod menu barem, chytilo všechen sníh a závěj rostla schovaná za menu barem; dolů nepropadlo nic. Teď: okna chytají jen vločky ve své rovině (vzdálenější polovinu), zbytek padá před nimi na Dock; okna pod menu barem mají sníh zavěšený přes horní rám. Ověřeno: snímky po 30 / 90 s, sníh na obou widgetech (`--only-widgets`).
- [x] B2 Ikony na ploše — `DesktopIcons.swift`: Finder → oblast „desktop“ → obrázky ikon (název, rámeček, složka/soubor podle AXURL — bez přístupu ke složce Plocha); dotaz 1×/s mimo hlavní vlákno, jen když je potřeba. Ověřeno: 18 ikon, souřadnice a typy sedí.
- [x] B3 Lampy na složkách — „Hanging Lantern“ v paletě; přichytí se k nejbližší složce (zvýraznění složek, bez složky se nepoloží); visí na provázku z rohu složky, kyvadlo (gravitace, tlumení, posun složky, vítr, kurzor), blikající teplé světlo, sníh na stříšce; složka zmizí → lampa se schová. Ověřeno: snímky lampy na složce, kyvy po postrčení a uklidnění.
- [x] B4 Zamrzání ikon — `Frost.swift`: občas (1–4 min, max 3 naráz) zamrzne soubor nebo složka; mráz roste od okrajů, krusta je průsvitná (ikona je vidět), kapradiny, odlesk, třpytky, rampouchy; klik = praskliny od místa kliknutí, druhý klik = střepy odletí; jinak za 3–6 min odkape. Ikona dál normálně funguje. Přepínač „Files & folders sometimes freeze“ v Theme Studiu. Ověřeno: snímky růstu, krusty, prasknutí a rozbití.

## Ladicí přepínače (jen debug build)
`--deep-snow` (zasype povrchy), `--surface-report` (měření chodidel a sněhu do stderr), `--capture-weather <png>`,
`--knock-person-at <s>`, `--lift-person-at <s>`, `--visit-houses`, `--snapshot-puppet <png>`, `--only-widgets`,
`--list-desktop-icons`, `--freeze-now`, `--hit-ice-at <s>`, `--nudge-lamps`, `--door-open <0…1>`, `--palette People`.
