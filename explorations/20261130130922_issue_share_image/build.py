#!/usr/bin/env python3
"""Generates the option pages from one shell. Run: python3 build.py
index.html (problems, options, decision, rounds) is edited by hand."""
from pathlib import Path

ROOT = Path(__file__).parent
NAME = "Prototyp · Obrázok na zdieľanie podnetu"

LOGO = '<img class="og-logo" src="assets/img/ops-logo.svg" alt="">'
LOGO_WHITE = '<img class="og-logo" src="assets/img/ops-logo-white.svg" alt="">'

VARIANTS = [
    ("0-current", "0 · Dnes", "Fotka podnetu orezaná na 1200×630 a malé biele logo vpravo dole.",
     ["Skúste grafity: nie je jasné, že ide o nahlásený problém, nie o reklamu alebo fotku z dovolenky.",
      "Na svetlej fotke (lavička) logo skoro zmizne.",
      "Vo WhatsApp náhľade (štvorec zo stredu) logo vypadne úplne.",
      "Technicky: <code>resize_to_fill</code> + <code>composite</code> statického PNG."],
     f'''<div class="og og-0">
  <img class="og-photo" data-og="photo" alt="">
  <img class="og-cover" src="assets/img/og-watermark.png" alt="">
</div>'''),

    ("a-panel", "A · Žltý panel vpravo", "Fotka vľavo, žltý panel vpravo s textom „Podnet od občana“ a logom na zelenom kopci zo starého obrázka.",
     ["Kontext je v obrázku ako text, nie len logo.",
      "Fotka je užšia (760 px), stred fotky ostáva.",
      "Vo WhatsApp štvorci vidno len fotku a kúsok žltej.",
      "Technicky: statický PNG, fotka cez <code>resize_to_fill: [760, 630]</code> + <code>embed</code> na 1200×630."],
     f'''<div class="og og-a">
  <div class="og-photo-box"><img class="og-photo" data-og="photo" alt=""></div>
  <div class="og-panel">
    <span class="og-pill">Podnet od občana</span>
    <div class="og-headline">Pozrite sa, ako ho rieši samospráva</div>
    <div class="og-hill"></div>
    {LOGO_WHITE}
  </div>
</div>'''),

    ("a2-band", "A2 · Žltý pás dole", "Fotka na celú šírku, dole žltý pás s logom a vetou „Podnet od občana – pozrite sa, ako ho rieši samospráva“.",
     ["Fotka ostáva veľká, pás je jasne oddelený.",
      "Facebook a LinkedIn ukážu pás celý; WhatsApp štvorec len jeho stred.",
      "Technicky: statický PNG, fotka cez <code>resize_to_fill: [1200, 500]</code> + <code>embed</code>."],
     f'''<div class="og og-a2">
  <div class="og-photo-box"><img class="og-photo" data-og="photo" alt=""></div>
  <div class="og-band">
    {LOGO}
    <div class="og-band-text">Podnet od občana – pozrite sa,<br>ako ho rieši samospráva</div>
  </div>
</div>'''),

    ("b-illustration", "B · Fotka v ilustrácii", "Pôvodný žltý obrázok s kopcami ako rám, fotka podnetu v rámčeku v strede, ružová nálepka „Podnet“.",
     ["Hneď vidno značku Odkazu pre starostu, aj keď je fotka zlá.",
      "Fotka je menšia (600×460), detaily sa strácajú; vo WhatsApp štvorci je to stále celkom čitateľné.",
      "Zakrýva tvár starostu, z ilustrácie ostávajú predmety po stranách a kopce.",
      "Technicky: statický PNG, fotka cez <code>resize_to_fill</code> + <code>embed</code> do okna."],
     f'''<div class="og og-b">
  <img class="og-cover" src="assets/img/og-image.png" alt="">
  <div class="og-card"><img data-og="photo" alt=""></div>
  <span class="og-sticker">Podnet</span>
</div>'''),

    ("b2-illustration-side", "B2 · Fotka vľavo, ilustrácia vpravo", "Ako B, ale fotka je väčšia a vľavo; vpravo ostáva električka, metla a logo z pôvodného obrázka.",
     ["Väčšia fotka ako v B, značka stále zreteľná.",
      "Vo WhatsApp štvorci zo stredu je fotka orezaná sprava.",
      "Technicky: statický PNG, rovnako ako B."],
     f'''<div class="og og-b2">
  <img class="og-cover" src="assets/img/og-image.png" alt="">
  <div class="og-card"><img data-og="photo" alt=""></div>
  <span class="og-sticker">Podnet</span>
</div>'''),

    ("b3-illustration-side-button-font", "B3 · B2 s písmom tlačidla", "Ako B2, ale nálepka „Podnet“ má písmo tlačidla „Nahlásiť podnet“: General Sans Medium (500) namiesto Bold.",
     ["Rovnaká rodina aj hrúbka písma ako <code>.button</code> / <code>a.add-button</code> na webe.",
      "Červená, oblé rohy a pootočenie ostávajú z B2.",
      "Biela na červenej 3.32:1: 26 px je veľký text, takže AA (≥ 3:1) prejde aj pri hrúbke 500."],
     f'''<div class="og og-b2">
  <img class="og-cover" src="assets/img/og-image.png" alt="">
  <div class="og-card"><img data-og="photo" alt=""></div>
  <span class="og-sticker og-sticker-button">Podnet</span>
</div>'''),

    ("c-title-card", "C · Karta s názvom a stavom", "Navrhnuté: fotka vľavo, vpravo stav, názov podnetu a obec. Obrázok vyzerá ako karta podnetu na webe.",
     ["Najviac kontextu: aj zlá fotka má vedľa seba „V riešení · Sprejerské nápisy… · Petržalka“.",
      "Skúste dlhý názov (lampa): po 4 riadkoch sa skráti.",
      "Stav v obrázku zastará, keď sa zmení, kým ho Facebook nestiahne znova (cache).",
      "Technicky: dynamický text, nestačí <code>composite</code> statického PNG; treba vlastné renderovanie (Vips <code>text</code> s fontom, alebo HTML → obrázok) a nový obrázok pri zmene názvu či stavu."],
     f'''<div class="og og-c">
  <div class="og-photo-box"><img class="og-photo" data-og="photo" alt=""></div>
  <div class="og-accent"></div>
  <div class="og-panel">
    <div class="og-tags"><span class="og-state" data-og="state"></span></div>
    <div class="og-headline" data-og="title"></div>
    <div class="og-place" data-og="place"></div>
    <div class="og-footer">{LOGO}<span class="og-domain">odkazprestarostu.sk</span></div>
  </div>
</div>'''),

    ("d-generic", "D · Len ilustrácia (ako predtým)", "Pôvodný obrázok pre všetky odkazy, bez fotky podnetu.",
     ["Žiadne riziko zlej fotky, vždy jasná značka.",
      "Všetky zdieľané podnety vyzerajú rovnako, o podnete hovorí len titulok a popis.",
      "Technicky: nič netreba, je to <code>og-image.png</code> z layoutu."],
     '''<div class="og og-d">
  <img class="og-cover" src="assets/img/og-image.png" alt="">
</div>'''),
]

