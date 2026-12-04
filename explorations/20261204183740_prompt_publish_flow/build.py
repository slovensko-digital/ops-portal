#!/usr/bin/env python3
"""Writes the option pages of this exploration from one shell. Never touches index.html.

    python3 build.py
"""
import json
import re
from pathlib import Path

HERE = Path(__file__).parent
ICONS = json.loads(re.search(r"export const ICONS = (\{.*\})", (HERE / "js/icons.js").read_text(), re.S).group(1))
EXPLORATION = "Publikovanie promptu"

PAGES = [
    ("0-current.html", "current", "0 · Dnes",
     """Dnešné správanie (po commite c2862949). Štítok nad tlačidlami ukazuje len rozdiel oproti publikovanej verzii.
     <ul><li>Či sú vaše úpravy uložené v snapshote a z ktorého snapshotu prompt vychádza, nevidno.</li>
     <li>Publikovať sa dá len prompt v poli. Starší alebo Janin snapshot treba najprv obnoviť do poľa.</li>
     <li>Automatický snapshot každých 5 minút prototyp nerobí.</li></ul>"""),
    ("a-snapshot-status.html", "a", "A · Stav voči snapshotu",
     """Vedľa „Líši sa od publikovanej verzie“ pribudne druhý štítok: modrý <em>Neuložené zmeny od snapshotu …</em> (klik ukáže rozdiel)
     s odkazom <em>Uložiť snapshot</em>, alebo sivý <em>Uložené v snapshote …</em>. Keď sa prompt nelíši, zelený <em>Rovnaký ako publikovaná verzia</em>.
     <ul><li>Skúste: upravte text, kliknite na modrý štítok, potom Uložiť snapshot.</li>
     <li>V Snapshotoch je snapshot, z ktorého prompt vychádza, označený <em>Východisko</em>. Obnovte Janin snapshot 17:42 a sledujte štítky.</li>
     <li>Publikovanie je ako dnes.</li></ul>"""),
    ("b-save-and-publish.html", "b", "B · Uložiť a publikovať",
     """Štítky ako v A. <em>Publikovať…</em> vždy publikuje snapshot, takže každá publikovaná verzia je v histórii pomenovaná:
     <ul><li>prompt v poli je uložený → publikuje sa ten snapshot, nový nevznikne (prepnite stav na „Rovnaký ako snapshot 17:20“);</li>
     <li>nie je uložený → uloží sa ako nový snapshot s <strong>povinnou</strong> poznámkou a hneď sa publikuje.</li></ul>"""),
    ("c-publish-snapshot.html", "c", "C · Publikovať snapshot",
     """Štítky ako v A. Publikovať sa dá aj snapshot, bez obnovenia do poľa: zo zoznamu Snapshotov, z porovnania snapshotu,
     alebo v dialógu Publikovať voľbou <em>Čo publikovať</em>. Prompt v poli sa nezmení.
     <ul><li>Skúste: vrátiť produkciu na snapshot 16:30, alebo publikovať Janin snapshot 17:42, kým máte vlastné rozpracované zmeny.</li></ul>"""),
    ("c2-publish-saved-snapshot.html", "c2", "C2 · C bez Rozdielu",
     """C s dvoma zmenami. Tlačidlo <em>Rozdiel</em> nie je, rozdiel oproti publikovanej verzii otvorí štítok
     <em>Líši sa od publikovanej verzie</em> (a ukáže ho aj dialóg Publikovať).
     <ul><li>Keď prompt v poli nemá zmeny od svojho snapshotu, <em>Publikovať…</em> publikuje ten snapshot: je predvybraný a nový snapshot nevznikne
     (prepnite stav na „rovnaký ako snapshot 17:20“).</li>
     <li>S neuloženými zmenami sa prompt v poli uloží ako nový snapshot a publikuje. Ľubovoľný iný snapshot sa dá publikovať ako v C.</li></ul>"""),
    ("c3-versions.html", "c3", "C3 · C2 s Verziami",
     """C2, v ktorom <em>Snapshoty</em> nahradí dialóg <em>Verzie</em> z D: prompt v poli a všetky snapshoty v jednom zozname,
     vpravo rozdiel a akcie.
     <ul><li>Štítky ako v C2. Modrý <em>Neuložené zmeny od snapshotu …</em> otvorí Verzie s promptom v poli: rozdiel oproti východisku a Uložiť snapshot.</li>
     <li>Publikovať z Verzií: snapshot ako v C, prompt v poli ako v C2 (uložený = jeho snapshot, neuložený = nový snapshot).</li></ul>"""),
    ("d-versions.html", "d", "D · Verzie",
     """Navrhnuté. Namiesto štítkov jeden riadok stavu (<em>Východisko: snapshot … · neuložené zmeny · líši sa od publikovanej</em>),
     klik naň alebo na <em>Verzie</em> otvorí prompt v poli a všetky snapshoty v jednom zozname, vpravo rozdiel a akcie.
     <ul><li>Prompt v poli: rozdiel oproti východisku, uložiť snapshot, publikovať (ako v B).</li>
     <li>Snapshot: rozdiel oproti poľu, obnoviť do poľa, publikovať (ako v C).</li></ul>"""),
    ("e-shared-draft.html", "e", "E · Spoločný koncept",
     """Navrhnuté. Pole je <strong>jeden koncept pre všetkých adminov</strong>, ukladá sa na server počas písania. Porovnávajú sa len dve veci:
     koncept a publikovaná verzia (žltý štítok <em>Nepublikované zmeny</em> ukáže rozdiel). <em>Publikovať…</em> publikuje vždy koncept.
     <ul><li><em>História</em> je len záznam starších konceptov: uložené verzie (<em>Uložiť verziu…</em> s názvom), automatické, pred obnovením, publikované.
     Verziu si pozriete (rozdiel oproti konceptu alebo predošlej verzii) a <em>obnovíte do konceptu</em>. Vrátenie produkcie = obnoviť, potom publikovať.</li>
     <li><em>Zahodiť zmeny</em> vráti koncept na publikovanú verziu. Pred každým nahradením konceptu sa uloží do histórie.</li>
     <li>Súbeh: kliknite na „Jana zmení koncept, kým píšete“ a napíšte niečo. Keď nepíšete, pole jej zmeny len prevezme.</li></ul>"""),
]


