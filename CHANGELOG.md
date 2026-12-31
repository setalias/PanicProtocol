# Changelog

## Unreleased

### Changed
- Settings: the open page's icon in the menu is as bright as its name.
- Settings: the menu lists pages only. The sections of the open page are no longer repeated under its name.

## 0.9.8

### Changed
- The settings menu has a new layout, with page icons and each section in a box.
- Paladin: the seal swap button follows your real echo stacks, so it no longer comes up early after a miss.

### Fixed
- The new enemy alert shows the enemy's class icon again. It showed the same icon for every class.

## 0.9.7

### Added
- Paladin: when your target starts a cast, Hammer of Justice glows. Repentance is in the row too and takes over on humanoids.
- Paladin: Exorcism, Turn Undead and Repentance are dim on targets they do not work on. Exorcism joins the glow order on Undead and Demons.
- Paladin: a Purify popup while a poison or a disease is on you. Click cleanses you.
- Paladin: Blessing of Freedom in the row, click casts it on yourself. Blessing of Protection joins the rescue buttons.
- Paladin: the effect your Judgement left on the target shows at the end of the row with about how long it has.
- Paladin: seal swapping with Unsealed Wrath. At 3 echo stacks a glowing swap icon comes up beside your seal, and once the stacks are spent it turns into your main seal for the swap back. Left click swaps out, right click swaps back. The missing-seal reminder offers Seal of Command while you swap, not the last seal cast.
- Paladin: alone with another aura on, your solo aura is offered (Retribution Aura until you choose one alone).

### Changed
- Paladin: the strikes row has a fixed order that you set by dragging the tiles under Settings, Strikes, Order (right click hides one). It starts as the order of your keys and no longer moves on its own, and the seal tile keeps its place whichever seal is up.
- Paladin: tiles you cannot use look different by reason. On cooldown keeps its colour and shows its number, not enough mana is blue, a spell that does not work on your target is nearly invisible, and Judgement with no seal up is faded.
- Paladin: the Consecration cue stays quiet when casting it would leave too little mana for your seal and a Judgement.

### Fixed
- Paladin: Test and Unlock show the strikes row with your racial and trinkets in their real places, as in a fight.

## 0.9.6

### Added
- Blackmaw Hold, as a healer: Tremor Totem is one of your four from the door on, because the trash there fears too. On bosses that do not fear, Strength of Earth takes its place, and the Unbound Spirit asks for Fire Resistance Totem.
- The Shaper's Terrace, as a healer: Tremor Totem from the door on, and on each boss the resistance or cleansing totem that answers it (Frost Resistance on Snowtalon, Poison Cleansing on Venomridge and Vitrix, and so on).
- The bosses and notable monsters of both dungeons are in the monster list.

### Fixed
- Menu rows no longer flicker under the mouse.

## 0.9.5

### Added
- Paladin: a popup for the sleeping bag's experience buff, between fights. It comes up with a countdown when the buff has 5 minutes left, and glows once the buff is gone. Click it to use the bag, right click to dismiss. Settings > Sleeping bag.

## 0.9.4

### Added
- Food buff popup: it now also comes up between fights when Well Fed has 1 minute left, with a countdown on it. Click it to eat.

### Fixed
- Paladin blessing popup: it offers the last blessing you put on yourself. Blessing someone else no longer changes it, and another Paladin's blessing on you no longer counts as yours.

## 0.9.3

### Added
- Fight recorder: your last fights are kept as short timelines, so you can look back at what happened. The last 10 with enemy players and the last 4 others: your casts, hits on you and your target, when you lost control, and what was up or ready. It stays on your computer, in the addon's saved settings. `/panic fights` shows it, `/panic fights off` stops it, `/panic fights clear` empties it.

## 0.9.2

### Added
- Paladin: every seal is supported, Seal of Command included, and any other seal you learn. New setting to pin the seal the popup and the strikes row offer: Settings > Seal > Which seal. Auto keeps using the one you cast last.
- Paladin: with 3 or more enemies in the fight, Consecration glows first in the strikes row when it is ready. Settings > Strikes > Consecration on 3 or more.
- Paladin strikes row: a tile you cannot cast right now is grey and dim, for example with too little mana, and Judgement while no seal is up. Such a tile never gets the glow.

