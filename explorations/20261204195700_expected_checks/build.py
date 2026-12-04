#!/usr/bin/env python3
"""Writes the option pages of this exploration from one shell. Never touches index.html.

    python3 build.py
"""
import json
import re
from pathlib import Path

HERE = Path(__file__).parent
ICONS = json.loads(re.search(r"export const ICONS = (\{.*\})", (HERE / "js/icons.js").read_text(), re.S).group(1))
EXPLORATION = "Očakávané kontroly"

SCENARIOS = """<div class="proto-scenarios">Simulovať:
    <button type="button" data-action="playground#janaRenames">Jana premenuje „Parkovanie“ na „Nesprávne parkovanie“</button>
    <button type="button" data-action="playground#janaRemoves">Jana odstráni kontrolu „Vulgarizmy“</button>
    <button type="button" data-action="playground#breakText">Koncept bez „## Checks dictionary“</button>
    <button type="button" data-action="playground#restart">Začať odznova</button>
  </div>"""

TRY_COMMON = """<li>Kontroly testovacích prípadov sú štítky. Červený štítok je kontrola, ktorá v koncepte nie je: test s ňou neprejde.</li>
     <li>Upravte prípad (ceruzka): kontroly sa vyberajú vyhľadávaním, len z konceptu. Skúste „cist“ (bez diakritiky), „xyz“ (nič), šípky, Enter, Backspace v prázdnom poli, Esc.</li>
     <li>Publikovať… upozorní na prípady s kontrolami, ktoré v koncepte nie sú. Publikovať sa dá aj tak.</li>"""

PAGES = [
    ("0-current.html", "current", "0 · Dnes",
     """Dnešné správanie (commit 624ce67b).
     <ul><li>V prípade sa kontroly zaškrtávajú zo zoznamu <strong>publikovanej</strong> verzie. Kontroly, ktoré sú len v koncepte, sa píšu do „Ďalšie očakávané kontroly“.</li>
     <li>Karta prípadu ukazuje kontroly ako text. Keď kontrolu premenujete alebo odstránite (Parkovanie → upraviť), nič neupozorní. Test len neprejde.</li></ul>"""),
    ("a-rename-in-dialog.html", "a", "A · Premenovať v dialógu",
     f"""Pri premenovaní kontroly sa pod jej názvom hneď ukáže zaškrtnuté <em>Premenovať aj v N testovacích prípadoch</em>.
     <ul><li>Skúste: Parkovanie → ceruzka → zmeňte názov. Odškrtnite a uložte, alebo nechajte a uložte.</li>
     <li>Odstránenie kontroly sa v potvrdení spýta s menami prípadov, ktoré ju očakávajú. Ostanú v nich červené.</li>
     <li>Keď kontrolu premenuje iná adminka (Simulovať), ponuka sa vám neukáže, ostanú len červené štítky.</li>
     {TRY_COMMON}</ul>"""),
    ("b-rename-after-save.html", "b", "B · Ponuka po uložení",
     f"""Dialóg kontroly je ako dnes. Po uložení premenovanej kontroly sa nad zoznamom kontrol ukáže <em>Premenovať aj v testovacích prípadoch?</em>
     <ul><li>Skúste: Parkovanie → ceruzka → zmeňte názov → Uložiť.</li>
     <li>Ponuka ostane, kým ju nevyriešite, a dá sa vrátiť aj po ďalších úpravách.</li>
     {TRY_COMMON}</ul>"""),
    ("c-fix-from-tests.html", "c", "C · Oprava v testoch",
     f"""Pri premenovaní sa nič nepýta. Nad testovacími prípadmi je zoznam kontrol, ktoré v koncepte nie sú. Pri každej je
     <em>Nahradiť za</em> (predvyplnené, keď ste kontrolu premenovali vy) a <em>Odobrať z prípadov</em>.
     <ul><li>Funguje rovnako po premenovaní vami, Janou, po zahodení zmien aj po obnovení staršej verzie.</li>
     {TRY_COMMON}</ul>"""),
    ("a2-dialog-and-fix.html", "a2", "A2 · A + oprava v testoch",
     f"""A (ponuka v dialógu) a k tomu zoznam z C nad testovacími prípadmi, pre všetko, čo dialóg nepokryje:
     premenovanie inou adminkou, odstránenie, Zahodiť zmeny po premenovaní v testoch.
     <ul><li>Skúste: premenujte Parkovanie aj v testoch, potom Zahodiť zmeny: prípady teraz očakávajú nový názov, ktorý v publikovanej verzii nie je.</li>
     {TRY_COMMON}</ul>"""),
    ("a3-compact.html", "a3", "A3 · A stručnejšie",
     """A, upravené po 1. kole:
     <ul><li>Kratšie texty v modáloch: v dialógu kontroly len <em>Premenovať aj v 2 testovacích prípadoch</em>, pri očakávaných kontrolách jedna krátka nápoveda.</li>
     <li>Počet prípadov pri kontrole vľavo je štítok.</li>
     <li>Zoznam kontrol sa otvorí nad modálom (popover, ukotvený k poľu cez CSS anchor positioning), modál nemení výšku.
     Skúste ho otvoriť pri malom okne: keď sa pod pole nezmestí, otvorí sa nad ním.</li></ul>"""),
]


