# Changelog

## Unreleased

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
