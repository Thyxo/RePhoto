#!/usr/bin/env python3
"""Kopierer kortbillederne (Bicycle Standard, 537x750 PNG med gennemsigtige hjørner) ind i appen med faste navne:
AS.png, 10H.png, KC.png … + back-red.png, back-blue.png. Forsiderne er ens i rød og blå; kun bagsiden er forskellig.

Brug: python3 scripts/import-cards.py <mappe med "Bicycle Standard Red" og "Bicycle Standard Blue">
"""
import os, shutil, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'ios', 'RePhoto', 'Resources', 'Cards')
SUITS = {'Spades': 'S', 'Hearts': 'H', 'Clubs': 'C', 'Diamonds': 'D'}
RANKS = {1: 'A', 11: 'J', 12: 'Q', 13: 'K'}


def find(base, deck):
    for dirpath, _, files in os.walk(base):
        if os.path.basename(dirpath) == deck and any(f.endswith('.png') for f in files):
            return dirpath
    sys.exit(f'Fandt ikke "{deck}" i {base}')


def main():
    base = sys.argv[1]
    red, blue = find(base, 'Bicycle Standard Red'), find(base, 'Bicycle Standard Blue')
    os.makedirs(OUT, exist_ok=True)
    n = 0
    for suit, s in SUITS.items():
        for v in range(1, 14):
            shutil.copyfile(os.path.join(red, f'{suit}-{v}.png'), os.path.join(OUT, f'{RANKS.get(v, str(v))}{s}.png'))
            n += 1
    shutil.copyfile(os.path.join(red, '_Back.png'), os.path.join(OUT, 'back-red.png'))
    shutil.copyfile(os.path.join(blue, '_Back.png'), os.path.join(OUT, 'back-blue.png'))
    print(f'{n} forsider + 2 bagsider -> {OUT}')


if __name__ == '__main__':
    main()
