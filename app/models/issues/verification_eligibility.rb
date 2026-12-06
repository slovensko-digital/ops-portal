class Issues::VerificationEligibility
  EXCLUDED_SUBCATEGORIES = {
    "Mobiliár" => [ "rozvodná skriňa" ],
    "Kontakt so samosprávou" => [ "mobilná aplikácia mesta", "verejný rozhlas" ],
    "Mestská hromadná doprava" => [ "grafikon / zlé nastavenie cestovného poriadku", "služby hromadnej dopravy" ],
    "Dopravné riešenie" => [ "dopravu spomaľujúce", "nebezpečné", "obchádzková trasa" ]
  }.freeze

  EXCLUDED_SUBTYPES = {
    [ "Verejný poriadok", "vandalizmus" ] => [ "pitie alkoholu na verejnom priestore", "rušenie nočného pokoja" ],
    [ "Stavby", "letná terasa" ] => [ "preverenie povolenia" ],
    [ "Osvetlenie", "osvetlenie" ] => [ "poškodený stĺp" ],
    [ "Kanalizácia", "kanalizáčná vpusť" ] => [ "havária kanalizačného potrubia", "poškodený kanalizačný poklop", "chýbajúci kanalizačný poklop" ]
  }.freeze

  def self.scope
    candidates = Issue.joins(:category, :subcategory, :subtype)
      .where(issues_categories: { legacy_id: nil }, issues_subcategories: { legacy_id: nil }, issues_subtypes: { legacy_id: nil })
      .where("issues_subcategories.category_id = issues.category_id AND issues_subtypes.subcategory_id = issues.subcategory_id")
      .where.not(issues_categories: { name: "Zvieratá" })
      .where("issues.effective_at <= ?", 8.weeks.ago)

    EXCLUDED_SUBCATEGORIES.each do |category, names|
      excluded = Issues::Subcategory.joins(:category).where(issues_categories: { name: category }, name: names)
      candidates = candidates.where.not(subcategory_id: excluded.select(:id))
    end

    EXCLUDED_SUBTYPES.each do |(category, subcategory), names|
      excluded = Issues::Subtype.joins(subcategory: :category)
        .where(issues_categories: { name: category }, issues_subcategories: { name: subcategory }, name: names)
      candidates = candidates.where.not(subtype_id: excluded.select(:id))
    end

    recent_comments = Issues::UserComment.joins(:activity).where("issues_activities.created_at > ?", 4.weeks.ago)
    recent_updates = Issues::Update.joins(:activity).where("issues_activities.created_at > ?", 4.weeks.ago)
    recent_replies = Issues::ResponsibleSubjectComment.joins(:activity).where("issues_activities.created_at > ?", 8.weeks.ago)
    legacy_replies = Legacy::Issues::Communication.joins(:activity).where(from_responsible_subject: true)
      .where("issues_activities.created_at > ?", 8.weeks.ago)
    verifications = Issues::Update.joins(:activity).where(resolves_issue: true)
    legacy_verifications = Issues::Comment.joins(:activity).where.not(verification: nil)

    [ recent_comments, recent_updates, recent_replies, legacy_replies, verifications, legacy_verifications ].each do |activity_objects|
      candidates = candidates.where.not(id: activity_objects.select("issues_activities.issue_id"))
    end

    candidates
  end
end