def icon(name):
    return ICONS[name]


def modal(id, title, body, footer="", wide=True, target=None):
    footer_html = f'\n  <footer class="modal-footer">{footer}</footer>' if footer else ""
    return f"""<dialog id="{id}" class="modal{' modal-wide' if wide else ''}" aria-labelledby="{id}_title" data-playground-target="{target or id}">
  <header class="modal-header">
    <h2 id="{id}_title">{title}</h2>
    <form method="dialog"><button class="icon-button modal-close" title="Zavrieť" aria-label="Zavrieť">{icon("x")}</button></form>
  </header>
  <div class="modal-body">{body}</div>{footer_html}
</dialog>"""


def check_dialog(variant):
    rename = ("""
    <div class="rename-tests" data-playground-target="renameTests" hidden>
      <label class="inline"><input type="checkbox" checked data-playground-target="renameTestsBox"> <span data-playground-target="renameTestsLabel"></span></label>
      <p class="hint" data-playground-target="renameTestsCases"></p>
    </div>""" if variant in ("a", "a2", "a3") else "")
    return modal("check_dialog", '<span data-playground-target="checkDialogTitle">Kontrola</span>', f"""<form id="check_fields" data-action="submit->playground#saveCheck">
    <label for="check_title">Názov kontroly</label>
    <input type="text" id="check_title" name="title" required data-action="input->playground#checkTitleChanged">
    <p class="hint">Zobrazí sa občanovi a používajú ho testovacie prípady.</p>{rename}

    <label for="check_action">Akcia</label>
    <select id="check_action" name="action"><option value="back">back: občan musí podnet upraviť</option><option value="confirm">confirm: občan potvrdí a pokračuje</option></select>

    <label for="check_rules">Pravidlá, podľa ktorých model rozhodne, či kontrola platí</label>
    <textarea id="check_rules" name="rules" rows="3"></textarea>
    <p class="hint">Jedno pravidlo na riadok.</p>

    <label for="check_info">Info pre občana</label>
    <textarea id="check_info" name="info" rows="6"></textarea>

    <label for="check_more_info">Viac info</label>
    <input type="text" id="check_more_info" name="more_info">
    <p class="hint">Odkaz na stránku s podrobnosťami, napr. /podnet-tykajuci-sa-vraku.</p>
  </form>""", f"""<form method="dialog"><button>Zrušiť</button></form>
    <button type="submit" form="check_fields" class="primary">{icon("save")} Uložiť</button>""", target="checkDialog")


def expected_fields(variant):
    # a3: the list is a popover, in the top layer above the modal, anchored to the field
    options = 'popover="manual"' if variant == "a3" else "hidden"
    if variant == "current":
        return """<label>Očakávané kontroly</label>
    <p class="hint">Test prejde, ak model vráti presne tieto kontroly. Nič nezaškrtnuté znamená, že podnet má prejsť bez kontroly.</p>
    <div class="check-titles" data-playground-target="checkTitles"></div>

    <label for="ai_prompt_test_case_extra_expected">Ďalšie očakávané kontroly</label>
    <textarea id="ai_prompt_test_case_extra_expected" name="ai_prompt_test_case[extra_expected]" rows="2"></textarea>
    <p class="hint">Kontroly, ktoré sú len v upravenom prompte, jedna na riadok.</p>"""
    return f"""<label for="expected_search">Očakávané kontroly</label>
    <div class="check-picker" data-playground-target="picker">
      <div class="check-picker-field" data-action="click->playground#focusPicker">
        <span class="check-picker-pills" data-playground-target="pills"></span>
        <input type="text" id="expected_search" role="combobox" autocomplete="off" aria-autocomplete="list" aria-expanded="false" aria-controls="expected_options"
               data-playground-target="search"
               data-action="focus->playground#openPicker input->playground#filterPicker keydown->playground#pickerKey">
      </div>
      <ul id="expected_options" class="check-picker-list" role="listbox" aria-label="Kontroly v koncepte" data-playground-target="options" {options}></ul>
    </div>
    <p class="hint" data-playground-target="pickerHint"></p>"""


