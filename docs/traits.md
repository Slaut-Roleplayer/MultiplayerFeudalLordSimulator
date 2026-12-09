# Traits

Rules in `data/characters/traits.json`; code in `src/sim/characters/traits.gd`.

Every character has traits, physical and moral, like CK2: none to many, about 3.5 on
average (a Poisson draw), each physical with a 45% chance or moral otherwise, picked by
weight. Never two of a group (build, height, looks, health, fertility) or both of an
opposite pair.

## What traits do

- **Fertility**: × the chance of a child (both parents': barren is ×0, fertile ×1.6...).
- **Health**: × the chance of dying in a year (robust ×0.6, sickly ×1.8, giant ×1.5...).
- **Beauty**: added up (beautiful +4, comely +2, ugly −3, hunchbacked −3...).
- **Events** check them: conditions `"trait"` and `"not_trait"` (one id or a list) on the
  player (docs/events.md). Traits don't reach into events; events look at traits.
- **Relationships**: when two characters' relationship is weighed, each trait they share
  counts +5 and each opposite pair −10 (`Traits.opinion`). For now this weighs which free
  partner a lord takes from another house, together with her beauty.

Moral traits change during a life only through events, and no event does that yet.

## The traits

- Physical: frail, lean, stocky, brawny, giant, dwarf (build); short, tall (height);
  beautiful, comely, homely, ugly (looks); robust, sickly (health); fertile, barren
  (fertility); lame, one-eyed, harelipped, hunchbacked.
- Moral, in opposite pairs: brave/craven, cruel/kind, honest/deceitful, generous/greedy,
  wrathful/patient, proud/humble, ambitious/content, diligent/slothful, lustful/chaste,
  just/arbitrary, trusting/paranoid, gluttonous/temperate.

The character sheet shows them, with beauty, fertility and health. The player's are rolled
for now.

## Later

A portrait built from the physical traits.
