# Events

Things that happen to the player's band on its journey, as cards in `data/events/*.json`
(`road.json`, `camp.json`, `towns.json`, `battles.json`). The engine is
`src/sim/events/campaign_events.gd`; the screen is `src/ui/event_panel.gd`. The game pauses
while an event is open. `--event=ID` opens one from the command line.

## When events come up

| trigger | when | chance |
|---|---|---|
| `day` | at midnight | 30% a night |
| `arrive` | on reaching a settlement | 40% |
| `won` / `lost` | after a battle the player fought | 50% |
| `chain` | only when another event leads to it | — |

Among the cards for a trigger whose conditions hold, one is drawn by `weight`. A card does not
come up again for `cooldown_days` (default 20); `"once": true` makes it come up only once.
Chained events that are due come first.

## A card

```json
{"id": "tracks", "trigger": "day", "weight": 3, "cooldown_days": 15,
 "if": {"in": "wild", "men_at_least": 5},
 "title": "Fresh tracks", "text": "...",
 "choices": [
  {"text": "Follow them", "roll": {"skill": "tracking", "attr": "intelligence", "dc": 11},
   "success": {"text": "...", "next": "bandit_camp"},
   "failure": {"text": "...", "effects": {"slow_days": 1}}},
  {"text": "Keep to the road", "outcome": {"text": "Not your business."}}]}
```

A choice has:
- `if`: conditions; if they fail the choice is not shown.
- `needs`: conditions; if they fail the choice is shown greyed out.
- `cost`: `gold`, `gold_per_man`, `slaves`, `prisoners`, paid when chosen (greyed out if you can't).
- either `outcome`, or `roll` with `success` and `failure`. A roll is d20 + the best hero's
  skill + attribute/4 against `dc`; 20 always succeeds, 1 always fails.

An outcome has `text`, `effects`, `flag` / `unflag` (one or a list), `next` (an event id) with
optional `next_in_days` (0 = at once), and `fight`.

## Conditions

`morale_below`, `morale_above`, `gold_at_least`, `food_days_below`, `men_at_least`,
`men_below`, `type_at_least` (`{"archer": 5}`), `mounted_at_least`, `wounded_at_least`,
`prisoners_at_least`, `prisoners_per_man_at_least`, `slaves_at_least`, `captive_room_at_least`,
`skill_at_least` (`{"tracking": 2}`, best hero), `heroes_at_least` (companions),
`renown_at_least`, `prestige_at_least`, `trustworthiness_at_least`, `trustworthiness_below` (with the local
people), `pay_below`, `in` (`wild`, `settlement`, `village`, `town`, `castle`),
`flag`, `not_flag`, `trait` and `not_trait` (the player's traits: an id or a list), `items_at_least` (`{"horse/1": 1}`).

## Effects

Numbers can be `[min, max]` for a random amount.
`gold`, `morale`, `food` (`{"grain": 4}`), `recruits` (`{"template": "peasants", "n": [2, 5]}`,
of the local people), `lose_men`, `wound` (a number, or `{"share": 0.2}`), `heal`, `prisoners`
(+ or −), `slaves` (+ or −; within captive room), `items` (`{"polearm/spear/1/0": 2}`), `xp`,
`renown`, `prestige` and `trustworthiness` (a number for the local people, or `{culture: number}`),
`relation` (`{"companions": n}`), `slow_days`. See docs/reputation.md.

## Fights

`"fight": {"name": "Outlaws", "template": "militia", "n": [8, 13], "gold": [60, 160],
"culture": "torc", "on_win": "bandit_hoard", "on_loss": "..."}` raises an enemy band beside
you and opens the battle screen. After the battle and its loot, `on_win` / `on_loss` comes up.

## Flags

Flags are remembered for the whole game: `"flag": "robbed_merchant"` in one outcome, then
`"if": {"flag": "robbed_merchant"}` on a later card.