def page(filename, variant, title, note):
    bar = "".join(f'<a href="{f}"{" aria-current=page" if f == filename else ""}>{t}</a>' for f, _, t, _ in PAGES)
    after_save = ('<div class="callout rename-offer" data-playground-target="renameOffer" hidden></div>' if variant == "b" else "")
    banner = ('<div class="flash flash-alert missing-checks" data-playground-target="missingBanner" hidden></div>' if variant in ("c", "a2") else "")
    publish_warning = ('<div class="callout" data-playground-target="publishWarning" hidden></div>' if variant != "current" else "")
    dialogs = "\n\n    ".join([
        check_dialog(variant),
        modal("publish_dialog", "Publikovať koncept?", f"""<p>Produkcia začne posielať koncept hneď po publikovaní. Koncept ostane, ďalej ho môžete upravovať.</p>
    <ul class="flash flash-alert problems" data-playground-target="publishProblems" hidden></ul>
    {publish_warning}
    <p class="hint">Rozdiel oproti publikovanej verzii: <span class="diff-del">− publikovaná verzia</span> <span class="diff-add">+ koncept</span></p>
    <pre class="diff" data-playground-target="publishDiff"></pre>""", f"""<input type="text" placeholder="Čo sa zmenilo (nepovinné)" aria-label="Poznámka k publikovaniu">
    <form method="dialog"><button>Zrušiť</button></form>
    <button type="button" class="primary" data-action="playground#publish">{icon("upload")} Publikovať</button>""", target="publishDialog"),
        modal("discard_dialog", "Zahodiť nepublikované zmeny?",
              "<p>Koncept sa vráti na publikovanú verziu, pre všetkých adminov. Aktuálny koncept sa najprv uloží do histórie, takže sa k nemu môžete vrátiť.</p>",
              f"""<form method="dialog"><button autofocus>Zrušiť</button></form>
    <button type="button" class="danger" data-action="playground#discard">{icon("rotate-ccw")} Zahodiť zmeny</button>""", wide=False, target="discardDialog"),
        modal("confirm_dialog", "Naozaj?", '<div data-playground-target="confirmMessage"></div>',
              f"""<form method="dialog"><button autofocus>Zrušiť</button></form>
    <button type="button" class="primary danger" data-action="playground#confirmed">{icon("trash-2")} Odstrániť</button>""", wide=False, target="confirmDialog"),
    ])
    test_case_dialog = modal("test_case_dialog", '<span data-playground-target="testCaseTitle">Testovací prípad</span>', f"""<form id="test_case_fields" data-playground-target="testCaseForm" data-action="submit->playground#saveTestCase">
    <label for="ai_prompt_test_case_name">Názov testovacieho prípadu</label>
    <input type="text" id="ai_prompt_test_case_name" name="ai_prompt_test_case[name]" required>

    <label for="ai_prompt_test_case_title">Názov podnetu</label>
    <input type="text" id="ai_prompt_test_case_title" name="ai_prompt_test_case[title]" required>

    <label for="ai_prompt_test_case_description">Popis podnetu</label>
    <textarea id="ai_prompt_test_case_description" name="ai_prompt_test_case[description]" rows="5" required></textarea>

    <label for="ai_prompt_test_case_address">Adresa</label>
    <input type="text" id="ai_prompt_test_case_address" name="ai_prompt_test_case[address]">
    <p class="hint">Napr. „Banská Bystrica, Hlavná 1“, tak ako ju posiela formulár podnetu.</p>

    {expected_fields(variant)}
  </form>""", f"""<form method="dialog"><button>Zrušiť</button></form>
    <button type="submit" form="test_case_fields" class="primary">{icon("save")} Uložiť</button>""", target="testCaseDialog")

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
  {SCENARIOS}
