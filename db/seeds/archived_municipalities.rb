# Archived municipalities, the way production keeps the ones of the old portal: archived and inactive, their
# responsible subjects inactive, their old issues imported but not in Triage, all in state Archivovaný with the state
# they had as archived_state. Those created since 2020 have to be imported into Triage when the municipality is
# activated (ResponsibleSubjects::MunicipalitySetup::TRIAGE_IMPORT_FROM), older ones not. Each is a case of
# responsible_subjects:activate_basic and activate_pro activating an archived municipality, see
# docs/how-it-works/08-onboarding.md. bin/activate-seeded-municipalities leaves them archived.
#
# The coordinates are a point inside each municipality's boundary, municipality_boundaries:import_all or
# match_municipalities_by_location links the boundary by it.
#
# Issues are created only for a municipality that has none. Each is [ its original state, the year it was created ],
# :in_triage marks one that is in Triage already, which the activation doesn't count. A municipality's city parts are
# archived and inactive with it, its issues are spread over them.

# The responsible subjects have fixed ids after those of db/seeds/responsible_subjects.rb, which goes on after them.
ARCHIVED_SEED_MUNICIPALITIES = [
  # reused with its responsible subject, issues before and since 2020 in many original states, one in Triage already
  { name: "Zázrivá", region: "Žilinský kraj", latitude: 49.2810, longitude: 19.1607, streets: [ "Ráztoky", "Havrania", "Biela" ],
    responsible_subjects: [ { id: 30, type: "Mesto", subject_name: "Zázrivá" } ],
    issues: [
      [ "resolved", 2017 ], [ "unresolved", 2018 ], [ "closed", 2019 ], [ "resolved", 2019 ],
      [ "resolved", 2020 ], [ "in_progress", 2021 ], [ "waiting", 2022 ], [ "sent_to_responsible", 2023 ],
      [ "resolved", 2024, :in_triage ], [ "unresolved", 2025 ], [ "rejected", 2025 ]
    ] },
  # its city police (Iný subjekt) is listed in the plan and left as it is
  { name: "Svätý Jur", region: "Bratislavský kraj", latitude: 48.2480, longitude: 17.2001, streets: [ "Prostredná", "Pezinská", "Krajná" ],
    responsible_subjects: [
      { id: 31, type: "Mesto", subject_name: "Svätý Jur" },
      { id: 32, type: "Iný subjekt", subject_name: "Mestská polícia Svätý Jur" }
    ],
    issues: [ [ "resolved", 2016 ], [ "closed", 2019 ], [ "unresolved", 2021 ], [ "resolved", 2022 ], [ "in_progress", 2024 ] ] },
  # no responsible subject, the activation creates it
  { name: "Liptovská Teplička", region: "Prešovský kraj", latitude: 48.9532, longitude: 20.0684, streets: [ "Hlavná", "Školská" ],
    responsible_subjects: [],
    issues: [ [ "resolved", 2018 ], [ "closed", 2019 ] ] },
  # responsible subject named differently than the municipality, the activation refuses it until it is renamed
  { name: "Jarok", region: "Nitriansky kraj", latitude: 48.2705, longitude: 17.9590, streets: [ "Hlavná", "Lúčna" ],
    responsible_subjects: [ { id: 33, type: "Mesto", subject_name: "Obec Jarok" } ],
    issues: [ [ "resolved", 2019 ], [ "unresolved", 2020 ], [ "waiting", 2023 ] ] },
  # Nižná near Piešťany, another Nižná near Tvrdošín in Žilinský kraj is seeded inactive (db/seeds/municipalities.rb),
  # bin/activate-seeded-municipalities activates it by NAME=Nižná DISTRICT="Žilinský kraj" and leaves this one as it is.
  # No responsible subject, a Nižná one would make the other's responsible subject a duplicate.
  { name: "Nižná", region: "Trnavský kraj", latitude: 48.5279, longitude: 17.6534, streets: [ "Hlavná", "Pod Kalváriou" ],
    responsible_subjects: [],
    issues: [ [ "unresolved", 2018 ], [ "resolved", 2021 ] ] },
  # city parts covered by its responsible subject, activated as a whole with them, the 700 trigger matches each
  { name: "Žilina", region: "Žilinský kraj", latitude: 49.2194, longitude: 18.7408,
    streets: [ "Mariánske námestie", "Národná", "Vysokoškolákov", "Hlinkovo námestie", "Obežná" ],
    city_parts: [
      "Bánová", "Bôrik", "Brodno", "Budatín", "Bytčica", "Hájik", "Hliny", "Mojšová Lúčka", "Považský Chlmec", "Rosinky",
      "Solinky", "Staré mesto", "Strážov", "Trnové", "Vlčince", "Vranie", "Zádubnie", "Zástranie", "Závodie", "Žilinská Lehota"
    ],
    responsible_subjects: [ { id: 35, type: "Mesto", subject_name: "Žilina" } ],
    issues: [ [ "resolved", 2018 ], [ "unresolved", 2019 ], [ "resolved", 2021 ], [ "in_progress", 2023 ], [ "unresolved", 2025 ] ] }
].freeze

