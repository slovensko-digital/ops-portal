def generate_cms_page(title:, slug:, category_id:, text: nil, tags: [ "published" ], days_ago: 7)
  Cms::Page.find_or_create_by!(slug: slug, category_id: category_id) do |page|
    page.title = title
    page.text = text || 5.times.map { Faker::Lorem.paragraph_by_chars }.map { |par| "<p>#{par}</p>" }.join("\n")
    page.raw = ""
    page.tags = tags
    page.created_at = DateTime.now - days_ago.days
    page.updated_at = DateTime.now - days_ago.days
  end
end

cms_root = Cms::Category.find_or_create_by!(
  id: ENV["CMS_ROOT_CATEGORY_ID"],
  slug: "cms",
  ) do |category|
  category.name = "CMS"
end

cms_novinky = Cms::Category.find_or_create_by!(
  slug: "aktuality",
  parent_category_id: cms_root.id,
  ) do |category|
  category.name = "Aktuality"
end

# Static pages
[
  "O nás",
  "Kontakt",
  "Pridajte sa",
  "Podporte nás",
  "Zásady ochrany osobných údajov",
  "Partneri"
].each { |title| generate_cms_page(category_id: cms_root.id, title: title, slug: title.parameterize) }

# Pages about a kind of issue the portal does not take or a municipality cannot solve alone, at their production
# paths and with the structure of their production text. Čo (ne)môžem nahlásiť lists them.
not_only_municipality = "Prečo to nie je iba na rozhodnutí obce?"
municipality = "Čo môže robiť obec?"
citizen = "Čo môže urobiť občan?"
more = "Kde sa môžem dozvedieť viac?"
issue_pages = [
  { slug: "podnet-tykajuci-sa-rusenia-nocneho-pokoja", title: "Podnet týkajúci sa rušenia nočného pokoja", sections: {
    "Prečo neprijímame podnety k rušeniu nočného pokoja?" => "Rušenie nočného pokoja sa deje teraz a polícia sa o ňom musí dozvedieť hneď.",
    municipality => "Rušenie nočného pokoja je priestupok, ktorý rieši obecná alebo mestská polícia.",
    citizen => "Zavolajte obecnú alebo štátnu políciu.",
    more => "V zákone o priestupkoch." } },
  { slug: "podnet-tykajuci-sa-rusenia-nocneho-pokoja-z-prevadzky", title: "Podnet týkajúci sa rušenia nočného pokoja z prevádzky", sections: {
    not_only_municipality => "Obec nemôže meniť pravidlá iba pre jednu prevádzku a hluk často musí zmerať úrad verejného zdravotníctva.",
    municipality => "Obec môže nariadením upraviť otváracie hodiny prevádzok a kontrolovať, či sa dodržiavajú.",
    citizen => "Obráťte sa na obecnú políciu, poslanca alebo starostu.",
    more => "V nariadení vašej obce o prevádzkovom čase." } },
  { slug: "podnet-tykajuci-sa-pitia-alkoholu-na-verejnosti", title: "Podnet týkajúci sa pitia alkoholu na verejnosti", sections: {
    "Prečo neprijímame podnety k pitiu alkoholu na verejnosti?" => "Pitie alkoholu sa deje teraz a polícia sa o ňom musí dozvedieť hneď.",
    municipality => "Obec nariadením určuje, kde a kedy sa na verejnosti piť nesmie.",
    citizen => "Zavolajte obecnú alebo štátnu políciu.",
    more => "V nariadeniach vašej obce." } },
  { slug: "podnet-tykajuci-sa-nespravneho-parkovania", title: "Podnet týkajúci sa nesprávneho parkovania", sections: {
    not_only_municipality => "Obec môže postihovať iba tie priestupky, ktoré jej dovoľuje riešiť zákon.",
    municipality => "Obec určuje parkovanie na miestnych cestách a môže odstrániť dlhodobo odstavené vraky.",
    citizen => "Nesprávne zaparkované auto nahláste obecnej polícii.",
    more => "V zákone o cestnej premávke." } },
  { slug: "podnet-tykajuci-sa-zmeny-znacenia-dopravy", title: "Podnet týkajúci sa zmeny značenia dopravy", sections: {
    not_only_municipality => "Obec rozhoduje o značkách iba na miestnych cestách a potrebuje súhlas dopravného inšpektorátu.",
    municipality => "Obec musí chýbajúcu alebo poškodenú značku na svojej ceste bez odkladu riešiť.",
    citizen => "Nahláste značku správcovi cesty: obci, kraju alebo Slovenskej správe ciest.",
    more => "Typ cesty nájdete na mape cestnej siete." } },
  { slug: "podnet-tykajuci-sa-nedodrziavania-dopravnych-predpisov", title: "Podnet týkajúci sa nedodržiavania dopravných predpisov", sections: {
    "Prečo neprijímame podnety k nedodržiavaniu dopravných predpisov?" => "Priestupok sa deje teraz a polícia sa o ňom musí dozvedieť hneď.",
    municipality => "Obec môže riešiť niektoré priestupky, napríklad zákaz zastavenia, a dopravné riešenia.",
    citizen => "Zavolajte obecnú alebo štátnu políciu.",
    more => "V zákone o cestnej premávke." } },
  { slug: "podnet-tykajuci-sa-opravy-cesty-v-obci", title: "Podnet týkajúci sa opravy cesty v obci", sections: {
    not_only_municipality => "Nie každá cesta v obci patrí obci, mnohé spravuje kraj alebo Slovenská správa ciest.",
    municipality => "Obec opravuje miestne cesty a o ostatných dáva vedieť ich správcovi.",
    citizen => "Nahláste výtlk správcovi cesty.",
    more => "Správcu cesty nájdete na mape cestnej siete." } },
  { slug: "podnet-tykajuci-sa-zrazeneho-diveho-zvierata", title: "Podnet týkajúci sa zrazeného divého zvieraťa", sections: {
    not_only_municipality => "Obec odstraňuje zviera iba v obci, mimo nej je to úloha správcu cesty.",
    municipality => "Obec zviera v obci odstráni a o zvierati mimo obce dá vedieť správcovi cesty.",
    citizen => "Ak ste zviera zrazili vy, volajte políciu na čísle 158.",
    more => "V zozname správcov ciest." } },
  { slug: "podnet-tykajuci-sa-nelegalnej-skladky", title: "Podnet týkajúci sa nelegálnej skládky", sections: {
    not_only_municipality => "Skládku rieši okresný úrad, ktorý hľadá, kto ju vytvoril.",
    municipality => "Obec skládku oznámi okresnému úradu a môže zorganizovať upratovanie.",
    citizen => "Nahláste skládku obci alebo okresnému úradu.",
    more => "V zákone o odpadoch." } },
  { slug: "podnet-tykajuci-sa-cistenia-potoka", title: "Podnet týkajúci sa čistenia potoka", sections: {
    not_only_municipality => "Potok väčšinou nespravuje obec, ale Slovenský vodohospodársky podnik.",
    municipality => "Obec môže vyzvať správcu toku a pri povodni vyhlásiť povodňový stupeň.",
    citizen => "Upchaté koryto nahláste obci, ak hrozí povodeň, telefonicky.",
    more => "Na povodňových mapách." } },
  { slug: "podnet-tykajuci-sa-vyrubu-stromu", title: "Podnet týkajúci sa výrubu stromu", sections: {
    not_only_municipality => "O strom na súkromnom pozemku sa stará jeho vlastník a mimo obce o výrube rozhoduje okresný úrad.",
    municipality => "Obec sa stará o zeleň na svojich pozemkoch a povoľuje výrub v obci.",
    citizen => "O výrub požiadajte obecný úrad so súhlasom vlastníka pozemku.",
    more => "V zákone o ochrane prírody a krajiny." } },
  { slug: "podnet-tykajuci-sa-schatranej-budovy-a-grafitov-na-nej", title: "Podnet týkajúci sa schátranej budovy a grafitov na nej", sections: {
    not_only_municipality => "Obec nesmie investovať do cudzieho majetku.",
    municipality => "Obec môže upozorniť majiteľa, zvýšiť mu daň alebo nariadiť opravu budovy.",
    citizen => "Majiteľa budovy nájdete v katastri nehnuteľností.",
    more => "V zákone o miestnych daniach." } },
  { slug: "podnet-tykajuci-sa-cinnosti-vseobecneho-lekara", title: "Podnet týkajúci sa činnosti všeobecného lekára", sections: {
    not_only_municipality => "Lekárovi povoľuje činnosť samosprávny kraj a platia ho zdravotné poisťovne.",
    municipality => "Obec môže lekárovi ponúknuť priestory a pomôcť mu otvoriť ambulanciu.",
    citizen => "Obráťte sa na svoju zdravotnú poisťovňu alebo na samosprávny kraj.",
    more => "Na webe novaambulancia.sk." } },
  { slug: "podnet-tykajuci-sa-verejneho-osvetlenia-v-bratislave", title: "Podnet týkajúci sa verejného osvetlenia v Bratislave", sections: {
    "Prečo neprijímame podnety k verejnému osvetleniu v Bratislave?" =>
      "Verejné osvetlenie v Bratislave spravujú Technické siete Bratislava vo vlastnom systéme.",
    citizen => "Nahláste podnet priamo na portáli Technických sietí Bratislava." } }
]
issue_pages.each do |page|
  text = page[:sections].map { |heading, paragraph| "<p><strong>#{heading}</strong></p><p>#{paragraph}</p>" }.join
  generate_cms_page(category_id: cms_root.id, slug: page[:slug], title: page[:title], text: text)
