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
  either.
- Under an owning law a lord starts with 1-4 owned partners of the other gender instead of a
  spouse; he breeds each with a 70% chance. Among equals: a spouse, with a 70% chance.
- Each year a woman of 16-45 may have a child (30%) by her husband, by her owner if he breeds
  her, or by one of the men she owns and breeds.
- Heirs: the eldest child of the favoured gender, else the eldest child; among equals the
  eldest child of either gender. Then a brother or sister, then the spouse.

The settlement info shows each clan's law; the character sheet shows gender, gender opinion,
religion and the gender part of prestige.
