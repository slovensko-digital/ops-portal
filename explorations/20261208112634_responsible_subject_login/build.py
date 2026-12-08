#!/usr/bin/env python3
"""Generates the option pages from one shell. Run: python3 build.py
index.html (problems, ideas, options, decision, rounds) is edited by hand.
parts/header.html and parts/footer.html are the app's header and footer as the dev server rendered /login."""
import re
from pathlib import Path

ROOT = Path(__file__).parent
NAME = "Prihlásenie samospráv"


def neutral_links(html):
    """The header and footer link into the app; in the prototype they go nowhere."""
    return re.sub(r'href="(/|https?://)[^"]*"', 'href="#"', html)


HEADER = neutral_links((ROOT / "parts/header.html").read_text())
FOOTER = neutral_links((ROOT / "parts/footer.html").read_text())
FOOTER_B = FOOTER.replace(
    '<a class="button" href="#">Kontakt</a>',
    '<a class="button" href="#" data-go="samospravy">Pre samosprávy</a>\n      <a class="button" href="#">Kontakt</a>',
)

GOOGLE_SVG = (ROOT / "parts/google.svg").read_text().strip()
FACEBOOK_SVG = (ROOT / "parts/facebook.svg").read_text().strip()


def field(name, label, type_, autocomplete):
    return f'''        <div class="form-item-wrapper">
          <label for="{name}">{label}</label>
          <input id="{name}" type="{type_}" name="{name}" autocomplete="{autocomplete}" required>
        </div>'''


EMAIL = field("email", "Email", "email", "email")
PASSWORD = field("password", "Heslo", "password", "current-password")


def sso(label="Prihlásiť"):
    return f'''    <div class="form-items-login">
      <button class="button" type="button" data-sso="google">{GOOGLE_SVG}<span>{label} cez Google</span></button>
      <button class="button" type="button" data-sso="facebook">{FACEBOOK_SVG}<span>{label} cez Facebook</span></button>
    </div>'''


LEGACY = '''    <div class="form-description">
      <strong>Mali ste účet na pôvodnom portáli Odkaz&nbsp;pre&nbsp;starostu a chcete sa prihlásiť do svojho účtu?</strong> Pred prvým prihlásením si kvôli bezpečnosti musíte <a class="link" href="#" data-go="reset">vyžiadať nové heslo</a>.
    </div>'''

NO_ACCOUNT = '''    <div class="form-description">
      Nemáte účet? <a class="link" href="#">Vytvoriť účet</a>
    </div>'''

PASSWORD_FORM = f'''    <form data-form="login" novalidate>
      <div class="form-items-con">
{EMAIL}
{PASSWORD}
        <div class="form-notice"><a href="#" data-go="reset">Zabudnuté heslo?</a></div>
        <input type="submit" value="Prihlásiť" class="button">
      </div>
    </form>'''

EMAIL_LINK_BUTTON = '''    <div class="form-items-login">
      <button class="button" type="button" data-go="link">Prihlásiť sa cez email</button>
    </div>'''


def login_screen(top="", after_sso=""):
    """Today's /login (app/views/rodauth/login.html.erb), with optional extra blocks."""
    return f'''<section class="forms-container report" data-screen="login">
  <h1>Prihlásenie</h1>
  <div class="form-other-con">
{top}{LEGACY}
{NO_ACCOUNT}
{PASSWORD_FORM}
    <div class="form-or-notice">alebo</div>
{EMAIL_LINK_BUTTON}
{sso()}
{after_sso}  </div>
</section>'''


def link_screen(screen="link", title="Prihlásenie bez hesla",
                intro="Zadajte vašu emailovú adresu a pošleme vám dočasný odkaz, cez ktorý sa prihlásite.", extra=""):
    """app/views/rodauth/email_auth_request.html.erb"""
    return f'''<section class="forms-container report" data-screen="{screen}" hidden>
  <h1>{title}</h1>
  <div class="form-other-con">
    <div class="form-description prose"><p>{intro}</p></div>
    <form data-form="link" novalidate>
      <div class="form-items-con">
{EMAIL}
        <input type="submit" value="Poslať prihlasovací odkaz" class="button">
      </div>
    </form>
{extra}  </div>
</section>'''


