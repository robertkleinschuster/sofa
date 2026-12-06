# Changelog

Was sich für Nutzer ändert. Der Abschnitt einer Version ist zugleich der Text ihres
GitHub-Releases (`tools/publish-release`) und erscheint in Sofa unter
Einstellungen → „Update installieren“.

## 0.3.14

- **Sofa fürs iPhone.** Die neue iOS-App durchsucht alle Mediatheken und YouTube, steuert den
  Fernseher wie eine Fernbedienung (auch Vor- und Zurückspulen) und spielt selbst ab – mit Bild
  in Bild und Ton im Hintergrund. Weiterschauen geht in beide Richtungen: Was auf dem Fernseher
  läuft, setzt das iPhone an derselben Stelle fort und umgekehrt. Downloads lassen sich offline
  aufs iPhone holen. Die App trägt die Farben und Logos der Apps wie am Fernseher. Installation
  und Updates über die Installationsseite von Sofa.
- **Sofa hat eine eigene Adresse im Tailnet.** Andere Geräte erreichen Sofa unter „sofa“ über die
  üblichen Ports. Zugang hat, wer im eigenen Tailnet ist – ein Koppeln entfällt.
- **Immer das sparsamste Format.** Geräte, die AV1 abspielen, bekommen Videos und Live-Sender
  in AV1, sonst H.264.
- **YouTube.** Titel erscheinen in der Sprache des Kanals statt automatisch übersetzt. Kurse und
  Podcasts eines Kanals stehen bei seinen Playlists.
- **Ruhigeres Bild.** Navigation und Vorschaubilder flackern nicht mehr. Lädt ein Vorschaubild
  nicht, zeigt die Kachel stattdessen das Bild ihrer App. Gespeicherte ZDF-Folgen ohne Bild
  bekommen eines.

## 0.3.13

- **Ruhemodus.** „Ausschalten“ und der Schlaftimer beenden die Wiedergabe und schalten den
  Bildschirm aus; Sofa ruht dann leise im Hintergrund – auch wenn macOS den Bildschirm abschaltet,
  aber nie während ein Video läuft. Eine Taste weckt Sofa sofort. Neu unter Energie:
  „Nachts ganz ruhen“ (standardmäßig aus). „Energie → Ruhezustand“ entfällt: Nach dem
  Ruhezustand des Macs kam die Festplatte nicht zuverlässig zurück.
- **YouTube läuft stabiler.** Ein lange pausiertes Video setzt beim Fortsetzen wieder ein,
  statt zu enden. Videos bleiben nicht mehr nach einer Minute minutenlang hängen, wenn YouTube
  die Sitzung ablehnt – Sofa erneuert sie sofort und spielt an derselben Stelle weiter. Stockt
  nur der Ton, holt Sofa ihn eigenständig nach.
- **Die Fernbedienung bleibt bei Sofa.** Nach dem Aufwachen des Macs öffnete die Apple
  Remote mit Lauter/Leiser wieder die Lautstärkeanzeige von macOS.
- **Leiser und sparsamer.** Der eingebaute Browser für YouTube schreibt kaum noch auf die
  Festplatte und startet sich im Leerlauf früher neu, bevor er zu viel Speicher belegt. Im
  Ruhemodus bleibt die Festplatte weitgehend still.

## 0.3.12

- **Kanalbilder auf den Kacheln.** Vor dem Kanalnamen steht jetzt ein rundes Kanalbild – bei
  abonnierten YouTube-Kanälen auch für ältere Videos. Auf der Startseite, im Verlauf und auf der
  Downloads-Seite zeigt eine Kachel ohne Kanalbild das Symbol ihrer App (YouTube, ZDF, ARD, ORF).
  Das App-Etikett auf dem Vorschaubild entfällt; kein Logo erscheint zweimal. Live-Sender tragen
  keines – Titel und Bild nennen den Sender schon.
- **Fehlgeschlagene Downloads** stehen auf der Downloads-Seite unter „Fehlgeschlagen“ mit dem
  Grund; OK gedrückt halten: erneut herunterladen oder entfernen.
- **Die Zeitleiste zeigt, was schon auf der Platte liegt** – dieser Teil spielt sofort, auch ohne
  Netz.
- **ORF startet in etwa 2 Sekunden.**
- Zwei Abstürze behoben: beim Wechsel des Audiogeräts während der Wiedergabe und bei einer
  fehlerhaften Wiedergabeliste einer Mediathek.
