# Ukeep

App Flutter (Android e web) per coppie, famiglie, coinquilini e gruppi: attività, liste,
calendario, progetti, desideri e spese condivisi.

## Spazi

Ogni persona può far parte di più **spazi** e passare dall'uno all'altro (menu laterale
o pillola in alto in Home). Un nuovo iscritto fa un breve percorso: nome → per chi è
(Coppia, Famiglia, Coinquilini, Amici e gruppi) → nome dello spazio → invito con link
o codice. Il link `https://ukeepapp.web.app/join/CODICE` apre la webapp e fa entrare.

- `couples/{id}`: `members`, `type` (couple/family/roommates/group), `name`,
  `inviteCode`, `since` (solo coppia), `pinned` (messaggio fissato in Home).
- `users/{uid}.coupleId` è lo spazio aperto in questo momento.
- Coppia: massimo 2 persone, con abbracci, umore e "insieme da…".
  Gli altri tipi: fino a 12 persone, messaggio fissato al posto della data,
  attività assegnabili a chiunque e spese divise tra tutti (chi deve a chi).
- "Tutti gli spazi" in Attività e Calendario mostra tutto insieme; i promemoria
  arrivano da tutti gli spazi.

**Le regole in `firestore.rules` vanno pubblicate** (console Firebase → Firestore →
Regole) prima di usare la versione con gli spazi.
Login Google, dati su Firestore (sincronizzati e disponibili offline).

L'APK viene compilato da GitHub Actions (.github/workflows/build.yml) e pubblicato in Releases.
La cartella `android/` viene generata in automatico a ogni build.

Servono nel repo: `google-services.json` (dalla console Firebase) e i secret
`KEYSTORE_B64` e `KEYSTORE_PASSWORD` (vedi scripts/make_keystore.sh).
Le regole Firestore sono in `firestore.rules`.

Il keystore (.jks) non va MAI su GitHub: fai un backup e conservalo.

## Oi Marcello (assistente vocale, solo Android)

- `MarcelloActivity.kt` è la schermata trasparente con la sfera di sinapsi
  (`SynapseView.kt`): ascolta con il riconoscimento vocale di Android, risponde a voce.
- La frase va a `marcelloMain()` (Dart, `lib/features/marcello/`): `marcello_parse.dart`
  capisce cosa vuoi (regole, niente IA in rete), `marcello_brain.dart` scrive su Firestore.
- Gli oggetti stanno in `couples/{id}/things/{chiave}`: `name`, `place`, `at`, `by`.
- "Oi Marcello" (facoltativo) usa [Vosk](https://alphacephei.com/vosk/) sul telefono:
  il modello italiano (~50 MB, Apache 2.0) si scarica quando lo attivi.
- Widget `MarcelloWidget.kt` per la Home del telefono: un tocco e ascolta.
- Si apre anche dalla Home di Ukeep, dalla tendina rapida o come assistente del telefono.