def icon(name):
    return f'<span class="icon">{ICONS[name]}</span>'


def modal(target, title, body, footer="", wide=True, title_id=None, extra_class=""):
    title_id = title_id or f"{target}_title"
    footer_html = f'\n  <footer class="modal-footer">{footer}</footer>' if footer else ""
    return f"""<dialog class="modal{' modal-wide' if wide else ''}{' ' + extra_class if extra_class else ''}" aria-labelledby="{title_id}" data-playground-target="{target}">
  <header class="modal-header">
    <h2 id="{title_id}">{title}</h2>
    <form method="dialog"><button class="icon-button modal-close" title="Zavrieť" aria-label="Zavrieť">{icon("x")}</button></form>
  </header>
  <div class="modal-body">{body}</div>{footer_html}
</dialog>"""


def dialogs(variant):
    parts = []
    if variant not in ("d", "c3"):
        parts.append(modal("snapshotsDialog", "Snapshoty promptu",
            """<p class="hint">Snapshoty vidia všetci admini. Automaticky sa vytvárajú každých 5 minút, ak sa prompt zmenil, a pred načítaním publikovanej verzie alebo obnovením iného snapshotu.</p>
    <ul class="snapshot-list" data-playground-target="snapshotList"></ul>""",
            f"""<input type="text" placeholder="Poznámka (nepovinné)" aria-label="Poznámka k snapshotu" data-playground-target="snapshotNote">
    <button type="button" class="primary" data-action="playground#createSnapshot">{icon("save")} Vytvoriť snapshot</button>"""))
        publish_snapshot = (f'<button type="button" data-playground-target="publishSnapshotButton" data-action="playground#publishSnapshot">{icon("upload")} Publikovať tento snapshot…</button>'
                            if variant in ("c", "c2", "c3") else "")
        parts.append(modal("snapshotDialog", 'Snapshot <span data-playground-target="snapshotLabel"></span>',
            """<p class="hint">Rozdiel oproti aktuálnemu promptu: <span class="diff-del">− aktuálny prompt</span> <span class="diff-add">+ snapshot</span></p>
    <pre class="diff" data-playground-target="snapshotDiff"></pre>
    <p data-playground-target="revertNotice" hidden>Aktuálny prompt sa pred obnovením uloží ako snapshot.</p>""",
            f"""<form method="dialog"><button autofocus>Zrušiť</button></form>
    {publish_snapshot}
    <button type="button" class="primary" data-playground-target="restoreButton" data-action="playground#restoreSnapshot">{icon("rotate-ccw")} Obnoviť tento snapshot</button>"""))
    else:
        parts.append(modal("versionsDialog", "Verzie promptu",
            """<div class="versions">
      <ol class="version-list" data-playground-target="versionList"></ol>
      <div class="version-detail" data-playground-target="versionDetail"></div>
    </div>""", extra_class="modal-versions"))

    parts.append(modal("diffDialog", '<span data-playground-target="diffTitle">Rozdiel oproti publikovanej verzii</span>',
        """<p class="hint" data-playground-target="diffLegend"></p>
    <pre class="diff" data-playground-target="diff"></pre>"""))

    parts.append(modal("resetDialog", "Načítať publikovanú verziu?",
        "<p>Prompt v poli sa líši od publikovanej verzie. Uložte ho ako snapshot, aby ste sa k nemu mohli vrátiť, inak sa vaše úpravy stratia.</p>",
        f"""<form method="dialog"><button>Zrušiť</button></form>
    <button type="button" class="danger" data-action="playground#confirmReset">Načítať bez snapshotu</button>
    <button type="button" class="primary" data-action="playground#snapshotAndReset" autofocus>{icon("save")} Uložiť snapshot a načítať</button>""",
        wide=False))

    source = (f"""<fieldset class="publish-source">
      <legend>Čo publikovať</legend>
      <label class="inline"><input type="radio" name="publish_source" value="box" data-playground-target="publishSource" data-action="playground#pickSource"> Prompt v poli{'<span class="hint" data-playground-target="publishBoxLabel"></span>' if variant in ("c2", "c3") else ""}</label>
      <label class="inline"><input type="radio" name="publish_source" value="snapshot" data-playground-target="publishSource" data-action="playground#pickSource"> Snapshot
        <select aria-label="Snapshot" data-playground-target="publishSelect" data-action="playground#pickSnapshot"></select></label>
    </fieldset>""" if variant in ("c", "c2", "c3") else "")
    parts.append(modal("publishDialog", "Publikovať prompt?",
        f"""{source}
    <p data-playground-target="publishInfo"></p>
    <p class="hint">Rozdiel oproti publikovanej verzii: <span class="diff-del">− publikovaná verzia</span> <span class="diff-add" data-playground-target="publishLegend">+ prompt v poli</span></p>
    <pre class="diff" data-playground-target="publishDiff"></pre>""",
        f"""<input type="text" placeholder="Poznámka (nepovinné)" aria-label="Poznámka k publikovaniu" data-playground-target="publishNote" data-action="playground#updatePublish">
    <form method="dialog"><button>Zrušiť</button></form>
    <button type="button" class="primary" data-playground-target="publishButton" data-action="playground#publish">{icon("upload")} Publikovať</button>"""))
    return "\n\n    ".join(parts)