- Weniger Ruckler: Titel mit Emoji, die Startseiten-Aktualisierung und das Entfernen von
  Downloads blockieren die Oberfläche nicht mehr.
- **Weniger Speicherverbrauch bei YouTube.** Der eingebaute Browser umgeht einen Mavericks-Fehler,
  durch den gemeinsame Speicherbereiche auch nach dem Schließen erhalten blieben. Im Leerlauf
  hält er außerdem weniger Reserveprozesse bereit.
- **Gezielt vorladen statt ganze Videos automatisch laden.** Sofa bereitet kurze Abschnitte an
  der Fortsetzungsposition vor. Die Auswahl berücksichtigt den Fokus, den Nutzungsverlauf und
  bereits angezeigte Vorschläge. Die Kanaloption „Automatisch laden“ entfällt.
  Automatisch gepufferte Videos erhalten kein zusätzliches Statuslabel auf ihren Kacheln.
  Auch bei pausierter Wiedergabe bleibt der Vorlauf begrenzt.
- **Ein gemeinsamer Puffer.** Wiedergabe, Vorladen und „Herunterladen“ nutzen dieselben Daten auf
  der Platte. Nur „Herunterladen“ füllt den Puffer vollständig auf und schützt ihn vor
  automatischer Löschung. Vorhandene manuelle Downloads bleiben erhalten; alte automatische
  Aufträge werden beendet, ihre bereits geladenen Daten bleiben als normaler Puffer nutzbar.

- **„Ausschalten“ steht ganz oben im Schnellmenü** (MENU auf der Startseite oder MENU gedrückt
  halten): ein Klick, und der Fernseher geht aus. Sleep-Timer und Ruhezustand bleiben unter „Energie“.
- Die Startseite und der Videostart ruckeln seltener (Datumsangaben und Abfragen des Speichers
  blockieren die Oberfläche nicht mehr).
- Der Player zeigt beim Laden eines Videos nicht mehr fälschlich „LIVE“ unten links; „LIVE“ steht
  nur noch bei echten Livestreams.

## 0.3.11

- **Puffer und Download sind eins.** Was du anschaust, bleibt eine Weile auf der Platte: Verlässt du
  ein Video und kommst zurück, geht es sofort weiter, ohne etwas neu zu laden. „Herunterladen“ bei
  einem angeschauten Video lädt nur, was noch fehlt, und sagt dir, wie viel das ist („noch 340 MB“).
  Kacheln mit Geladenem zeigen „geladen“. Das gilt für YouTube und alle Mediatheken.
- **Abos laden neue Folgen vor, statt sie dauerhaft herunterzuladen.** Eine vorgeladene Folge bleibt
  bis drei Tage nach dem Anschauen, höchstens zwei Wochen. Willst du sie behalten: „Behalten“ oder
  „Herunterladen“. Die bisherigen MP4-Downloads der Abos sind beim Update gelöscht worden; Sofa
  braucht kein ffmpeg mehr.
- **YouTube läuft jetzt über einen eingebauten Firefox.** Für YouTube sieht Sofa damit aus wie ein
  gewöhnlicher Browser – das soll Bot-Prüfungen vermeiden. Nichts zu installieren, alles ist im
  Programm. Videos mit Fortsetzungspunkt starten deutlich schneller (etwa 6 statt 14 Sekunden).
- **Schnellmenü: MENU gedrückt halten.** Ausschalten, Einstellungen und Tonausgabe an einem Ort,
  von überall aus. Bluetooth-Kopfhörer (z. B. AirPods) lassen sich dort koppeln und als Tonausgabe
  wählen; die Lautstärke der eingebauten Lautsprecher funktioniert auch nach dem Zurückschalten.
- **Flüssiger.** Das Video wird in einem eigenen Thread gezeichnet, Übergänge laufen mit 60 Bildern
  pro Sekunde, nichts springt mehr beim Nachladen, und lange Hänger beim Start und Update sind weg.
- **YouTube-Suche zeigt Playlists in einer eigenen Reihe**, Reihen laden am Ende weiter, und eine
  Kanalseite erreicht jetzt alle Videos des Kanals. Titel erscheinen so, wie der Kanal sie
  geschrieben hat.
- **YouTube: keine Abruf-Schübe mehr beim Abspielen vom Handy.** Schickt das Handy eine lange
  Playlist an Sofa, lädt Sofa die Infos jetzt nur für das laufende und das nächste Video – vorher
  für die ganze Liste auf einmal (bei 100 Videos 100 Abrufe in einer Minute), was YouTube als
  Bot-Verhalten werten kann.