end

# The rules, linking what can be reported, which lists the pages about a kind of issue, as on production
generate_cms_page(
  category_id: cms_root.id, slug: "co-ne-mozem-nahlasit", title: "Čo (ne)môžem nahlásiť",
  text: "<p>Odkaz pre starostu slúži na nahlasovanie problémov vo verejnom priestore, ktoré sa dajú vyčistiť, opraviť, vymeniť " \
        "alebo odstrániť. Podnet potrebuje konkrétne miesto a fotografiu.</p>" \
        "<p>Nenahlasujte cez neho veci, ktoré ohrozujú bezpečnosť a treba ich riešiť hneď, ani to, čo patrí polícii alebo iným úradom, " \
        "napríklad rýchlu jazdu, rušenie nočného pokoja alebo nesprávne parkovanie.</p>" \
        "<p>Nenahlasujte ani veci, ktoré obec rieši len čiastočne, patria inej organizácii alebo ich obec podľa zákona riešiť nemôže.</p>" \
        "<p><strong>Príklady s bližšími informáciami</strong></p>" \
        "<ul>#{issue_pages.map { |page| %(<li><a href="/#{page[:slug]}">#{page[:title]}</a></li>) }.join}</ul>"
)
generate_cms_page(
  category_id: cms_root.id, slug: "mudre-mesta", title: "Múdre mestá",
  text: "<p>Postupne tu budeme zverejňovať riešenia pre mestá a obce, ktoré sa chcú pripraviť na budúcnosť: múdre a praktické prístupy, " \
        "ktoré samosprávam pomáhajú lepšie fungovať a obyvateľom zlepšujú kvalitu života.</p>" \
        "<p>Múdre riešenia nie sú len technológie. Patrí k nim aj doprava, komunikácia s obyvateľmi či udržateľnosť, " \
        "a chceme ukazovať príklady, ktoré sa dajú použiť v praxi.</p>"
)
generate_cms_page(
  category_id: cms_root.id, slug: "pravidla", title: "Pravidlá",
  text: "<p>Aby Odkaz pre starostu dobre slúžil občanom aj samosprávam, dodržiavajte, prosím, tieto pravidlá:</p>" \
        '<ul><li><a href="/co-ne-mozem-nahlasit">Čo (ne)môžem nahlásiť</a></li></ul>' \
        "<p>Administrátori si vyhradzujú právo rozhodnúť vo výnimočných prípadoch aj inak.</p>"
)