### Fixed
- Paladin seal timer: the extra hits of Seal of Command and other seals no longer restart the timer. The seal tile and countdown showed time left on a seal that had already run out.
- Food buff popup: only real food is remembered as your food. A reagent you right-clicked just before eating could be taken for it. On a Paladin, food that gives Attack Power now counts as a good pick.

## 0.9.1

### Changed
- Paladin strikes row: your seal is in it, with the seconds it has left and a sweep. Dim when none is up, click to cast it. Settings > Strikes > Your seal.
- Paladin strikes row: the tiles are ordered by their keys, 1 on the left, then 2, 3 and up, then 0, - and =, then Shift keys.
- Paladin seal countdown: one number on the icon, not two.
- Paladin rescue: Lay on Hands and Divine Protection stay hidden until your health is low and they are ready, instead of sitting there faded for the whole fight. Click one to cast it on yourself.
- On a Paladin the new enemy alert also shows the class of an enemy player who targets you before a fight and of the one who starts it.

### Fixed
- The release notes list what changed for players again.

## 0.9.0

### Added
- PanicProtocol now works on a Paladin, with its own cues and its own settings pages. None of the Shaman pieces show there.
- Seal: gone while your seal is up. In a fight, or with an enemy targeted, and no seal up, the seal you used last pops up and glows. Click it or press your own key.
- Seal countdown: for the last 5 seconds of your seal its icon comes back and counts down, so you can recast before it drops. Settings > Seal.
- Aura and blessing: a click popup when you have no aura on, and one when you have no blessing of your own on you. Between fights, and in a fight too when one is gone, for example after a death.
- Strikes: Judgement, Holy Strike, Hammer of Justice, and Consecration and Exorcism once you learn them, in a row like the Shaman's HUD. It comes up in every fight and as soon as you target an enemy. Each tile shows its cooldown sweep, the seconds left under it and your key, turns grey while cooling, and can be clicked to cast. The one to press next glows.
- Rescue: Lay on Hands and Divine Protection sit beside the low health cue for the whole fight, faded, and turn bright when your health is low and they are ready. Click one to cast it on yourself.
- The low health and low mana cues work on a Paladin too, with the mana per second readout and the drink reminder.
- Every Paladin tile and popup has the game's tooltip on hover, also with click to cast off. The Paladin has its own tooltip switch: Settings > General > Tooltips on icons.
- Food buff on a Paladin: between fights, when Well Fed is gone, your food pops up and a click eats it. It shows when you play alone too. Until you have eaten one, it picks the best Well Fed food in your bags that your level may eat, Strength first, then Stamina.
- On a Paladin the strikes row also holds your racial and your on-use trinkets. A trinket that frees you glows while you are stunned or feared. The break free and new enemy alerts work there too.

### Changed
- The settings menu and windows have a new look, in the style of the game's own: metal frame, worn brown panels, red buttons, and your other addons from this family as tabs down the right side. Prefer the old look? Click Menu look at the bottom of any settings page. It changes all of them at once.

## 0.8.0

### Added
- When an enemy player targets you before a fight, the HUD comes up with the totems for their class, and the four totems button is loaded with them in order. It needs their nameplate up. Settings > HUD > Show when an enemy player targets you.
- New option: a circle on the minimap that shows how far Find Herbs reaches (about 178 yards), while Find Herbs is on. Off by default: Settings > Gathering > Show herb range.
- As Enhancement, the low mana cue now shows in a fight with an enemy player when your mana drops below 30%, while you can still pay for a heal. Settings > Low mana.
- As Enhancement in a battleground, the HUD shows one set of totems: Healing Stream, Strength of Earth, Windfury and Searing. Targeting an enemy player swaps one: Poison Cleansing for Rogues and Hunters, Tremor for Priests and Warlocks, Grounding for Mages, Earthbind for Warriors. Change the set in Settings > Matchups > Battlegrounds.

