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

# Pages about a kind of issue, at their production paths. Čo (ne)môžem nahlásiť lists them.
issue_pages = [
  { slug: "podnet-tykajuci-sa-nespravneho-parkovania", title: "Podnet týkajúci sa nesprávneho parkovania",
    text: "<p><strong>Prečo to nie je iba na rozhodnutí obce?</strong></p>" \
          "<p>Obec môže postihovať iba tie priestupky v doprave, ktoré jej umožňuje riešiť zákon. Nesprávne parkovanie sa deje v konkrétnom čase, " \
          "preto ho nahláste priamo obecnej alebo mestskej polícii.</p>" },
  { slug: "podnet-tykajuci-sa-rusenia-nocneho-pokoja", title: "Podnet týkajúci sa rušenia nočného pokoja",
    text: "<p><strong>Komu to nahlásiť?</strong></p>" \
          "<p>Rušenie nočného pokoja treba riešiť hneď, keď sa deje. Zavolajte obecnú alebo mestskú políciu, prípadne Policajný zbor na čísle 158.</p>" },
  { slug: "podnet-tykajuci-sa-pitia-alkoholu-na-verejnosti", title: "Podnet týkajúci sa pitia alkoholu na verejnosti",
    text: "<p><strong>Kde platí zákaz?</strong></p>" \
          "<p>Či je pitie alkoholu na verejnosti zakázané, určuje všeobecne záväzné nariadenie obce. Porušovanie zákazu nahláste obecnej polícii.</p>" }
]
issue_pages.each { |params| generate_cms_page(category_id: cms_root.id, **params) }

# The rules, linking what can be reported, which lists the pages about a kind of issue, as on production
generate_cms_page(
  category_id: cms_root.id, slug: "co-ne-mozem-nahlasit", title: "Čo (ne)môžem nahlásiť",
  text: "<p>Odkaz pre starostu slúži na nahlasovanie problémov vo verejnom priestore, ktoré sa dajú vyčistiť, opraviť, vymeniť " \
        "alebo odstrániť. Podnet potrebuje konkrétne miesto a fotografiu.</p>" \
        "<p>Nenahlasujte cez neho veci, ktoré ohrozujú bezpečnosť a treba ich riešiť hneď, ani to, čo patrí polícii alebo iným úradom, " \
        "napríklad rýchlu jazdu, rušenie nočného pokoja alebo nesprávne parkovanie.</p>" \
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
