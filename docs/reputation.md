# Reputation

Kept on every character (`Hero`), read and changed through `src/sim/characters/reputation.gd`;
numbers in `data/characters/reputation.json`. All run from −100 to 100. Shown at the bottom
of the character sheet.

- **Prestige**, per culture: what your name is worth to that people (`Hero.prestige`, earned
  in events) + your clothes. Slaves at your arms (slave companions) and the honor guard are
  for later.
- **Trustworthiness**, per culture (`Hero.trustworthiness`): how far that people knows you keep your word: promises paid, contracts done, debts settled, no robbing those who dealt with you in good faith. It is not how good a man you are: a mercenary doing mercenary work is trustworthy if he does what he was paid for.
- **Relations**, per character (`Hero.relations`): character id → number. Every character
  (player, companions, caravan masters, captains, and later chiefs, kings and their
  families) is a `Hero`, so any of them can be in it. `WorldSim.character(id)` finds one.

## Clothes

`clothes/0..3`: homespun, good wool, dyed linen, rich robes; worn in the character's
`clothes` slot (character sheet: "Wear ..."). Prestige 0 / 3 / 8 / 15. Sold by the clothier,
in settlements that make or keep cloth; priced from the local cloth price. The player starts
in homespun.

## What changes them

Events only, for now (docs/events.md): effects `prestige` and `trustworthiness` (a number for the
local people, or `{culture: number}`), `relation` (`{"companions": n}`); conditions
`prestige_at_least`, `trustworthiness_at_least`, `trustworthiness_below` (with the local people).
