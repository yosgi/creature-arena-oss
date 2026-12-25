"""How long an hour of the game lasts. Kept apart, without imports, so that maps can use it as well as
activities/life.py; web/world/day.js has the same number for the page.
"""
HOUR = 60  # real seconds: a day is 24 minutes, ten of them until it gets dark on the first one