### Changed
- Against Priests, Tremor Totem is now first and Grounding second.

## 0.7.1

### Fixed
- The shield popup could show in a fight while your Water or Lightning Shield was up. It now keeps following your shield when the game rebuilds its Cooldown Manager icons mid-fight, no longer goes by the other shield's icon, and no longer calls the shield gone when the game only hides your buffs.

## 0.7.0

- New: in the open world, yards to each totem you dropped show under its time strip. The number turns orange as you near Totemic Call's reach and red past it. The reach is learned the first time the game says you are too far. Settings > HUD > Yards to your totems.
- When a spare totem is the one to put down, or the one you put down, the main totem of the same element greys out.
- The spare totems now show their time left (or cooldown) under them once you use one, like the main totems.
- As Restoration, between fights the low mana cue gets a soft gold glow when your mana is under 35%, as a reminder to drink. It goes quiet while you eat or drink. Settings > Low mana > Drink reminder below (0% turns it off).
- The four totems button can now be bound to a key in the game's Key Bindings, under PanicProtocol. The key shows on the button.
- The low health cue now shows a health symbol (a plus) instead of the Lesser Healing Wave icon.
- Fixed: as Restoration in a fight with an enemy player, targeting anything else (a friend, your own totem) put your group's totems back. Until the fight ends the totems now keep answering the enemy players in it.

## 0.6.1

- Changed: as Restoration, a resistance totem no longer stays first for the whole dungeon once its damage has hit your group (that cost Mana Spring and Windfury on melee pulls). It now stays first for 30 seconds after the last fire, frost or nature hits, then your group's totems come back.
- As Enhancement against monsters, when three or more are in the fight, Magma Totem takes Searing Totem's place.

## 0.6.0

- As Restoration the low mana cue now shows your mana percent below 99% (was 75%); the setting goes up to 99%.
- Settings > Totem positions: changing the spot, size, angle or spacing now brings the HUD up for a few seconds with every totem showing, spares too, so you can see what you are adjusting.
- As Restoration in a dungeon, once fire, frost or nature damage has hit your group (three hits within a few seconds), its resistance totem stays first for the rest of that dungeon instead of dropping back after 10 seconds.
- Fixed: the food popup showed while you were drinking water, and clicking it only got "A more powerful spell is already active" (a buff drink like Sunny Tea cannot go on while you drink). The popup now waits until your drink is done.
- New for Restoration in a group: a reload clears your focus, so your tank's class icon now pops up between fights; click it to focus your tank again (right click to dismiss). The totems keep following your tank's target either way. Settings > Tank focus.
- Fixed: as Restoration in a dungeon, the totems were the same on every pull (in Scholomance: Disease Cleansing and Nature Resistance over Mana Spring and Windfury). In a fight the game hides which monster it is, so only the dungeon's general lean was left, and it took two slots every time. A healer now keeps the group's totems and gets cleansing and resistance totems from what really lands on the group.
- As Restoration in a group, with no enemy targeted, the totems now answer the enemy your focus is targeting (set your tank as focus). The HUD also comes up as soon as your focus targets an enemy. After a /reload (which clears your focus) it keeps following the party member you last had as focus, or the party's tank. On by default; Settings > HUD > Follow your focus's target.

## 0.5.1

### Changed
- As Restoration the HUD has no header any more (no "Restoration" title, icon or plan line): the bars and totems move up.

### Fixed
- The other addons' icons at the foot of the settings menu no longer run past its edge when you have many of them: they wrap into rows, with the version on its own line.

## 0.5.0

- Right click the food or Ankh popup to dismiss it: the food popup stays quiet until you are fed again (or 30 minutes), the Ankh popup until you carry an Ankh again.
- Another Shaman in your party keeps a totem up? Shift + right click that totem on the HUD (or /panic skip grace of air) and PanicProtocol leaves it out of its suggestions until your group changes. Shift + right click it again to bring it back. In the totem picker flyouts a plain right click does the same and dims the totem. The four-totems button leaves it out too (in a fight, from the end of that fight).
- New lock beside the totem picker: click it to keep every totem flyout open, also in the middle of a fight, so any totem is one click away. Click it again to let them close.
- New Ankh popup: when Reincarnation needs an Ankh and you carry none, the Ankh pops up between fights so you can buy some before the next pull. Either spec. Settings > Ankh.

