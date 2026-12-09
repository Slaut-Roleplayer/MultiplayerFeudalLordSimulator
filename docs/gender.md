# Gender laws

Rules in `data/characters/gender.json`; code in `src/sim/characters/gender.gd`.

Every clan follows one of three laws (there are no kingdoms yet, so within one culture clans
differ):

- **Supra-misogynistic**: women are property. A man may own as many women as he likes, and
  breeds each of them or not as he likes. Being a woman ruins prestige.
- **Amazonian**: the reverse. A woman may own as many men as she likes.
- **Egalitarian**: one man, one woman, as equals.

In each culture 15-30% of clans are amazonian, 15-25% egalitarian, and the rest (45-70%)
supra-misogynistic, drawn at the start of the game (a culture with very few clans can fall
outside the ranges: the Reindeer Clans have one).

## Characters

Every character has a gender, a culture, a **gender opinion** (his clan's law 85% of the
time, otherwise one of the others) and a **religion** (to be decided: empty for now). The
player starts egalitarian.

## Prestige

Prestige with a culture has a gender part: −60 × the share of that culture's clans holding
your gender low (supra-misogynistic clans for women, amazonian clans for men). Among the
Ulus, for instance, a woman starts at about −31 and a man at about −17.

## Lords and their families

- A supra-misogynistic clan's lord is a man, an amazonian clan's lord a woman; among equals
  either. There are husbands and wives only in egalitarian clans.
- Under an owning law a lord starts owning 1-4 people of the other gender; he breeds each
  with a 70% chance. Among equals: a spouse, with a 70% chance.
- **Property from birth**: in an owning clan, a daughter belongs to her father (among
  amazonians, a son to his mother). People are inherited like lands: when an owner dies,
  what he owned is dealt round his heirs (docs/lords.md), and the dead father's daughters
  are his heir's. When a lord takes a partner from another house, her kin give her up.
- Owned people and spouses are characters: 60% of the time a free daughter, sister, son or
  brother from another lord's house of the same people, otherwise a slave (a character of no
  house). The map shows them by name ("owns Nessa (slave), Aife (daughter of Brann)").
- Owned partners travel with their owner, in his group: they eat, share the captives' room
  and lift morale like the band's slave women. Owned kin (daughters, sisters) stay at home.
- Births lean toward demand: each supra-misogynistic man without partners wants two women,
  each amazonian woman without partners two men, each unwed man or woman of an egalitarian
  clan one of the other; the chance of a girl is 50% + half of (women's share of that
  demand − 50%) (gender.json "birth_nudge"). Among the Ulus, about 57% girls at the start.
- Each year a woman of 16-45 may have a child (30%): by her husband among equals; by her
  owner, if he breeds her; or, if she owns men, by one of those she breeds.
- Succession: see docs/lords.md.

The settlement info shows each clan's law; the character sheet shows gender, gender opinion,
religion and the gender part of prestige.