- **Titel und Bilder überall gleich.** Ein Video ist jetzt nur noch einmal gespeichert. Ändert ein
  Kanal einen Titel, zeigen Verlauf, Downloads und „Später ansehen“ ihn ab dem nächsten Start auch – vorher
  behielt jede Liste ihren alten Stand.
- **Updates unterbrechen Downloads nicht mehr als Fehler.** Lief beim Update gerade ein Download,
  galt er als fehlgeschlagen und wartete 15 Minuten. Jetzt läuft er nach dem Neustart sofort weiter.
- **YouTube: weniger Anlass für Bot-Prüfungen.** Abo-Downloads von YouTube starten jetzt höchstens
  etwa alle 20 bis 30 Minuten statt im Halbminutentakt, auch über einen Neustart hinweg. Nach einer
  Bot-Prüfung wartet Sofa im Hintergrund eine Stunde (bis zu acht) statt fünf Minuten, und direkt
  danach gehen auch Versuche vom Handy drei Minuten lang nicht an YouTube. Das Vorladen eines
  Videos passiert nur noch, wenn du wirklich auf ein anderes Video wechselst.
- **YouTube-Vorschaubilder sind wieder da.** YouTube schickt sie jetzt im WebP-Format, das macOS 10.9
  nicht kennt – Sofa liest es jetzt selbst.

## 0.3.10

- **YouTube: weniger „Bist du ein Bot?“-Sperren.** Sofa tritt bei YouTube jetzt als ein einziger,
  gewöhnlicher Browser auf und schaut bei deinen Kanälen nicht mehr alle auf einmal nach, sondern
  jeden in seinem eigenen Rhythmus – nachts seltener. Die Startseite fragt die Mediatheken nur
  noch ab, während der Bildschirm an ist.
- **YouTube-Highlights auf der Startseite sind zurück** (Videos deiner Kanäle, die weit mehr
  Aufrufe haben als sonst).
- **Klare Meldungen statt Umwegen:** Kann YouTube ein Video gerade nicht liefern, sagt Sofa das
  direkt („YouTube antwortet gerade nicht“) und versucht Downloads später erneut. Der frühere
  Ersatzweg über yt-dlp ist entfernt – er hat kaum noch geholfen und Sofa bei YouTube verdächtig
  gemacht. Sofa wird dadurch auch kleiner (keine eingebaute Python-Laufzeit mehr).
- **Scharfe Hintergrundbilder überall:** Hat ein Video den Fokus, zeigt Sofa jetzt auch auf der
  Startseite und den Startseiten der Apps das große Bild im Hintergrund statt des kleinen
  Kachelbilds.
- **Kanalbilder kommen zurück:** Kanäle ohne Bild (etwa nach der Übernahme der alten
  Bibliothek) holen ihr Kanalbild nach und nach selbst – bis dahin steht das Bild des neuesten
  Videos auf der Kachel.
- **Sofa startet nach einem Absturz von selbst wieder** (nach wenigen Sekunden). Behoben ist auch der
  Absturz selbst: Kanäle ohne Titelbild brachten Sofa beim Nachladen der Kanalbilder zum Absturz.
  Kanal-Titelbilder werden außerdem wieder in voller Größe geladen.
- **Ein Player für alles:** Sofa spielt jetzt jedes Video mit demselben Player (mpv). Der alte
  Apple-Player, der nur noch als Reserve diente und dabei nie ein Video gerettet hat, ist
  entfernt. Kann ein Stream nicht geladen werden, sagt Sofa das sofort, statt erst mehrere
  Umwege zu probieren.

## 0.3.9

- **Schärfere Hintergrundbilder:** Bei YouTube-Videos lädt Sofa das große Vorschaubild
  (1280×720) für den Hintergrund statt des kleinen Kachelbilds.
- **Neu in dieser Version:** Unter Einstellungen → „Neu in Version …“ steht jederzeit, was sich
  geändert hat – eine Zeile pro Neuerung, OK zeigt die Einzelheiten.
- **Lange Auswahllisten** (z. B. Untertitel-Sprachen) lassen sich jetzt bis zum Ende durchblättern.
- **„Zuletzt geladen“** unter Downloads zeigt die zuletzt heruntergeladenen Videos zuerst,
  auch ältere Folgen, die du von Hand geladen hast.
