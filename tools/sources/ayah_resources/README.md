# Ayah resources, retrieved 2026-11-08

Run `python tools/build_ayah_resources.py` from the repository root. It checks
the pinned SHA-256 inputs and generates `assets/quran/ayah_resources_v1.json`.
It never edits the Warsh Quran, its typography, navigation, or recognition model.

- `muyassar.txt`: https://tanzil.net/trans/ar.muyassar, January 7, 2011 edition,
  attributed by Tanzil to King Fahad Quran Complex. Original commentary text is
  preserved; physical continuation lines remain part of the same entry.
  **Tanzil's translation terms restrict use to non-commercial purposes; other
  uses require permission from the translator/publisher.**
  Terms/attribution: https://tanzil.net/trans/ . Do not substitute a mirror's
  permissive repository license for these upstream terms.
- `book-boundaries.json`: https://github.com/quran-ws/qiraat-ayah-map/blob/076255281ec6f76241d7e901e27072733d02a18d/data/book-boundary-primitives.json .
  The MIT license from that exact revision is preserved in `mapping-LICENSE`
  and the application's license registry. This is mechanical boundary data,
  not a qualified religious review.
- `abdul-basit.md5`, `ibrahim.md5`, `yassin.md5`: `000_checksum.md5` from
  https://everyayah.com/data/warsh/warsh_Abdul_Basit_128kbps/ ,
  https://everyayah.com/data/warsh/warsh_ibrahim_aldosary_128kbps/ , and
  https://everyayah.com/data/warsh/warsh_yassin_al_jazaery_64kbps/ .
  The unnumbered `001000.mp3` in Yassin's catalogue is excluded. No recordings
  are bundled. Source availability can change; errors must remain visible.
  Checksums verify complete downloads, not authenticity or recording rights.

The bundled Mushaf uses Last-Madinan numbering (6214 ayahs), while Muyassar,
Ibrahim, and Yassin use Kufi numbering (6236). Abdul Basit uses Last-Madinan
except surahs 26 and 67, which use Kufi boundaries, as established by the
existing full-corpus research pipeline. The generator walks every boundary,
validates each surah's resulting count against the bundled Warsh pack, and
records shared source passages. It never truncates tafsir or invents audio
cut points. The UI explicitly gates playback/downloads of wider passages.

All texts and audio associations still need qualified review before public
distribution. A catalogue checksum and matching counts do not certify that
every recording has the expected content. No new license grant for the audio
is asserted; verify provider/recording terms for the intended public use.