RESET_SCREEN = f'''<section class="forms-container report" data-screen="reset" hidden>
  <h1>Zabudnuté heslo</h1>
  <div class="form-other-con">
    <div class="form-description">Zadajte email, na ktorý vám pošleme odkaz na zmenu hesla.</div>
    <form data-form="reset" novalidate>
      <div class="form-items-con">
{EMAIL}
        <input type="submit" value="Poslať odkaz na zmenu hesla" class="button">
      </div>
    </form>
  </div>
</section>'''

# Today the email-link and reset requests redirect to the home page with a flash.
HOME_SCREEN = '''<section class="forms-container report" data-screen="home" hidden>
  <h1>Titulná stránka</h1>
  <div class="form-other-con">
    <div class="form-description">(Presmerovanie na <code>/</code>, ako dnes. Hlásenie je vpravo hore.)</div>
    <button class="button proto-outline" type="button" data-go="login">Späť na prihlásenie</button>
  </div>
</section>'''

SENT_SCREEN = '''<section class="forms-container report" data-screen="sent" hidden>
  <h1>Skontrolujte email</h1>
  <div class="form-other-con">
    <div class="form-description">Na <strong data-slot="email"></strong> sme poslali odkaz na prihlásenie. Platí 10&nbsp;minút.</div>
    <div class="form-description">Otvorte ho v tomto prehliadači. Ak sa vám email otvára v inom programe, skopírujte odkaz sem.</div>
    <div class="form-notice" style="text-align:center">Neprišiel? Pozrite sa do priečinka nevyžiadanej pošty alebo <a href="#" data-go="back">zadajte email znova</a>.</div>
  </div>
</section>'''

LOGGED_IN_SCREEN = '''<section class="forms-container report" data-screen="logged-in" hidden>
  <h1>Prihlásený</h1>
  <div class="form-other-con">
    <div class="form-description">(Ďalej by nasledoval profil alebo stránka, z ktorej človek prišiel.)</div>
    <button class="button proto-outline" type="button" data-go="login">Späť na prihlásenie</button>
  </div>
</section>'''

RS_DETECTED_SCREEN = '''<section class="forms-container report" data-screen="rs-detected" hidden>
  <h1>Prihlásenie pre samosprávy</h1>
  <div class="form-other-con">
    <div class="proto-callout"><strong data-slot="email"></strong> je účet samosprávy <strong data-slot="rs"></strong>. Účty samospráv sa prihlasujú bez hesla, odkazom v emaili.</div>
    <form data-form="link" novalidate>
      <input type="hidden" name="email" data-slot-value="email">
      <div class="form-items-con">
        <input type="submit" value="Poslať prihlasovací odkaz" class="button">
      </div>
    </form>
    <div class="form-notice" style="text-align:center"><a href="#" data-go="back">Použiť iný email</a></div>
  </div>
</section>'''

RS_INTRO = "Na váš pracovný email vám pošleme odkaz, cez ktorý sa prihlásite. Heslo nepotrebujete."

# ---------- option-specific screens ----------

A_BOX = '''    <div class="proto-rs-box">
      <div class="form-description">Pracujete na úrade samosprávy?</div>
      <button class="button proto-outline" type="button" data-go="rs">Prihlásenie pre samosprávy</button>
    </div>
'''

