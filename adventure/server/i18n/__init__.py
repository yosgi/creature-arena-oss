"""Text for players in the language of each seat.

Stories write their text as before, in Chinese (or English, inside say). lines.py keeps the
template of a sentence with values, catalog.py translates what a seat is about to receive, and
po.py reads and writes the catalogue files in adventure/i18n. The guide for translators and
writers is docs/translating.md.
"""
from i18n.lines import Line, Name, listing, say, segments, spoken

__all__ = ['Line', 'Name', 'listing', 'say', 'segments', 'spoken']
