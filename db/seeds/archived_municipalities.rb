# Archived municipalities, the way production keeps the ones of the old portal: archived and inactive, their
# responsible subjects inactive, their old issues imported but not in Triage. Each is a case of
# responsible_subjects:activate_basic and activate_pro reusing an existing municipality, see
# docs/how-it-works/08-onboarding.md. bin/activate-seeded-municipalities leaves them archived.
#
# The coordinates are a point inside each municipality's boundary, municipality_boundaries:import_all or
# match_municipalities_by_location links the boundary by it.
#
# Issues are created only for a municipality that has none.

ARCHIVED_SEED_MUNICIPALITIES = [
  # reused with its responsible subject, issues of every kind: archived ones, old ones that become public when it is
  # activated and one that is in Triage already, so it isn't counted
  { name: "Zázrivá", region: "Žilinský kraj", latitude: 49.2810, longitude: 19.1607, streets: [ "Ráztoky", "Havrania", "Biela" ],
    responsible_subjects: [ { id: 30, type: "Mesto", subject_name: "Zázrivá" } ],
    issues: { "archived" => 6, "waiting" => 2, "in_progress" => 1, "resolved" => 1 }, in_triage: "resolved" },
  # its city police (Iný subjekt) is listed in the plan and left as it is
  { name: "Svätý Jur", region: "Bratislavský kraj", latitude: 48.2480, longitude: 17.2001, streets: [ "Prostredná", "Pezinská", "Krajná" ],
    responsible_subjects: [
      { id: 31, type: "Mesto", subject_name: "Svätý Jur" },
      { id: 32, type: "Iný subjekt", subject_name: "Mestská polícia Svätý Jur" }
    ],
    issues: { "archived" => 4, "unresolved" => 1 } },
  # no responsible subject, the activation creates it
  { name: "Liptovská Teplička", region: "Prešovský kraj", latitude: 48.9532, longitude: 20.0684, streets: [ "Hlavná", "Školská" ],
    responsible_subjects: [],
    issues: { "archived" => 2 } },
  # responsible subject named differently than the municipality, the activation refuses it until it is renamed
  { name: "Jarok", region: "Nitriansky kraj", latitude: 48.2705, longitude: 17.9590, streets: [ "Hlavná", "Lúčna" ],
    responsible_subjects: [ { id: 33, type: "Mesto", subject_name: "Obec Jarok" } ],
    issues: { "archived" => 3 } },
  # Nižná near Piešťany, another Nižná is near Tvrdošín in Žilinský kraj (49.3184, 19.5069), which isn't seeded:
  # NAME=Nižná DISTRICT="Žilinský kraj" asks to confirm creating a new one. No responsible subject, a Nižná one would
  # make the new municipality's responsible subject a duplicate.
  { name: "Nižná", region: "Trnavský kraj", latitude: 48.5279, longitude: 17.6534, streets: [ "Hlavná", "Pod Kalváriou" ],
    responsible_subjects: [],
    issues: { "archived" => 2 } }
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
    has_municipality_districts: false,
    active: false,
    active_on_old_portal: false,
    archived: true,
    aliases: [ data[:name], data[:name].parameterize ]
  )
  municipality.save!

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
  data[:issues].flat_map { |state_key, count| [ state_key ] * count }.each_with_index do |state_key, n|
    category_name, subcategory_name, subtype_name, title, description = ARCHIVED_ISSUE_TITLES[n % ARCHIVED_ISSUE_TITLES.size]
    category = categories.fetch(category_name)
    subcategory = category.subcategories.find { _1.name == subcategory_name }
    street = data[:streets][n % data[:streets].size]
    # the old portal's, 2019 to 2025
    created_at = Time.zone.local(2019 + rng.rand(7), rng.rand(1..12), rng.rand(1..28), rng.rand(7..20))
    # in Triage already, the activation doesn't count it
    sent_to_triage = state_key == data[:in_triage]

    issue = Issue.new(
      issue_type: :issue,
      title: format(title, street: street),
      description: format(description, street: street),
      author: citizens[rng.rand(citizens.size)],
      category: category,
      subcategory: subcategory,
      subtype: subtype_name && subcategory&.subtypes&.find { _1.name == subtype_name },
      state: states.fetch(state_key),
      archived_state: state_key == "archived" ? states.fetch(%w[resolved unresolved closed][n % 3]) : nil,
      municipality: municipality,
      responsible_subject: state_key == "waiting" ? nil : responsible_subject,
      latitude: data[:latitude] + (rng.rand - 0.5) * 0.004,
      longitude: data[:longitude] + (rng.rand - 0.5) * 0.006,
      address_street: street,
      address_house_number: rng.rand(1..80).to_s,
      address_city: municipality.name,
      address_municipality: municipality.name,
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