- **Aufgeräumte Untertitel der Kacheln:** kein einzelnes „·“ oder „noch“ mehr, wenn Kanal,
  Datum oder Länge fehlen.
- **media.ccc.de** zeigt jetzt wie die anderen Mediatheken „Meine Sendungen“ mit deinen
  Downloads, sobald du dort etwas heruntergeladen hast.
- **Neue Startseite:** Oben steht weiter „Weiterschauen“, darunter „Neue Folgen“, dann deine
  Apps. Danach gemischte Reihen aus allen Mediatheken: **„Jetzt live“** (die laufenden Sender),
  **„Nachrichten“** (tagesschau, heute, ZIB und aktuelle Meldungen, jeweils das Neueste) und
  **„Highlights“** – die Empfehlungen der Redaktionen und die Videos deiner YouTube-Kanäle,
  die gerade besonders gut ankommen. Ein kleines Logo auf jeder Kachel zeigt, woher sie kommt.
  Sender und Videos, die hier nicht laufen (nur in Deutschland verfügbar oder
  kopiergeschützt), und Videos, die du schon gesehen hast, lässt Sofa weg. Jeder Sender
  erscheint nur einmal, auch wenn ihn zwei Mediatheken anbieten.
- **Was läuft gerade:** Bei den Sendern steht jetzt, welche Sendung läuft und bis wann
  („Brisant · bis 18:00“), ein Balken zeigt, wie weit sie ist. Die große Vorschau nennt die
  Uhrzeit, was danach kommt, und beschreibt die Sendung (ARD-Sender und ORF).
- **Livestreams:** Die große Vorschau zeigt bei Sendern kein sinnloses Datum mehr.
- **Weniger Anfragen an YouTube:** Sofa fragt deine YouTube-Kanäle nur noch ab, wenn dort
  wirklich etwas Neues erschienen ist, und während YouTube eine Bot-Prüfung verlangt, gar nicht.
  So hebt YouTube eine solche Sperre schneller wieder auf.
- **Schneller und schlanker:** Sofa räumt seinen Zwischenspeicher jetzt selbst auf – die
  Datenbank ist von 234 auf etwa 68 MB geschrumpft.
- **Unter der Haube:** Sofa ist neu gegliedert – jede App (YouTube, ZDF, ARD, ORF,
  media.ccc.de) steckt in einem eigenen Modul mit klarer Schnittstelle. Für dich ändert sich
  nichts, neue Apps lassen sich aber künftig viel leichter ergänzen.

## 0.3.8

- **YouTube spielt wie im Browser:** Sofa holt YouTube-Videos jetzt so wie YouTubes eigener
  Web-Player (eine Anfrage pro Video, Streams direkt im Original-Format bis 1080p). Das
  funktioniert auch dann, wenn YouTube den bisherigen Weg mit „kein Bot“ blockiert; der alte
  Weg bleibt als Ausweichlösung.
- **Downloads in voller Qualität:** YouTube-Downloads laufen ebenfalls über den neuen Weg und
  haben jetzt dieselbe Qualität wie beim Abspielen (bis 1080p mit 60 Bildern/s, Originalton).
- **YouTube-Livestreams** laufen jetzt ebenfalls über den neuen Weg (bis 1080p mit 60 Bildern/s).
  Noch nicht gestartete Livestreams sagen, wann es losgeht („Dieser Livestream beginnt heute um
  20:15 Uhr“), statt mit einem Fehler abzubrechen.
- **Abspann-Empfehlungen:** Am Ende von YouTube-Videos erscheinen die vom Kanal verlinkten
  Videos, Playlists und Kanäle über dem Bild – mit ▼ auswählen, OK öffnet, MENU zurück zum Video.
- **Schlanker im Hintergrund:** Sofa braucht für YouTube einen Hintergrunddienst weniger
  (~125 MB weniger Arbeitsspeicher, kleinerer Download); der Ausweichweg startet nur noch bei Bedarf.
- **Sofa löscht nie mehr selbst:** Heruntergeladene Videos bleiben, bis du sie löschst – Videos
  verschwinden manchmal von YouTube oder aus den Mediatheken, dann ist die Kopie die einzige.
  Wird der Speicher knapp, pausieren die Downloads und Sofa fragt nach.
- **Platz schaffen:** Unter Downloads gesehene oder alte Videos und ganze Sendungen gesammelt
  löschen. Sofa prüft vorher, ob sie noch online sind – was nicht mehr online ist, bleibt.