def page(filename, variant, title, note):
    bar = "".join(
        f'<a href="{f}"{" aria-current=page" if f == filename else ""}>{t}</a>' for f, _, t, _ in PAGES)
    diff = ("" if variant in ("c2", "c3") else
            f'<button type="button" title="Rozdiel oproti publikovanej verzii" data-action="playground#openDiff">{icon("file-diff")} Rozdiel</button>')
    history = (f'<button type="button" data-action="playground#openVersions">{icon("history")} Verzie</button>' if variant in ("d", "c3")
               else f'<button type="button" data-action="playground#openSnapshots">{icon("history")} Snapshoty</button>')
    return f"""<!DOCTYPE html>
<html lang="sk">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>{title} | Prototyp · {EXPLORATION}</title>
  <link rel="stylesheet" href="assets/admin.css">
  <link rel="stylesheet" href="assets/playground.css">
  <link rel="stylesheet" href="assets/proto.css">
  <script type="module" src="js/app.js"></script>
</head>
<!-- generated by build.py -->
<body data-controller="playground" data-playground-variant-value="{variant}">
<nav class="proto-bar"><a href="/explorations">Explorations</a><a href="index.html"><strong>Prototyp · {EXPLORATION}</strong></a>{bar}</nav>
<div class="proto-note"><strong>{title}</strong> — {note}
  <div class="proto-scenarios">Prompt v poli na začiatku:
    <button type="button" data-playground-target="scenario" data-playground-name-param="edited" data-action="playground#pickScenario">upravený od snapshotu 17:20</button>
    <button type="button" data-playground-target="scenario" data-playground-name-param="saved" data-action="playground#pickScenario">rovnaký ako snapshot 17:20</button>
    <button type="button" data-playground-target="scenario" data-playground-name-param="published" data-action="playground#pickScenario">rovnaký ako publikovaná</button>
  </div>
</div>

<header class="admin-header">
  <h1>Testovanie promptu: Moderovanie komentárov (moderatecomments)</h1>
  <nav class="prompt-tabs" aria-label="Prompty">
    <a href="#">Kontroly podnetu</a><a href="#">Návrhy podnetu z fotiek</a><a href="#" aria-current="page">Moderovanie komentárov</a>
  </nav>
</header>
<p class="flash proto-flash" role="status" data-playground-target="flash" hidden></p>

<div class="admin-main playground">
  <section class="panel prompt-panel">
    <div class="prompt-label"><label for="prompt">Prompt</label></div>
    <textarea id="prompt" name="prompt" class="prompt-textarea" spellcheck="false" data-playground-target="prompt" data-action="playground#input"></textarea>

    <div class="prompt-actions">
      <div class="changed" data-playground-target="status" hidden></div>
      <button type="button" title="Načítať publikovanú verziu do poľa" data-action="playground#reset">{icon("rotate-ccw")} Načítať publikovanú</button>
      {diff}
      {history}
      <button type="button" data-action="playground#copy">{icon("copy")} Kopírovať</button>
      <button type="button" class="primary push-right" data-action="playground#openPublish">{icon("upload")} Publikovať…</button>
    </div>
    <p class="hint">
      Publikovaná verzia: <span data-playground-target="published"></span>. Produkcia ju posiela, kým nepublikujete novú.
      Rozpracovaný prompt sa ukladá v tomto prehliadači a každých 5 minút ako snapshot, ktorý vidia všetci admini.
    </p>

    {dialogs(variant)}
  </section>

  <section class="test-cases-column">
    <div class="test-cases-header">
      <div class="test-cases-title">
        <h2>Testovacie prípady <span class="count">2</span></h2>
        <a class="button push-right" href="#">Pridať testovací prípad</a>
        <button type="button" class="primary">Spustiť všetky testy</button>
      </div>
      <p class="hint proto-stub">Testovacie prípady sa v tejto explorácii nemenia.</p>
    </div>
    <div class="test-cases">
      <article class="test-case"><div class="test-case-header"><h3>Nadávka na starostu</h3></div>
        <dl><dt>Komentár</dt><dd>Starosta je úplný idiot, nič nerobí.</dd><dt>Očakávané</dt><dd>personal_attack</dd></dl></article>
      <article class="test-case"><div class="test-case-header"><h3>Vecný komentár</h3></div>
        <dl><dt>Komentár</dt><dd>Diera je tam stále, dnes ráno som tade šiel.</dd><dt>Očakávané</dt><dd>žiadne, komentár je v poriadku</dd></dl></article>
    </div>
  </section>
</div>
</body>
</html>
"""


