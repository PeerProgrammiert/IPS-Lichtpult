# Eingebettete Bibliotheken für Connect Stream

- cpp-httplib v0.67.0, Commit `7800c3dc5b33285cbb18baa5998de4ff7ef63515`, MIT. HTTP- und WebSocket-Protokoll. [Quellstand](https://github.com/yhirose/cpp-httplib/tree/v0.67.0) · [Lizenz](cpp-httplib/LICENSE)
- JSON for Modern C++ v3.12.0, Commit `55f93686c01528224f448c19128836e7df245f72`, MIT. JSON-Anfragen und Antworten. [Quellstand](https://github.com/nlohmann/json/tree/v3.12.0) · [Lizenz](nlohmann/LICENSE.MIT)

Beide Header werden in das Lichtpult einkompiliert. Der lokale Zusatz in `Server::read_content_core` begrenzt die Dauer für einen vollständigen HTTP-Request-Body auf das konfigurierte Lesetimeout. Die beiden Lizenztexte liegen auch der Windows-Ausgabe bei.

Änderungen vom 21.11.2026 am mitgelieferten cpp-httplib-Header: C++20-Standardfunktion für make_unique, eigener Base64-Encoder gemäß RFC 4648 §4. Enthaltene Urheberhinweise und Laufzeitlizenzen siehe [THIRD-PARTY-LICENSES.txt](../../THIRD-PARTY-LICENSES.txt).