## 0.4.0

- As Restoration, poison or disease on you or your party puts Poison Cleansing or Disease Cleansing Totem first in the totem row and lights it up until it is down, whatever you have targeted. (Monsters that show up mid-fight, like Cave Creepers, were missed before.)
- As Restoration, fire, frost or nature damage hitting you or your party (three hits within a few seconds) puts the matching resistance totem first and lights it up while it is not down.
- Fixed: on characters that are not Shamans (a bank alt, say) the mana cue could show "0%". PanicProtocol now stays asleep on every other class: nothing shows, and /panic says it only runs on Shamans.
- As Restoration, Riptide leads the healer spell row, then Earth Shock, each with the time left on its cooldown under the icon.
- Fixed: the Find Herbs / Find Minerals popup could stay away while your tracking was off. It now also checks your spellbook and the tracking buff on you, not only the minimap's list.
- New for Restoration: a food popup. When Well Fed is gone, your food's icon pops up between fights; click it to eat the food you ate last. Only in a party or raid, and not in cities or inns, unless you turn those on (Settings > Food buff). It never takes a drink for your food. It also stays away while Divine Spirit or Prayer of Spirit is on you. When the game says a more powerful spell is already active, the popup steps aside for 30 seconds.
- Fixed: as Restoration, targeting a monster swapped your group's Windfury and Mana Spring for a soloing Enhancement's Searing Totem and Grace of Air. Now only the enemy's answer totems (Tremor, cleansing, Grounding, resistances, Earthbind) come first, and your group's totems fill the rest.
- Fixed: as Restoration with no Warrior or Rogue in the group, only Mana Spring showed (Tranquil Air is not learned by every Shaman). The caster group now gets Mana Spring, Strength of Earth and Tranquil Air, or Grace of Air when you don't have Tranquil Air.
- As Restoration, the totem row always suggests one totem for each element, fire included (Searing Totem), so no slot is left empty. What you drop is still up to you.
- As Restoration, Nature's Swiftness and then Mana Tide Totem light up when a big pull hits (six or more enemies with nameplates), while they are ready. No popup or sound, just the glow.
- As Restoration, the low mana cue shows your mana percent below 75% (it was 35%), in fights and between them, with or without the HUD up, so you know when to drink. Both are in Settings > Low mana.
- New for Restoration: mana per second to the right of the low mana cue, green while your mana goes up, red while it goes down, so you can see how you are managing. In fights, where the game hides your mana, it is worked out from your regen and the spells you cast. Settings > Low mana > Mana per second.

## 0.3.1

- Fixed: as a healer, the weapon buff popup showed but could not be clicked. It now casts your imbue like it does for Enhancement. As a healer it shows only out of combat, never mid-fight.
- As Restoration, the totems follow the enemy you target, like they do for Enhancement: Tremor against fears, Grounding against casters, cleansing totems against poison and disease, every enemy in the fight counted. Open elements get your group's totems. The threat icons show too. With no enemy targeted it is your group's totems as before.
- As Restoration, the shield popup shows the shield you had up last (it always asked for Water Shield).
- Fixed: Blizzard's buff icon for your shield (with its minutes and charges) could show up again after you recast the shield, although "Hide Blizzard's buff icons" is on. It now stays hidden.
- Blizzard's Cooldown Manager cooldown bars (Essential and Utility) are hidden too, along with its buff icons. As Restoration the game put a Riptide icon there on its own. /panic cdm or Settings > Shield brings them all back.
- The shield popup remembers your shield per spec: Water Shield as Restoration, Lightning Shield as Enhancement, until you pick another one in that spec.
- New plan text against Warriors: "Earthbind first | Frost Shock them | Heal in melee".
- Earthbind lights up again when you walk out of its range, so you drop a new one where the fight is.
- New "Break free" popup: when you are stunned or held in a fight and a trinket that frees you is ready, its icon shows big in the middle. Trinkets that do not free you (absorbs, bleed removers) no longer glow when you are stunned.
- New "New enemy" alert: when another enemy player joins your fight, their class icon shows with "+1" for a few seconds. A sound is optional. Both are in Settings > Fight alerts, where you can move, size and preview them.