- **Behalten:** Videos mit OK halten → „Behalten“ markieren; sie werden nie zum Löschen vorgeschlagen.
- **Weitere Folgen im Player:** Die Info (OK halten) zeigt jetzt auch bei ZDF, ARD und ORF die
  anderen Folgen der Sendung – nicht nur bei heruntergeladenen.
- **Vorpremieren:** Folgen, die schon vor der TV-Ausstrahlung online sind, zeigen „TV am …“
  statt eines Datums in der Zukunft.
- **Kein Hängenbleiben mehr:** Liefert ein Stream mitten im Video nichts mehr, merkt Sofa das
  und schaltet auf einen anderen Weg um, statt endlos zu laden.

## 0.3.7

- **Neu: Info im Player.** OK gedrückt halten öffnet über dem laufenden Video die Info:
  Beschreibung, „Zum Kanal“/„Zur Sendung“, Folgen, Herunterladen, Später ansehen, Ton und
  Untertitel – dazu die Playlist („Läuft“), „Als Nächstes“, weitere Folgen und bei YouTube
  Empfehlungen. Das Video läuft dabei weiter.
- **Bessere YouTube-Streams:** Sofa holt die hochwertigen Streams jetzt mit gültigem Nachweis
  (PO-Token) – Abbrüche mit „Zugriff verweigert“ und Ausweichen auf schlechtere Qualität
  werden seltener.
- **Downloads bleiben heil:** Ein Update während eines Downloads konnte die Datei beschädigen.
  Fertige Downloads werden jetzt geprüft; beschädigte werden automatisch neu geladen (die alte
  Datei bleibt, bis die neue fehlerfrei ist).
- **Bild kommt immer:** Direkt nach einem Update lief ein fortgesetztes Video manchmal nur mit
  Ton. Sofa wartet jetzt auf die Bildausgabe und repariert sie selbst, falls sie ausfällt.
- **Weniger YouTube-Sperren:** Sperrt YouTube kurzzeitig („kein Bot“), pausiert Sofa alle
  Hintergrund-Anfragen (Vorladen, Downloads) und versucht es später wieder, statt die Sperre
  zu verlängern. Downloads warten in der Zeit, statt fehlzuschlagen. Beim Start fragt Sofa
  YouTube nur noch, wenn es wirklich nötig ist.
- **Kopiergeschützte Folgen** werden beim automatischen Weiterspielen übersprungen.
- **Handy:** Untertitel lassen sich vom Handy aus umschalten.

## 0.3.6

- **„Online abspielen“ funktioniert:** Bei heruntergeladenen Videos startete der Wechsel bisher
  wieder die Datei – jetzt läuft wirklich der Online-Stream, an derselben Stelle.
- **„Offline“-Hinweis überall:** Heruntergeladene Videos zeigen das Zeichen „↓ Offline“ jetzt
  zuverlässig – auch unter „Weiterschauen“ und im Verlauf, wenn sie dort schon einmal liefen.

## 0.3.5

- **Vorschaubilder bleiben:** Wurde ein heruntergeladenes Video gelöscht, fehlte unter
  „Weiterschauen“ das Bild – jetzt erscheint das Online-Vorschaubild, und das Video läuft
  online weiter statt aus der gelöschten Datei.
- **Untertitel:** Bei deutschen Videos gibt es keine sinnlose „automatisch übersetzte“ deutsche
  Spur mehr neben den automatischen deutschen Untertiteln.
- **Verständliche Fehlermeldungen:** Lässt YouTube vorübergehend keine Wiedergabe zu oder
  scheitert ein Video, sagt Sofa jetzt auf Deutsch, was los ist und wie es weitergeht.
- **Handy:** Ein fehlgeschlagenes Video, das erneut vom Handy gesendet wird, lädt neu.
- **Originalton zuverlässiger:** Sofa erkennt die Original-Tonspur jetzt auch, wenn YouTube die
  Sprachangaben weglässt – automatisch synchronisierte Fassungen (z.B. KI-Stimmen) laufen nicht
  mehr versehentlich. Auch **Downloads** bekommen immer den Originalton.
- **Download oder online:** Bei heruntergeladenen Videos bietet „Ton & Untertitel“ (OK halten)
  „Online abspielen“ – mit allen Tonspuren und Untertiteln, an derselben Stelle.