TEST_CASES = """<section class="test-cases-column">
    <div class="test-cases-header">
      <div class="test-cases-title">
        <h2>Testovacie prípady <span class="count">2</span></h2>
        <a class="button push-right" href="#">Pridať testovací prípad</a>
        <button type="button" class="primary">Spustiť všetky testy</button>
      </div>
      <p class="hint proto-stub">Testy bežia na koncepte. Testovacie prípady sa v tejto explorácii nemenia.</p>
    </div>
    <div class="test-cases">
      <article class="test-case"><div class="test-case-header"><h3>Nadávka na starostu</h3></div>
        <dl><dt>Komentár</dt><dd>Starosta je úplný idiot, nič nerobí.</dd><dt>Očakávané</dt><dd>personal_attack</dd></dl></article>
      <article class="test-case"><div class="test-case-header"><h3>Vecný komentár</h3></div>
        <dl><dt>Komentár</dt><dd>Diera je tam stále, dnes ráno som tade šiel.</dd><dt>Očakávané</dt><dd>žiadne, komentár je v poriadku</dd></dl></article>
    </div>
  </section>"""


def draft_modal(target, title, body, footer="", wide=True, extra_class=""):
    return modal(target, title, body, footer, wide, extra_class=extra_class).replace("data-playground-target", "data-draft-target")