</div>

<nav class="admin-nav" aria-label="Admin">
  <span class="admin-nav-brand">Admin</span>
  <ul><li><a href="#">Hranice obcí</a></li><li><a href="#" aria-current="page">Testovanie promptov</a></li><li><a href="#">GoodJob</a></li></ul>
  <a href="#" class="admin-nav-portal">Späť na portál</a>
</nav>

<header class="admin-header">
  <h1>Testovanie promptu: Kontroly podnetu (generatechecks)</h1>
  <nav class="prompt-tabs" aria-label="Prompty">
    <a href="#" aria-current="page">Kontroly podnetu</a><a href="#">Návrhy podnetu z fotiek</a><a href="#">Moderovanie komentárov</a>
  </nav>
</header>
<p class="flash proto-flash" role="status" data-playground-target="flash" hidden></p>

<div class="admin-main playground">
  <section class="panel prompt-panel">
    <div class="prompt-label">
      <label for="prompt">Prompt</label>
      <span class="hint save-state" role="status" data-playground-target="saveState"></span>
      <div class="view-switch" role="group" aria-label="Zobrazenie promptu">
        <button type="button" aria-pressed="true" data-playground-target="checksButton" data-action="playground#showChecks">{icon("list-checks")} Kontroly</button>
        <button type="button" aria-pressed="false" data-playground-target="textButton" data-action="playground#showText" title="Text promptu, len na čítanie">Text</button>
      </div>
    </div>
    <textarea id="prompt" class="prompt-textarea" spellcheck="false" readonly hidden data-playground-target="text"></textarea>

    <div class="checks-view" data-playground-target="view">
      <p class="flash flash-alert" data-playground-target="parseError" hidden></p>
      <div data-playground-target="editor">
        <label for="prompt_intro">Úvod</label>
        <textarea id="prompt_intro" class="prompt-textarea proto-intro" spellcheck="false" rows="6" readonly data-playground-target="intro"></textarea>
        <p class="hint">Text promptu nad nadpisom „## Checks dictionary“, pod ktorým sú kontroly. (V prototype len na čítanie.)</p>

        <section class="checks-editor" aria-labelledby="checks_heading">
          <div class="checks-header">
            <h2 id="checks_heading">Kontroly <span class="count" data-playground-target="checkCount"></span></h2>
            <button type="button" class="push-right" data-action="playground#addCheck">{icon("plus")} Pridať kontrolu</button>
          </div>
          {after_save}
          <ul class="flash flash-alert problems" data-playground-target="problems" hidden></ul>
          <ol class="check-list" data-playground-target="checkList"></ol>
        </section>
      </div>
    </div>

    <div class="prompt-actions">
      <div class="prompt-status">
        <span class="badge" data-playground-target="changed" hidden>Nepublikované zmeny</span>
        <span class="badge badge-live" data-playground-target="unchanged" hidden>Rovnaký ako publikovaná verzia</span>
      </div>
      <button type="button" title="Vrátiť koncept na publikovanú verziu" data-action="playground#openDiscard">{icon("rotate-ccw")} Zahodiť zmeny</button>
      <button type="button" class="proto-stub-button" disabled>{icon("history")} História</button>
      <button type="button" class="primary push-right" data-action="playground#openPublish">{icon("upload")} Publikovať…</button>
    </div>
    <p class="hint">Koncept je jeden pre všetkých adminov a ukladá sa počas písania.</p>

    {dialogs}
  </section>

  <section class="test-cases-column">
    <div class="test-cases-header">
      <div class="test-cases-title">
        <h2>Testovacie prípady <span class="count" data-playground-target="caseCount"></span></h2>
        <button type="button" class="push-right" data-action="playground#newTestCase">{icon("plus")} Pridať testovací prípad</button>
        <button type="button" class="primary" disabled title="V prototype sa testy nespúšťajú">{icon("list-checks")} Spustiť všetky testy</button>
      </div>
      {banner}
      <p class="hint">Test prejde, ak model vráti presne očakávané kontroly.</p>
    </div>

    <div id="test_cases" class="test-cases" data-playground-target="cases"></div>

    {test_case_dialog}
  </section>
</div>
</body>
</html>
"""


for filename, variant, title, note in PAGES:
    (HERE / filename).write_text(page(filename, variant, title, note))
    print("wrote", filename)