## 0.3.0

### Changed
- New look for the settings window, the one TransmuteReminder has: night violet and gold, the banner at the top left with no box around it, and each page's title over its settings.
- The page list starts with PanicProtocol's own pages, with no heading over them.

## 0.2.3

- Fixed: if a fight started while PanicProtocol was unlocked for moving (by hand or through EllesmereUI's unlock mode), the bars stayed in move mode and you could not click them. A fight now locks everything first, like EllesmereUI does, so the bars are clickable right away.

## 0.2.2

- New icon: painted art (a lightning totem) replaces the lettered badge on the minimap button, in the AddOns list and in the settings menu.
- Fixed: the green and red totem range dots changed a second or two late when you walked in or out of a totem. In the open world they now follow your position at once.

## 0.2.1

- New icon: a dark round badge with the addon's initials in gold (BN, PYB, PP, TR). It is the minimap button, the AddOns list and compartment icon, and the button for each addon at the foot of the settings menu, so you can tell them apart without hovering.

## 0.2.0

- Restoration mode: PanicProtocol now knows whether you are Enhancement or Restoration and switches by itself when you swap talents. Pin a mode under Settings > General > Spec, or with /panic spec auto|enh|resto.
- As Restoration the HUD becomes a healer strip: the totems for your own party (Windfury, Strength of Earth and Mana Spring with a Warrior or Rogue in it, otherwise Mana Spring and Tranquil Air), then Nature's Swiftness and Mana Tide Totem with their cooldowns. The one glow in a fight is the next totem that is not down. Change the totems on the Matchups page ("Healing: melee group", "Healing: caster group").
- Low mana cue (Restoration): below 35% (your pick) Mana Tide Totem's icon pops up with your mana percent, left of the low health cue. Settings > Low mana, preview under Preview > Healer.
- Gathering popup: when Find Herbs (or Find Minerals) is off on your minimap, its icon pops up between fights. Click it to turn tracking back on. Never in a fight, on a flight path, while dead, or in dungeons and raids (your pick). Settings > Gathering.
- As Restoration the shield popup asks for Water Shield, and the Stormstrike cue, Lightning Bolt popup and weapon buff popup stay away.
- As Restoration, Unlock and /panic test show the healer strip and healer cues.

## 0.1.3

- New: when EllesmereUI's unlock mode opens, PanicProtocol's pieces unlock too and lock again when it closes (General page, on by default).
- Both on-use trinkets show on the HUD. Only the PvP trinket glows while you are stunned.
- Fixed: targeting, untargeting and targeting again quickly could leave the HUD invisible for a whole fight.
- The totem picker has its own tooltip setting (on by default), apart from the HUD's: Totem picker page.
- Totems that put no buff on you (Tremor, the cleansing totems) also get the green in range dot, from your distance to them. Totems that hit enemies (Searing, Magma, Earthbind, Stoneclaw) still get none.
- Totems with a cooldown of their own stay solid grey on their tile for the whole cooldown.
- Four totems button: no longer starts over when a fight starts, its face keeps its place, and its tooltip moves the gold line to the next totem as you drop them.

## 0.1.2

- The global cooldown sweep follows the game's own global cooldown (shorter for totems) instead of a fixed 1.5 seconds, and back to back casts each get their sweep.
- The game's own totem bar (Call of the Elements) is hidden while PanicProtocol is on. Turn it back on with "Hide the game's totem bar" on the Totem picker page.
- Totems with a cooldown of their own (Grounding, Earthbind, Stoneclaw) show it on their HUD tile: cooldown sweep, grey while not standing, and the seconds on the time bar. The HUD won't ask for a totem that is still cooling down.
- Four totems button: one movable button that drops the HUD's four totems in its recommended order, one per press, shown with the rest of the HUD, with the global cooldown sweep (/castsequence, starts over when you enter or leave combat or after 30 seconds without a press). In a fight it keeps the four it had when the fight started. Settings > Totem picker. Bind a key with a macro: /click PanicProtocolTotemSequence
- The Lightning Bolt popup counts down until Maelstrom Weapon runs out (30 seconds from your last new stack; in a fight a hit at 5 stacks that refreshes it can't be seen, so at 5 it may read short).
- The out of range popup counts down the seconds until Totemic Call (which pulls your totems to you) is ready.
- Tiles the fight doesn't ask for (spare totems, shocks you don't need, the racial while not ready) are invisible until needed, still in their spot and clickable. Faded while unlocked and in previews. "Hide tiles until needed" on the Matchup HUD page.
- Racial: your racial (Blood Fury, Berserking, War Stomp, Stoneform and the rest) sits after Totemic Call and lights up when you target an enemy player while it is ready. Click to use it. Matchup HUD page to turn off.

## 0.1.1

- Spare totems: every fight lays out all your totems from the start, small and clickable, in a group of their own you can move, angle, space and size (Totem positions page). Switch to an enemy that needs other totems (a rogue showing up mid-fight) and they light up there. "Spare totems in every fight" off keeps monster fights to your four.
- Jumped right after a fight with nobody targeted (a rogue opening on you): the HUD lays out every totem for that fight, so the rogue's totems light up once you target them instead of staying on the last fight's plan.
- Fixed: switching to a monster that wants another totem of the same element mid-fight (Grounding against a caster) no longer greys out that element's tile while its slot is empty.
- Shield popup shows the shield you had up last, and either click recasts it (no more left for Water, right for Lightning).
- Settings: the menu is grouped (PanicProtocol, HUD and totems, Cues), the Matchup HUD page is split into sections, and a search box finds any setting on any page.
- Settings: "Reset page" at the bottom of the window puts the settings on the open page back to their defaults. The button then reads "Undo" until you leave the page.
- The game's stun alert is left exactly as the game draws it unless you moved, resized or hid it.
- Translations reviewed: more natural German, French and Spanish, the game's own terms, shorter button labels.

## 0.1.0

- Totem picker: a small bar of its own with one button per element. Each casts the totem shown on it; hover (or right click) for that element's other totems, and your pick stays on the button. Stoneclaw and Earthbind are pinned for one press (pick up to three). Time left under each button, a cooldown sweep, and the time turns red when you walk out of the totem. Works in fights. Settings > Totem picker.
- Snap to grid: everything you drag lines up on an invisible grid (on by default, grid size in Settings > General).
- Now in German, French and Spanish: settings, HUD plans, threat icons, cues and chat replies follow your game language. Spell names come from the game itself.
- Low health cue: below 50% (your pick, 10 to 90) a Lesser Healing Wave icon pops up with your health percent, gold, turning red below 25%, no flashing; gone again once you heal past the line. Move it on its own with Unlock. Settings > Low health, preview under Preview > Low health.
- Knows what monsters do: about 3,000 classic monsters listed (fear, poison, disease, heals, buffs itself, runs when low, can't be interrupted or slowed, spell school, high resistances). Tremor, Poison or Disease Cleansing comes first in the four totems and glows before the pull; healers keep Earth Shock for their heal; Purge joins the bar against self-buffers; shocks of a school the monster resists swap like immunities. Elites get a resistance totem for the school they cast.
- Learns from your fights: a fear on you, three hits of one school, or two Earth Shocks that don't stop a cast update what the addon knows about that monster. /panic mob shows it, /panic mob clear forgets it.
- Dungeons: inside a dungeon the totems lean toward what its monsters often do (fire in Blackrock Depths, poison in Zul'Gurub and more).
- Threat icons: out of combat, up to three small icons at the HUD's top right say what your target does. Hover for what to do about it.
- Grounding Totem takes over the interrupt glow when Earth Shock is cooling down or the monster can't be interrupted.
- The game's big stun/fear alert can be moved and resized (drag "stun alert" while unlocked), or hidden. Settings > General.
- The Move buttons in settings now read Unlock (and Lock while unlocked).
- `/panic probe` is gone: it was a data probe for building the addon and no longer ships.
- Preview page in settings: see the HUD in 11 fight situations without a fight (player, group, monsters, Stormstrike landed, target casting, totems down, buffs missing, stunned and more). Also /panic test <situation>.
- Tidier HUD: against monsters only your four totems show; in player fights the spare totems and shocks are half size, two to a column. Upkeep slots and trinket sit right after Fire Nova. Long monster names give way to the plan.
- The Stormstrike cue sits left of the shield popup above your character, so there is one place to look, and no longer says "Shock now" while your shocks are cooling down.
- Immune monsters: a premade list of 156 classic monsters immune to Nature, Fire or Frost (elementals and more), so the right shock lights from the first pull. When a monster shrugs off a school (Magma Elementals and Nature), the HUD swaps Earth Shock for Frost Shock and skips the Lightning Bolt popup. Learned from the game where it says Immune (a side effect like a slow doesn't count, and a hit that lands takes it back), or mark it with /panic immune. Frost Shock is always on the bar against monsters.
- The HUD comes up whenever you target an enemy (not only players), out of combat too, so you can drop the right totems before you engage.
- Maelstrom Weapon: Lightning Bolt pops up above the shield popup and charges up with your stacks: small and grey at 3, bigger at 4, full size and glowing with its key at 5 (Stormstrike page).
- Totemic Call and its cooldown at the HUD's bottom right.
- The totems to drop sit in a group of their own: move it anywhere, lay it at any angle, set the spacing and size (Totem positions page).
- Blizzard's Cooldown Manager buff icons stay hidden (they could come back now and then, also in fights).
- Shield popup pops up above your character again, where you are looking, instead of in the HUD. "Keep it in the HUD" on the Shield page puts it back.
- Monster fights split into melee and caster monsters, each with its own totems and press order. Searing goes first against monsters; caster monsters get Grounding.
- Weapon buff popup reads the imbue with the classic call (the newer one misreported time left) and always shows the imbue's own icon.
- Magma Totem is the default fire totem against Rogues, Druids, Hunters and Warlocks (reveals stealth, hits pets). Searing stays against the rest and against monsters.
- Totem range warning: walk out of a totem you dropped and its tile greys and its time turns red. Totemic Call (which pulls your totems to you) resets it. A green dot on the strip means its buff is on you. The totem you walked out of also pops up right of the shield popup, in a fight or while the HUD is up for an enemy you target.
- Party range dots: a dot in each party member's class color above a totem while they stand in it (Matchup HUD page).
- The HUD comes up when you start casting an attack spell at an enemy out of combat (Matchup HUD page to turn off).
- Time strip under the HUD tiles: a totem's time standing, a spell's cooldown, the trinket's cooldown (Matchup HUD page to turn off).
- Global cooldown shows as a faint quick sweep on the tiles (Matchup HUD page to turn off).
- Weapon buff popup can remind you early, out of combat: 5 minutes before it runs out by default, 1 to 30 on the Weapon buff page.
- Fixed: a totem you have standing no longer greys out mid-fight when your next target calls for a different one.
- Fixed: the Totem positions settings page could throw an error when opened.

## 0.0.2

- Uploads to CurseForge.

## 0.0.1

First release. Enhancement Shaman.

- Matchup HUD under your character that follows your target's class: plan, health and mana, four ranked totems, shocks and Fire Nova, with cooldowns and keybinds.
- One glow in a fight: the next thing to press. Earth Shock jumps the queue while your target is casting.
- Totem advice covers every enemy player near you, and tiles keep fixed spots for the whole fight.
- Shield, weapon buff and trinket slots in the HUD. Every tile is click to cast.
- Matchups page: pick your own totems, press order and plan for each class.
- Settings window, minimap button, tooltips, per-piece sizes.
