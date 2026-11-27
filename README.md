# IPS Lichtpult

Ein USB-Lichtpult von **Peer Breier · IchPrompteSongs** für den Fun Generation MiniSpider FX. Ich habe die App entwickelt, damit Geschenke in meinem TikTok-Livestream das Licht auslösen. Du kannst alle neun Lichtfelder auch von Hand bedienen.

**[Anleitung für Mac und Windows](docs/Kurzanleitung.pdf)** · [Meine Website](https://ichpromptesongs.de/tools) · [Kontakt zu Peer](mailto:peer@ichpromptesongs.de)

## Das brauchst du

- Einen MiniSpider FX im 17-Kanal-Modus mit Startadresse **A001**.
- Ein USB-DMX-Interface. Das **Eurolite USB-DMX512 PRO Cable Interface (51860122)** habe ich auf Mac und Windows verwendet. Das Profil für den **ENTTEC DMX USB PRO der ersten Generation (70304)** ist experimentell.
- macOS ab 13 auf Apple Silicon oder Intel, oder Windows 10/11 auf x64.

## Erstes Licht

1. Verbinde den Computer über das Interface mit **DMX IN** am MiniSpider. Die Tastenfolge an der Lampe findest du auf Seite 1 der Anleitung.
2. Öffne IPS Lichtpult, wähle dein Interface und klicke auf **Neu suchen** und **Lampe verbinden**.
3. Klicke auf **Blaulicht**. Beide Leisten leuchten eine Sekunde blau. Mit **ALLES AUS** beendest du jeden Effekt.

Unter **Connect Stream** kopierst du für jedes Lichtfeld einen eigenen lokalen Link. Seite 3 zeigt die Einrichtung für AnimStream Studio und TikFinity.

## Aus dem Quellcode bauen

| Paket | Werkzeuge | Befehl |
| --- | --- | --- |
| macOS (Universal) | Mac mit Xcode Command Line Tools | `make package` |
| Windows (x64) | POSIX-Shell mit LLVM-MinGW (UCRT) und NSIS 3 im Suchpfad | `sh scripts/package-windows.sh` |

Die Installer liegen danach in `build/release/`. Der Windows-Build unterstützt die Variablen `CXX`, `WINDRES`, `MAKENSIS` und `NSISDIR` für eigene Werkzeugpfade.

## Wer darf was?

| Bestandteil | Deine Rechte |
| --- | --- |
| Mein Programmcode, Tests und Bauskripte | Du darfst sie unter MIT verwenden, ändern und weitergeben, auch kommerziell. Behalte den Urhebervermerk **© 2026 Peer Breier (IchPrompteSongs)** und den MIT-Lizenztext bei. |
| Meine Pultgrafiken, App-Icons und PDF-Anleitung | Du darfst sie beim Klonen oder Forken mitkopieren und zum lokalen Bauen und Testen verwenden. Meine vollständige, unveränderte App oder ihren Installer darfst du mit allen Lizenzhinweisen kostenlos weitergeben. Für eine andere Nutzung dieser Materialien frag mich bitte. |
| Deine eigene veröffentlichte Fassung | Du kannst den Code mit eigenen Grafiken, eigener Anleitung und eigener Kennzeichnung veröffentlichen. Nenne mich als Urheber des ursprünglichen Codes und dich als Herausgeber deiner Fassung. |
| Eingebundene Bibliotheken und Laufzeitkomponenten | Für sie gelten die jeweils angegebenen Lizenzen ihrer Urheber. |

**IchPrompteSongs** ist der Name, unter dem ich meine offizielle Ausgabe anbiete. Die vollständigen Bedingungen stehen in den folgenden Dateien. [MIT-Lizenz](LICENSE) · [Rechte an Grafiken, Anleitung und Kennzeichnung](NOTICE) · [Drittanbieter-Lizenzen](THIRD-PARTY-LICENSES.txt)