ARCHIVED_ISSUE_TITLES = [
  [ "Komunikácie", "cesta", "výtlk", "Výtlky na ulici %{street} po zime", "Na ulici %{street} je po zime množstvo výtlkov, ktoré poškodzujú autá." ],
  [ "Osvetlenie", "osvetlenie", "nefunkčné", "Nesvieti lampa na ulici %{street}", "Pouličná lampa na ulici %{street} nesvieti už niekoľko týždňov." ],
  [ "Skládky a vraky", "nelegálne skládky", nil, "Čierna skládka za ulicou %{street}", "Za ulicou %{street} niekto vyváža stavebný odpad a staré pneumatiky." ],
  [ "Zeleň a znečisťovanie", "kosenie", "nepravidelne", "Nepokosená tráva na ulici %{street}", "Tráva pozdĺž ulice %{street} nebola celé leto pokosená." ]
].freeze

types = ResponsibleSubjects::Type.all.index_by(&:name)

municipalities = ARCHIVED_SEED_MUNICIPALITIES.map do |data|
  municipality = Municipality.find_or_initialize_by(name: data[:name], district: District.find_by!(name: data[:region]))
  municipality.assign_attributes(
    latitude: data[:latitude],
    longitude: data[:longitude],
    category: :village,
    municipality_type: :other,
    has_municipality_districts: data[:city_parts].present?,
    active: false,
    active_on_old_portal: false,
    archived: true,
    aliases: [ data[:name], data[:name].parameterize ]
  )
  municipality.save!

  Array(data[:city_parts]).each do |name|
    MunicipalityDistrict.find_or_initialize_by(municipality: municipality, name: name)
      .update!(active: false, archived: true, aliases: [ name, name.parameterize ])
  end

  data[:responsible_subjects].each do |rs_data|
    ResponsibleSubject.find_or_initialize_by(subject_name: rs_data[:subject_name]).tap do |rs|
      rs.id ||= rs_data[:id]
      rs.responsible_subjects_type = types.fetch(rs_data[:type])
      rs.name = rs_data[:subject_name]
      rs.municipality = municipality
      rs.email = "#{rs_data[:subject_name].parameterize}@not-existing-domain.com"
      rs.active = false
      rs.pro = false
    end.save!
  end

  [ municipality, data ]
end
ActiveRecord::Base.connection.reset_pk_sequence!("responsible_subjects")

states = Issues::State.all.index_by(&:key)
citizens = User::Citizen.where(anonymous: false).to_a
categories = Issues::Category.non_legacy.includes(subcategories: :subtypes).index_by(&:name)
photo = Rails.root.join("db/seeds/fixtures/issue_photos/pothole.jpg")
rng = Random.new(2019)
legacy_id = [ Issue.maximum(:legacy_id).to_i, 70_000 ].max
resolution_external_id = [ Issue.maximum(:resolution_external_id).to_i, 990_000 ].max

municipalities.each do |municipality, data|
  next if Issue.where(municipality: municipality).exists?

  responsible_subject = ResponsibleSubject.find_by(municipality: municipality, responsible_subjects_type: types.fetch("Mesto"))
  city_parts = municipality.municipality_districts.order(:id).to_a
  data[:issues].each_with_index do |(state_key, year, in_triage), n|
    category_name, subcategory_name, subtype_name, title, description = ARCHIVED_ISSUE_TITLES[n % ARCHIVED_ISSUE_TITLES.size]
    category = categories.fetch(category_name)
    subcategory = category.subcategories.find { _1.name == subcategory_name }
    street = data[:streets][n % data[:streets].size]
    created_at = Time.zone.local(year, rng.rand(1..12), rng.rand(1..28), rng.rand(7..20))
    sent_to_triage = in_triage == :in_triage
    city_part = city_parts[n % city_parts.size] if city_parts.any?

    issue = Issue.new(
      issue_type: :issue,
      title: format(title, street: street),
      description: format(description, street: street),
      author: citizens[rng.rand(citizens.size)],
      category: category,
      subcategory: subcategory,
      subtype: subtype_name && subcategory&.subtypes&.find { _1.name == subtype_name },
      state: states.fetch("archived"),
      archived_state: states.fetch(state_key),
      municipality: municipality,
      municipality_district: city_part,
      responsible_subject: state_key == "waiting" ? nil : responsible_subject,
      latitude: data[:latitude] + (rng.rand - 0.5) * 0.004,
      longitude: data[:longitude] + (rng.rand - 0.5) * 0.006,
      address_street: street,
      address_house_number: rng.rand(1..80).to_s,
      address_city: municipality.name,
      address_municipality: [ municipality.name, city_part&.name ].compact.join("::"),
      address_region: data[:region],
      address_country: "Slovensko",
      address_country_code: "sk",
      public: true,
      legacy_id: (legacy_id += 1),
      imported_at: Time.zone.local(2025, 6, 1),
      resolution_external_id: sent_to_triage ? (resolution_external_id += 1) : nil,
      resolution_started_at: sent_to_triage ? created_at + 2.days : nil,
      created_at: created_at,
      updated_at: created_at
    )
    issue.photos.attach(io: File.open(photo), filename: "pothole.jpg", content_type: "image/jpeg")
    issue.save!
  end
end

puts "Seeded archived municipalities: #{ARCHIVED_SEED_MUNICIPALITIES.map { _1[:name] }.join(", ")}"
