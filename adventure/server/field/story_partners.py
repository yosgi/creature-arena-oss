"""Partners of the story who come along: a boss or legend that was befriended, Lapras, Gengar.

They travel with the team, so each trainer has them in their own book, bonded, and sees their own
card. `seen['caught:'+key]` tells that this trainer has it, which makes a second gift impossible.
"""
from battle.encounter import member
from creatures.field_data import ROOT
from field.release import RETIRED, bond_spots
from stories.registry import PARTNERS
from world.places import SPOTS

CARD = 'card:'  # in `seen`: this partner joined, and its trainer has not been shown the card yet
CARD_TIME = 8  # seconds a card stays in the view


class StoryPartners:
    """Mixed into Field."""

    def init_story_partners(self):
        self.card_at = [0, 0]  # no card before this time: a scene is still showing the partner
        self.cards_due = [True, True]  # whether `seen` may hold a card to show

    def story_mon(self, i, key):
        """The partner as it joins this trainer, at the level it had in its story."""
        own = PARTNERS.get(key)
        if own:
            return dict(member(own[0], own[1], own[2]), bond=key)
        s = SPOTS.get(key) or RETIRED[key]
        level = self.spot_level(i, s)
        if s.get('join_capped'):
            level = min(level, self.level_cap(i))
        return dict(member(ROOT[s['form']], level, s.get('wild', s['z'])), form=s['form'], bond=key)

    def join_team(self, i, key, source='gift', wait=0):
        """A partner agrees to come along with trainer i, and so with the friend. False when it
        travels with both already. wait: seconds until the scene has shown it.
        """
        joined = [seat for seat in self.team(i) if self.give_partner(seat, key, source, wait)]
        self.tick_cards()
        return bool(joined)

    def give_partner(self, i, key, source='gift', wait=0):
        if self.story_claimed(i, key):
            return False
        self.seen[i]['caught:'+key] = True
        self.seen[i][CARD+key] = source
        self.add_mon(i, self.story_mon(i, key), source=source, rare=True, card=False)
        self.card_at[i] = max(self.card_at[i], self.now+wait)
        self.cards_due[i] = True
        self.want_save = True
        return True

    def settle_partners(self):
        """Older saves gave a partner of the story to one trainer only: the other gets it too."""
        for key, (kind, _) in bond_spots().items():
            # Elites come back every week and belong to those who fought them.
            if kind != 'elite' and any(self.story_claimed(i, key) for i in (0, 1)):
                for i in (0, 1):
                    self.give_partner(i, key)

    def tick_cards(self):
        """Show the cards one after another, each once its trainer is here and has free eyes."""
        for i in range(2):
            gain = self.gains[i]
            if (not self.cards_due[i] or self.now < self.card_at[i] or self.offline[i]
                or self.fights[i] or self.results[i] or gain and self.now-gain[1] < CARD_TIME):
                continue
            key = next((k for k in self.seen[i] if k.startswith(CARD)), None)
            if not key:
                self.cards_due[i] = False
                continue
            source = self.seen[i].pop(key)
            n = next((n for n, m in enumerate(self.books[i]) if m.get('bond') == key[len(CARD):]),
                     None)
            if n is not None:
                self.show_gain(i, n, source, True)
                self.changes[i] += 1
                self.want_save = True
