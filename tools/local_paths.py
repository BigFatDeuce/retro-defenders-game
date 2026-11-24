"""Chemins propres à la machine (D137) : client Dofus Rétro et collection musicale, lus seulement, jamais modifiés.

Valeurs par défaut du PC actuel ; ailleurs, définir DOFUS_RETRO_CLIENT (dossier retroclient) et RETRO_MUSIC
(dossier « Ankama Games » de la collection). Les sources de game/data/music.json sont relatives à MUSIC.
"""
import os
from pathlib import Path

CLIENT = Path(os.environ.get("DOFUS_RETRO_CLIENT", "D:/Retro/resources/app/retroclient"))
MUSIC = Path(os.environ.get("RETRO_MUSIC", "D:/Music/Ankama Games"))


def music_source(rel: str) -> Path:
    """Fichier de la collection pour une source de music.json (chemin relatif à MUSIC)."""
    return MUSIC / rel