SHELL = """<!DOCTYPE html>
<html lang="sk">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>{title}</title>
  <link rel="stylesheet" href="assets/app.css">
  <link rel="stylesheet" href="assets/proto.css">
  <script type="module" src="js/app.js"></script>
</head>
<body>
{nav}
<div class="proto-page">
  <div class="proto-wide">
    <div class="proto-note">
      <strong>{title}</strong> — {summary}
      <ul>
{notes}
      </ul>
    </div>

    <p class="og-section-title">Podnet (vyberte fotku)</p>
    <div class="og-samples" id="og-samples"></div>

    <p class="og-section-title">Obrázok 1200×630</p>
    <div id="og-full"></div>

    <div class="og-contexts">
      <div>
        <p class="og-section-title">Facebook, LinkedIn (1.91 : 1)</p>
        <div class="mock-fb">
          <div id="og-fb-image"></div>
          <div class="mock-fb-meta">
            <div class="mock-fb-domain">novy.odkazprestarostu.sk</div>
            <div class="mock-fb-title" id="og-fb-title"></div>
            <div class="mock-fb-desc" id="og-fb-desc"></div>
          </div>
        </div>
      </div>
      <div>
        <p class="og-section-title">WhatsApp, iMessage (štvorec zo stredu)</p>
        <div class="mock-chat">
          <div class="mock-chat-card">
            <div id="og-chat-image"></div>
            <div class="mock-chat-text">
              <div class="mock-chat-title" id="og-chat-title"></div>
              <div class="mock-chat-domain">novy.odkazprestarostu.sk</div>
            </div>
          </div>
          <div class="mock-chat-msg">Pozri, toto je pri nás <a href="#">https://novy.odkazprestarostu.sk/podnety/123456</a></div>
        </div>
      </div>
    </div>
  </div>
</div>
<template id="og-template">
{canvas}
</template>
</body>
</html>
"""


def nav(current):
    links = ['<a href="/explorations">Explorations</a>', f'<a href="index.html"><strong>{NAME}</strong></a>']
    for slug, title, *_ in VARIANTS:
        attr = ' aria-current="page"' if slug == current else ""
        links.append(f'<a href="{slug}.html"{attr}>{title}</a>')
    return f'<nav class="proto-bar">{"".join(links)}</nav>'


for slug, title, summary, notes, canvas in VARIANTS:
    html = SHELL.format(
        title=title,
        summary=summary,
        notes="\n".join(f"        <li>{n}</li>" for n in notes),
        nav=nav(slug),
        canvas=canvas,
    )
    (ROOT / f"{slug}.html").write_text(html)
    print(f"{slug}.html")