def page_e(filename, title, note):
    bar = "".join(
        f'<a href="{f}"{" aria-current=page" if f == filename else ""}>{t}</a>' for f, _, t, _ in PAGES)
    dialogs = "\n\n    ".join([
        draft_modal("historyDialog", "História konceptu",
            """<div class="versions">
      <ol class="version-list" data-draft-target="historyList"></ol>
      <div class="version-detail" data-draft-target="historyDetail"></div>
    </div>""", extra_class="modal-versions"),
        draft_modal("diffDialog", '<span data-draft-target="diffTitle"></span>',
            """<p class="hint" data-draft-target="diffLegend"></p>
    <pre class="diff" data-draft-target="diff"></pre>"""),
        draft_modal("discardDialog", "Zahodiť nepublikované zmeny?",
            "<p>Koncept sa vráti na publikovanú verziu, pre všetkých adminov. Aktuálny koncept sa najprv uloží do histórie, takže sa k nemu môžete vrátiť.</p>",
            f"""<form method="dialog"><button autofocus>Zrušiť</button></form>
    <button type="button" class="danger" data-action="draft#confirmDiscard">{icon("rotate-ccw")} Zahodiť zmeny</button>""", wide=False),
        draft_modal("saveDialog", "Uložiť verziu",
            f"""<form id="save_version" data-action="draft#saveVersion">
      <label for="version_name">Názov verzie</label>
      <input type="text" id="version_name" placeholder="napr. kratšie kritériá" data-draft-target="saveName" data-action="draft#updateSave">
      <p class="hint" data-draft-target="saveInfo"></p>
    </form>""",
            f"""<form method="dialog"><button>Zrušiť</button></form>
    <button type="submit" form="save_version" class="primary" data-draft-target="saveButton">{icon("save")} Uložiť verziu</button>""", wide=False),
        draft_modal("publishDialog", "Publikovať koncept?",
            """<p>Produkcia začne posielať koncept hneď po publikovaní. Koncept ostane, ďalej ho môžete upravovať.</p>
    <p class="proto-callout" data-draft-target="publishEditors" hidden></p>
    <p class="hint">Rozdiel oproti publikovanej verzii: <span class="diff-del">− publikovaná verzia</span> <span class="diff-add">+ koncept</span></p>
    <pre class="diff" data-draft-target="publishDiff"></pre>""",
            f"""<input type="text" placeholder="Čo sa zmenilo (nepovinné)" aria-label="Poznámka k publikovaniu" data-draft-target="publishNote">
    <form method="dialog"><button>Zrušiť</button></form>
    <button type="button" class="primary" data-draft-target="publishButton" data-action="draft#publish">{icon("upload")} Publikovať</button>"""),
    ])
    return f"""<!DOCTYPE html>
<html lang="sk">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>{title} | Prototyp · {EXPLORATION}</title>
  <link rel="stylesheet" href="assets/admin.css">
  <link rel="stylesheet" href="assets/playground.css">
  <link rel="stylesheet" href="assets/proto.css">
  <script type="module" src="js/draft.js"></script>
</head>
<!-- generated by build.py -->
<body data-controller="draft">
<nav class="proto-bar"><a href="/explorations">Explorations</a><a href="index.html"><strong>Prototyp · {EXPLORATION}</strong></a>{bar}</nav>
<div class="proto-note"><strong>{title}</strong> — {note}
  <div class="proto-scenarios">Koncept na serveri na začiatku:
    <button type="button" data-draft-target="scenario" data-draft-name-param="mine" data-action="draft#pickScenario">s mojimi zmenami</button>
    <button type="button" data-draft-target="scenario" data-draft-name-param="jana" data-action="draft#pickScenario">naposledy upravila Jana</button>
    <button type="button" data-draft-target="scenario" data-draft-name-param="published" data-action="draft#pickScenario">rovnaký ako publikovaná</button>
  </div>
  <div class="proto-scenarios">Simulovať:
    <button type="button" data-action="draft#janaEdits">Jana zmení koncept (nepíšete)</button>
    <button type="button" data-action="draft#janaEditsWhileTyping">Jana zmení koncept, kým píšete</button>
  </div>
</div>

<header class="admin-header">
  <h1>Testovanie promptu: Moderovanie komentárov (moderatecomments)</h1>
  <nav class="prompt-tabs" aria-label="Prompty">
    <a href="#">Kontroly podnetu</a><a href="#">Návrhy podnetu z fotiek</a><a href="#" aria-current="page">Moderovanie komentárov</a>
  </nav>
</header>
<p class="flash proto-flash" role="status" data-draft-target="flash" hidden></p>

<div class="admin-main playground">
  <section class="panel prompt-panel">
    <div class="prompt-label">
      <label for="prompt">Prompt · koncept</label>
      <span class="hint save-state" role="status" data-draft-target="saveState"></span>
    </div>
    <div class="flash flash-alert conflict" role="alert" data-draft-target="conflict" hidden>
      <p data-draft-target="conflictText"></p>
      <div class="conflict-actions">
        <button type="button" data-action="draft#compareConflict">{icon("file-diff")} Porovnať</button>
        <button type="button" data-action="draft#takeTheirs">Ponechať koncept od Jany</button>
        <button type="button" class="primary" data-action="draft#keepMine">Ponechať moje úpravy</button>
      </div>
    </div>
    <textarea id="prompt" name="prompt" class="prompt-textarea" spellcheck="false" data-draft-target="prompt" data-action="draft#input"></textarea>

    <div class="prompt-actions">
      <div class="changed" data-draft-target="status"></div>
      <button type="button" title="Vrátiť koncept na publikovanú verziu" data-draft-target="discardButton" data-action="draft#discard">{icon("rotate-ccw")} Zahodiť zmeny</button>
      <button type="button" data-action="draft#openHistory">{icon("history")} História</button>
      <button type="button" data-action="draft#copy">{icon("copy")} Kopírovať</button>
      <button type="button" data-action="draft#openSave">{icon("save")} Uložiť verziu…</button>
      <button type="button" class="primary push-right" data-draft-target="publishOpenButton" data-action="draft#openPublish">{icon("upload")} Publikovať…</button>
    </div>
    <p class="hint">
      Publikovaná verzia: <span data-draft-target="published"></span>. Produkcia ju posiela, kým nepublikujete koncept.
      Koncept je jeden pre všetkých adminov a ukladá sa počas písania.
    </p>

    {dialogs}
  </section>

  {TEST_CASES}
</div>
</body>
</html>
"""


for filename, variant, title, note in PAGES:
    html = page_e(filename, title, note) if variant == "e" else page(filename, variant, title, note)
    (HERE / filename).write_text(html)
    print("wrote", filename)
