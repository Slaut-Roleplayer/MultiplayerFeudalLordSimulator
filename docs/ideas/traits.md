# Character traits: ideas (not implemented)

A starting list to argue over before anything is coded. Like CK2: every character has a
handful of traits, physical and moral. Physical ones also describe the character and drive
a generated portrait.

## How traits could work (one data file, `data/characters/traits.json`)

Each trait: `id`, `name`, `kind` (physical / moral / acquired / education), `opposite`
(brave ↔ craven: never both), and what it does, all optional:
- attributes and skills (`"strength": 2`, `"leadership": 1`);
- prestige and honor with each culture (`{"ulus": 5}`: peoples value different things);
- opinion of others who share it or have its opposite (CK2's "same trait +, opposite −");
- the chance to pass to children (`inherit`: congenital traits), and from which parent;
- battle morale, party size, wages, disaster or illness chances;
- weights for AI choices: who contests a succession, who goes to war, ransacks or
  exterminates, keeps promises, breeds owned people;
- tags that events and quests can check (`"if": {"trait": "cruel"}`) and outcomes can
  give or take (`"effects": {"trait": "+scarred"}`);
- `look`: what it changes in the portrait.

A character: 2-4 moral traits, 0-3 physical, plus whatever life gives him.

## Physical

Body, by layers (each one a slot, at most one trait per slot):
- **Build**: frail, lean, (average), stocky, brawny, giant. Strength, health, carry, look.
- **Height**: short, (average), tall. Dwarf and giant as rare congenital extremes.
- **Face**: comely, (plain), homely, ugly; beautiful as a rare congenital. Prestige with
  some peoples, opinion, the price of a slave, the chance an owner breeds.
- **Health**: robust, sickly; lame, one-eyed, deaf, harelipped, hunchbacked, clubfooted.
- **Marks** (acquired): scarred (a battle, prestige with warlike peoples), maimed
  (hand, arm, leg), branded (a slave's mark), tattooed (by culture), pox-marked
  (after an epidemic), one-eared (a punishment).
- **Age**: grey, wrinkled, toothless come with years; nothing to pick.
- **Congenital** (inherited with a chance from either parent): strong, weak, beautiful,
  ugly, tall, short, giant, dwarf, clubfooted, harelipped, fertile, barren. Owners who
  breed for traits become possible.
- **Colouring** (cosmetic, by culture with some spread): skin, hair, eyes. Only for the
  portrait.

## Moral

Pairs of opposites, CK2-style; most people get two to four, some none of a pair:
- brave / craven: battle morale, rolls, contesting a succession.
- cruel / kind: what a victor does to a place (exterminate, enslave vs spare), how owned
  people and prisoners fare, fear and opinion.
- honest / deceitful: honor gained and lost, persuasion rolls, keeping promises in events.
- generous / greedy: pay, sharing loot (the hoard event), ransoms, ransacking.
- wrathful / patient: brawls, duels, rash orders in battle.
- proud / humble: prestige, insults, refusing to yield.
- ambitious / content: going to war, contesting, plotting.
- diligent / slothful: skills grow faster or slower, settlement prosperity.
- lustful / chaste: owned partners, breeding, scandals.
- just / arbitrary: honor with the people they rule, unrest.
- trusting / paranoid: plots against them, guards.
- zealous / cynical: for when religion arrives.
- gluttonous / temperate: food eaten, drinking events.

## Acquired (by deeds and events)

kinslayer, oathbreaker, slaver, liberator, butcher (of a settlement), conqueror, beloved
(of a people), berserker, survivor (of a plague), drunkard, deserter, outlaw (the
robbed-merchant chain already sets an "outlaw" flag), wounded / maimed (from battle wounds).

## Education and calling

One each, from youth: warrior, hunter, trader, steward, schemer, healer, priest, wanderer.
They lean skills and give a title ("Brann the Trader").

## With what we already have

- **Gender laws**: traits seen differently by law (a "comely" woman's price and the
  chance she is bred under supra-misogynistic law; a "brawny" owned man among amazonians);
  a character's gender opinion could weigh how cruel or kind he is to the owned.
- **Succession**: might already uses level, Leadership and Strength; brave, ambitious,
  craven and content would push contesting up or down.
- **Events**: choices shown or greyed out by trait ("Talk them down" for the honest),
  outcomes that give traits (a fever leaves "pox-marked"; hanging the ringleader, "cruel").
- **Reputation**: per-culture weights on traits make prestige differ across peoples.
- **Births**: congenital traits from the parents; the birth-rate nudge toward demand
  already exists.

## The portrait

Built from layers chosen by traits and culture: base head and body by build and height,
skin/hair/eyes by culture colouring, face by looks, then marks (scars, missing eye,
brand, tattoos), age, then clothes (the clothes item already exists) and a hint of rank.
Drawn as simple flat shapes in the map's style so it can be generated, not hand-painted
per character; a CC0 layered portrait set could be used instead if one fits the iron age.

## Questions for you

1. How many traits per character, and should most people have few (CK2) or many?
2. Do moral traits change during life (cruel by deeds) or are they mostly fixed?
3. Should the player pick traits at the start, roll them, or both?
4. Portrait: flat generated shapes, a CC0 layered set, or text only for now?
5. Which peoples value what (warlike, pious, mercantile...), to weight prestige?