- **Abo-Downloads:** Bei vorübergehenden YouTube-Sperren versucht Sofa es über mehrere Stunden
  verteilt erneut, statt die Folge nach wenigen Minuten aufzugeben.

## 0.3.4

- **Untertitel in den Einstellungen:** „Untertitel zum Mitlesen“ (Untertitel in der Sprache des
  Tons, z.B. für Hörgeschädigte) und „Untertitel übersetzt“ (deutsche Untertitel zu
  fremdsprachigen Videos) lassen sich jetzt auch ohne laufendes Video ein- und ausschalten.

## 0.3.3

- **Untertitel für ZDF, ARD und ORF:** Sendungen mit Untertiteln (meist für Hörgeschädigte)
  lassen sich jetzt über „Ton & Untertitel“ (OK gedrückt halten) einschalten.
- **Untertitel merken sich den Zweck:** Wer Untertitel in der Sprache des Tons einschaltet,
  bekommt sie künftig bei allen solchen Sendungen. Deutsche Untertitel zu einem englischen Video
  gelten dagegen nur für fremdsprachige Videos – deutsche Sendungen bleiben ohne.

## 0.3.2

- **Ton & Untertitel wählbar:** Während der Wiedergabe **OK gedrückt halten** öffnet das Menü
  „Ton & Untertitel“. Dort lassen sich die Tonspur (Original zuerst, synchronisierte Fassungen
  gekennzeichnet) und Untertitel wählen. Bei YouTube gibt es auch automatische und automatisch
  übersetzte deutsche Untertitel. Ein Hinweis oben rechts zeigt, wann das Menü verfügbar ist.
- Die gewählte Untertitelsprache bleibt gespeichert und gilt automatisch für die nächsten Videos.
- Ein Menü über dem Video unterbricht die Wiedergabe nicht mehr.

## 0.3.1

- **Neues App-Icon.**
- **Originalton:** YouTube spielt immer die Originalsprache – keine automatisch übersetzten
  Tonspuren mehr.
- Vom Handy gestartete Videos laufen nach einem Update an derselben Stelle weiter, statt von
  vorne zu beginnen.
- Videos, bei denen YouTube den bevorzugten Stream ablehnt, starten sofort mit dem
  Ausweich-Stream (vorher teils gar nicht oder erst nach mehreren Versuchen).

## 0.3.0

- **Ein Player für alles:** Sofa spielt jetzt alles mit mpv. YouTube läuft in VP9 bis 1080p60
  und startet zuverlässiger; die gelegentlichen Fehlstarts beim Öffnen sind weg.
- **YouTube sofort:** yt-dlp ist in der App enthalten – keine Einrichtungsminute mehr nach der
  Installation. Sofa hält yt-dlp selbst aktuell und prüft dabei die Signatur der yt-dlp-Entwickler.
- **Updates sind signiert:** Sofa installiert nur Updates mit gültiger Sofa-Signatur. Dadurch
  braucht Sofa keine aktuellen Zertifikatslisten mehr und funktioniert auf diesem Mac dauerhaft.
- Nach einem Update geht ein YouTube-Video in etwa 2 Sekunden weiter (vorher etwa 9).

## 0.2.0

- **Zum Herunterladen:** Sofa gibt es als DMG – in „Programme“ ziehen, fertig.
  MacPorts ist nicht mehr nötig, alles Benötigte steckt in der App.
- **Einstellungen** auf der Startseite: beim Anmelden starten, mit der Apple Remote
  starten, automatisch aktualisieren.
- **Updates:** Sofa sucht selbst nach neuen Versionen. Automatisch installiert wird nur,
  wenn gerade nichts läuft; danach geht es an derselben Stelle weiter.
- **Erster Start:** Begrüßung mit der Tastenbelegung, dann zwei kurze Fragen zum Start.
- Wird Sofa direkt aus der DMG gestartet, bittet es darum, in „Programme“ gezogen zu werden.
- Ist „Mit der Apple Remote starten“ aus, steuert die Remote den Mac (z. B. iTunes),
  solange Sofa geschlossen ist.

## 0.1.1

- YouTube funktioniert ohne Anmeldung und ohne Firefox.
- Updates während der Wiedergabe setzen das Video an derselben Stelle fort.

## 0.1.0

- Erste Version: YouTube, ZDF, ARD, ORF ON und media.ccc.de mit der Apple Remote,
  Folgen von Sendungen und Kanälen, automatische Downloads, Handy-Kopplung für YouTube.