# Named announcements
[
  { slug: "new-portal", title: "New Portal!", days_ago: 7,
    text: "<p><strong>Lorem Ipsum</strong> is simply dummy text of the printing and typesetting industry. Lorem Ipsum has been the industry's standard dummy text ever since the 1500s, when an unknown printer took a galley of type and scrambled it to make a type specimen book. It has survived not only five centuries, but also the leap into electronic typesetting, remaining essentially unchanged. It was popularised in the 1960s with the release of Letraset sheets containing Lorem Ipsum passages, and more recently with desktop publishing software like Aldus PageMaker including versions of Lorem Ipsum.</p>" * 4 },
  { slug: "community-guidelines", title: "Updated Community Guidelines", days_ago: 6, tags: [],
    text: "<p>We've updated our community guidelines to ensure a safer environment for all.</p>" * 4 },
  { slug: "dark-mode", title: "Dark Mode is Here!", days_ago: 5,
    text: "<p><strong>Great news!</strong> Dark Mode has been added to improve your experience and reduce eye strain. You can enable it in your settings and enjoy a sleeker, more comfortable interface.</p>" * 4 },
  { slug: "holiday-hours", title: "Holiday Hours Notice", days_ago: 4,
    text: "<p>Check out our adjusted operating hours for the upcoming holiday season.</p>" * 4 },
  { slug: "system-maintenance", title: "System Maintenance Scheduled", days_ago: 3, tags: [],
    text: "<p><strong>Attention!</strong> Our team will conduct routine maintenance to enhance security and performance. During this time, some services may be temporarily unavailable. We apologize for any inconvenience and appreciate your patience.</p>" * 4 },
  { slug: "mobile-app-release", title: "Our Mobile App is Live!", days_ago: 2,
    text: "<p><strong>Great news!</strong> Our brand-new mobile app is now available for download on iOS and Android. Enjoy a seamless experience with enhanced features, push notifications, and improved performance. Get it today and stay connected on the go!</p>" * 4 },
  { slug: "dashboard-upgrade", title: "New and Improved User Dashboard!", days_ago: 1, tags: [],
    text: "<p><strong>Exciting updates!</strong> Your user dashboard just got a major upgrade. We've improved navigation, added new analytics tools, and enhanced performance to make your experience smoother and more efficient. Log in now to explore the new design!</p>" * 4 }
].each { |params| generate_cms_page(category_id: cms_novinky.id, **params) }

# Random announcements
10.times do |n|
  title = Faker::Lorem.sentence

  generate_cms_page(
    category_id: cms_novinky.id,
    slug: title.parameterize,
    title: title,
    days_ago: 40 - n,
  )
end