A2_LOGIN = f'''<section class="forms-container report" data-screen="login">
  <h1>Prihlásenie</h1>
  <div class="form-other-con">
    <div class="proto-tabs" role="tablist" aria-label="Kto sa prihlasuje">
      <button type="button" role="tab" id="tab-citizen" aria-controls="panel-citizen" aria-selected="true">Občan</button>
      <button type="button" role="tab" id="tab-rs" aria-controls="panel-rs" aria-selected="false" tabindex="-1">Samospráva</button>
    </div>
    <div class="form-other-con" role="tabpanel" id="panel-citizen" aria-labelledby="tab-citizen">
{LEGACY}
{NO_ACCOUNT}
{PASSWORD_FORM}
      <div class="form-or-notice">alebo</div>
{EMAIL_LINK_BUTTON}
{sso()}
    </div>
    <div class="form-other-con" role="tabpanel" id="panel-rs" aria-labelledby="tab-rs" hidden>
      <div class="form-description">{RS_INTRO}</div>
      <form data-form="link" novalidate>
        <div class="form-items-con">
          <div class="form-item-wrapper">
            <label for="rs-email">Pracovný email</label>
            <input id="rs-email" type="email" name="email" autocomplete="email" required>
          </div>
          <input type="submit" value="Poslať prihlasovací odkaz" class="button">
        </div>
      </form>
      <div class="form-notice" style="text-align:center">Nemáte prístup? <a href="#">Napíšte nám</a>, účet pre vašu samosprávu založíme.</div>
    </div>
  </div>
</section>'''

B_LINE = '''    <div class="form-description">
      Ste zo samosprávy? <a class="link" href="#" data-go="samospravy">Prihlásenie pre samosprávy</a>
    </div>
'''

B_LANDING = f'''<section class="forms-container report" data-screen="samospravy" hidden>
  <h1>Pre samosprávy</h1>
  <div class="form-other-con">
    <div class="form-description">Obce a mestá, ktoré sú na Odkaze pre starostu, majú pre svojich zamestnancov účet samosprávy. Cez neho môžete:</div>
    <ul class="proto-list">
      <li>odpovedať na podnety, ktoré sú priradené vašej samospráve,</li>
      <li>upozorniť, že podnet patrí inému správcovi,</li>
      <li>sledovať prehľad a štatistiky vašich podnetov.</li>
    </ul>
    <div class="form-description">{RS_INTRO}</div>
    <form data-form="link" novalidate>
      <div class="form-items-con">
{EMAIL}
        <input type="submit" value="Poslať prihlasovací odkaz" class="button">
      </div>
    </form>
    <div class="form-notice" style="text-align:center">Vaša samospráva ešte nemá prístup? <a href="#">Napíšte nám</a>.</div>
  </div>
</section>'''

D_EMAIL = f'''<section class="forms-container report" data-screen="login">
  <h1>Prihlásenie</h1>
  <div class="form-other-con">
{LEGACY}
{NO_ACCOUNT}
    <form data-form="identify" novalidate>
      <div class="form-items-con">
{EMAIL}
        <input type="submit" value="Pokračovať" class="button">
      </div>
    </form>
    <div class="form-or-notice">alebo</div>
{sso()}
  </div>
</section>'''

D_PASSWORD = f'''<section class="forms-container report" data-screen="password" hidden>
  <h1>Prihlásenie</h1>
  <div class="form-other-con">
    <div class="proto-chosen-email"><span data-slot="email"></span><a href="#" data-go="back">Zmeniť</a></div>
    <form data-form="login" novalidate>
      <input type="email" name="email" data-slot-value="email" autocomplete="username" hidden>
      <div class="form-items-con">
{PASSWORD}
        <div class="form-notice"><a href="#" data-go="reset">Zabudnuté heslo?</a></div>
        <input type="submit" value="Prihlásiť" class="button">
      </div>
    </form>
    <div class="form-or-notice">alebo</div>
    <div class="form-items-login">
      <button class="button proto-outline" type="button" data-send-link>Poslať prihlasovací odkaz namiesto hesla</button>
    </div>
  </div>
</section>'''

COMMON_TRY = ("Skúste: <code>podatelna@malacky.sk</code> (samospráva) s ľubovoľným heslom, "
              "<code>jana.kovacova@gmail.com</code> / <code>heslo1234</code> (občan), neznámy email.")

VARIANTS = [
    ("0-current", "0 · Dnes",
     "Produkcia 1:1. Samospráva sa vie prihlásiť len odkazom v emaili; heslo jej formulár odmietne.",
     [COMMON_TRY,
      "Samospráva + heslo: červené hlásenie „Pre tento účet je povolené prihlásenie iba cez email.“ Nehovorí, že ide o účet samosprávy, ani kde je to prihlásenie.",
      "<em>Zabudnuté heslo?</em> so samosprávou prejde a pošle odkaz na zmenu hesla. Nové heslo potom formulár odmietne rovnako (to je sťažnosť z praxe).",
      "<em>Prihlásiť sa cez email</em> funguje aj pre samosprávu, ale volá sa „Prihlásenie bez hesla“ a nič neukazuje, že je určené práve jej.",
      "Jediný vstup „pre samosprávy“ je odkaz z notifikácie z Triage (<code>/podnety/:id?force_rs_login</code>): "
      "<a href=\"#\" data-go=\"rs\">otvoriť ho</a>. Mimo emailu sa naň nedá dostať.",
      "Po odoslaní odkazu alebo hesla presmeruje na titulnú stránku s hlásením vpravo hore."],
     [login_screen(), link_screen(),
      link_screen("rs", "Prihlásenie pre samosprávy"), RESET_SCREEN, HOME_SCREEN, LOGGED_IN_SCREEN]),

    ("a-button", "A · Tlačidlo pre samosprávy",
     "Nápad používateľa: pod tlačidlami Google a Facebook samostatný blok „Pracujete na úrade samosprávy?“ s tlačidlom na prihlásenie odkazom.",
     [COMMON_TRY,
      "Samospráva + heslo: chyba povie, že ide o účet samosprávy, a odkáže na jej prihlásenie (email sa prenesie).",
      "<em>Zabudnuté heslo?</em> so samosprávou: rovnaká chyba namiesto zbytočného odkazu na zmenu hesla.",
      "Po odoslaní odkazu ukáže stránku „Skontrolujte email“ (dnes titulná stránka s hlásením).",
      "Trade-off: tlačidlo je až na konci dlhej stránky; kto zadá email a heslo hneď hore, ho neuvidí, zachráni ho až chyba."],
     [login_screen(after_sso=A_BOX), link_screen("rs", "Prihlásenie pre samosprávy", RS_INTRO),
      link_screen(), RESET_SCREEN, SENT_SCREEN, HOME_SCREEN, LOGGED_IN_SCREEN]),

    ("a2-tabs", "A2 · Prepínač Občan / Samospráva",
     "Variácia A: hneď pod nadpisom prepínač. „Samospráva“ ukáže len pracovný email a odoslanie odkazu.",
     [COMMON_TRY,
      "Prepínač je vidno ako prvé, ešte pred formulárom. Šípky ←/→ prepínajú (ARIA tablist).",
      "Prototyp si pamätá poslednú voľbu (localStorage); v appke by to bola cookie, aby sa starosta vrátil rovno na „Samospráva“.",
      "Samospráva + heslo v záložke Občan: chyba prepne na „Samospráva“ a email prenesie.",
      "Trade-off: každý občan vidí voľbu, ktorá sa ho netýka; občan sa môže pomýliť a kliknúť „Samospráva“ (dostane chybu pri neznámom emaili alebo odkaz do vlastného účtu, nič sa nepokazí)."],
     [A2_LOGIN, link_screen(), RESET_SCREEN, SENT_SCREEN, HOME_SCREEN, LOGGED_IN_SCREEN]),

    ("b-footer-link", "B · Odkaz „Pre samosprávy“",
     "Nápad používateľa: vstup inde ako na prihlásení. Odkaz v pätičke (a jeden riadok na prihlásení) vedie na stránku pre samosprávy s vysvetlením a prihlásením.",
     [COMMON_TRY,
      "Pätička dole má nové tlačidlo <em>Pre samosprávy</em>; na prihlásení je riadok „Ste zo samosprávy?“.",
      "Stránka <em>Pre samosprávy</em> má stálu adresu (napr. <code>/samospravy</code>), dá sa poslať v onboarding emaile, dať do záložiek alebo na web obce.",
      "Samospráva + heslo: chyba odkáže na túto stránku.",
      "Trade-off: ďalšia stránka na údržbu; kto pozná len /login, stále narazí najprv na formulár s heslom."],
     [login_screen(top=B_LINE), B_LANDING, link_screen(), RESET_SCREEN, SENT_SCREEN, HOME_SCREEN, LOGGED_IN_SCREEN]),

    ("c-detect", "C · Portál spozná účet samosprávy",
     "Navrhnuté: žiadne nové tlačidlo. Kto zadá email samosprávy do hesla alebo do <em>Zabudnuté heslo?</em>, dostane namiesto chyby jedno tlačidlo na prihlasovací odkaz.",
     [COMMON_TRY,
      "Samospráva + heslo (aj prázdne): obrazovka „…je účet samosprávy Mesto Malacky“ a tlačidlo <em>Poslať prihlasovací odkaz</em>.",
      "<em>Zabudnuté heslo?</em> so samosprávou: tá istá obrazovka, nie odkaz na zmenu hesla.",
      "Funguje bez ohľadu na to, kadiaľ samospráva príde; nikto nemusí hľadať špeciálne tlačidlo.",
      "Odkaz sa pošle až po kliknutí, nie automaticky: inak by ktokoľvek, kto pozná email podateľne, vedel zaplavovať jej schránku (Rodauth má limit 1 email / 5 min.).",
      "Trade-off: prezradí, že email patrí samospráve. Portál už dnes prezrádza, či účet existuje („Účet s týmto emailom neexistuje“), a emaily samospráv sú verejné."],
     [login_screen(), RS_DETECTED_SCREEN, link_screen(), RESET_SCREEN, SENT_SCREEN, HOME_SCREEN, LOGGED_IN_SCREEN]),

    ("d-email-first", "D · Najprv email",
     "Navrhnuté: prihlásenie v dvoch krokoch pre všetkých. Najprv email; potom heslo pre občana, alebo prihlasovací odkaz pre samosprávu.",
     [COMMON_TRY,
      "Krok 2 občana: heslo + <em>Poslať prihlasovací odkaz namiesto hesla</em>; tlačidlo „Prihlásiť sa cez email“ z prvej stránky zmizne.",
      "Krok 2 samosprávy: rovnaká obrazovka ako v C.",
      "Neznámy email: chyba s odkazom na vytvorenie účtu.",
      "Trade-off: každý občan klikne o jeden krok viac; správcovia hesiel to zvládnu (skryté pole <code>username</code>), ale automatické vyplnenie oboch polí naraz už nebude. Rodauth to vie (<code>use_multi_phase_login? true</code>), dnes je vypnuté."],
     [D_EMAIL, D_PASSWORD, RS_DETECTED_SCREEN, link_screen(), RESET_SCREEN, SENT_SCREEN, HOME_SCREEN, LOGGED_IN_SCREEN]),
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
<body data-option="{option}">
{nav}
<div class="proto-note">
  <strong>{title}</strong> — {summary}
  <ul>
{notes}
  </ul>
</div>
<div class="proto-payload" id="proto-payload"></div>
{header}
{screens}
{footer}
</body>
</html>
"""


def nav(current):
    links = ['<a href="/explorations">Explorations</a>', f'<a href="index.html"><strong>{NAME}</strong></a>']
    for slug, title, *_ in VARIANTS:
        attr = ' aria-current="page"' if slug == current else ""
        links.append(f'<a href="{slug}.html"{attr}>{title}</a>')
    return f'<nav class="proto-bar">{"".join(links)}</nav>'


for slug, title, summary, notes, screens in VARIANTS:
    html = SHELL.format(
        title=title,
        option=slug.split("-")[0],
        summary=summary,
        notes="\n".join(f"    <li>{n}</li>" for n in notes),
        nav=nav(slug),
        header=HEADER,
        screens="\n".join(screens),
        footer=FOOTER_B if slug.startswith("b-") else FOOTER,
    )
    (ROOT / f"{slug}.html").write_text(html)
    print(f"{slug}.html")
